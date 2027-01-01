package io.github.berkhanb.yayasikayet

import android.content.ContentResolver
import android.content.ContentValues
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ImageDecoder
import android.graphics.Matrix
import android.media.ExifInterface
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.util.Base64
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts.PickVisualMedia
import androidx.fragment.app.FragmentActivity
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.InputStream
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.Executors
import kotlin.math.roundToInt

/**
 * Android's standard photo picker, keeping lasting access to the chosen photo,
 * and the app's own additions to the gallery (no permission needed). Past
 * complaints show the original from the gallery instead of a copy. Dart side:
 * gallery_photos_mobile.dart.
 */
class GalleryPhotos(private val activity: FragmentActivity) {
    private val resolver: ContentResolver = activity.contentResolver
    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()
    private var pending: MethodChannel.Result? = null

    // Must be registered before the activity starts.
    private val picker = activity.registerForActivityResult(PickVisualMedia()) { uri ->
        val result = pending ?: return@registerForActivityResult
        pending = null
        if (uri == null) result.success(null) else inBackground(result) { workingCopy(uri) }
    }

    fun listen(messenger: BinaryMessenger) =
        MethodChannel(messenger, "yaya/gallery_photos").setMethodCallHandler(::handle)

    fun close() = worker.shutdown()

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "pick" -> {
                pending?.success(null)
                pending = result
                picker.launch(PickVisualMediaRequest(PickVisualMedia.ImageOnly))
            }
            "isReadable" -> inBackground(result) { isReadable(link(call)) }
            "open" -> inBackground(result) {
                val uri = link(call)
                if (isReadable(uri)) workingCopy(uri) else null
            }
            "save" -> inBackground(result) { save(ownFile(call)) }
            "crop" -> inBackground(result) {
                fun part(name: String) = call.argument<Double>(name)!!
                crop(ownFile(call), part("left"), part("top"), part("width"), part("height"))
            }
            "load" -> inBackground(result) { load(link(call), call.argument<Int>("maxSide")!!) }
            "releaseExcept" -> inBackground(result) {
                val keep = call.argument<List<String>>("links")!!.toSet()
                for (held in resolver.persistedUriPermissions) {
                    if (held.uri.toString() !in keep) release(held.uri)
                }
                null
            }
            else -> result.notImplemented()
        }
    }

    private fun link(call: MethodCall) = Uri.parse(call.argument<String>("link")!!)

    private fun inBackground(result: MethodChannel.Result, work: () -> Any?) {
        worker.execute {
            val answer = runCatching(work)
            main.post {
                answer.fold(result::success) { result.error("gallery_photo", it.message, null) }
            }
        }
    }

    private fun release(uri: Uri) =
        resolver.releasePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)

    // Rows the app added itself need no permission; the picker's are not ours.
    private fun isReadable(uri: Uri): Boolean =
        (
            resolver.persistedUriPermissions.any { it.uri == uri && it.isReadPermission } ||
                (uri.authority == MediaStore.AUTHORITY && uri.pathSegments.firstOrNull() != "picker")
            ) &&
            runCatching { open(uri).use { it.read() >= 0 } }.getOrDefault(false)

    private fun linkName(uri: Uri): String = Base64.encodeToString(
        uri.toString().toByteArray(),
        Base64.URL_SAFE or Base64.NO_WRAP or Base64.NO_PADDING,
    )

    /** A working folder; its name is the link to the original, if it has one. */
    private fun folder(name: String) =
        File(activity.cacheDir, "gallery/$name").apply { mkdirs() }

    /** Only the app's own files may be added to the gallery or cut. */
    private fun ownFile(call: MethodCall): File {
        val file = File(call.argument<String>("path")!!).canonicalFile
        require(
            file.isFile && listOf(activity.cacheDir, activity.filesDir).any {
                file.path.startsWith(it.canonicalPath + File.separator)
            },
        ) { "not a file of the app" }
        return file
    }

    /**
     * Adds a copy of [source] to the phone's gallery, among the camera's photos,
     * and answers with a working copy that knows its link. Before Android 10
     * this needs a storage permission, which the app does not ask for: null.
     */
    private fun save(source: File): String? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return null
        val extension = source.extension.lowercase(Locale.ROOT).replace("jpeg", "jpg")
        val type = checkNotNull(
            mapOf(
                "jpg" to "image/jpeg",
                "png" to "image/png",
                "webp" to "image/webp",
                "heic" to "image/heic",
                "heif" to "image/heif",
            )[extension],
        ) { "not a photo" }
        val taken = SimpleDateFormat("yyyyMMdd_HHmmss_SSS", Locale.ROOT).format(Date())
        val values = ContentValues().apply {
            put(MediaStore.Images.Media.DISPLAY_NAME, "Kaldirimlar_$taken.$extension")
            put(MediaStore.Images.Media.MIME_TYPE, type)
            put(MediaStore.Images.Media.RELATIVE_PATH, "DCIM/Camera")
            put(MediaStore.Images.Media.IS_PENDING, 1)
        }
        val collection =
            MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        val uri = checkNotNull(resolver.insert(collection, values))
        try {
            checkNotNull(resolver.openOutputStream(uri)).use { target ->
                source.inputStream().use { it.copyTo(target) }
            }
            val done = ContentValues().apply { put(MediaStore.Images.Media.IS_PENDING, 0) }
            check(resolver.update(uri, done, null, null) == 1)
            val copy = File(folder(linkName(uri)), "foto.$extension")
            source.copyTo(copy, overwrite = true)
            return copy.absolutePath
        } catch (e: Throwable) {
            resolver.delete(uri, null, null)
            throw e
        }
    }

    /**
     * A new JPG with the part of [source] inside the fractions of the picture as
     * it is shown. It has no link: it reaches the gallery when it is sent.
     */
    private fun crop(
        source: File,
        left: Double,
        top: Double,
        width: Double,
        height: Double,
    ): String {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(source.path, bounds)
        check(bounds.outWidth > 0 && bounds.outHeight > 0) { "not a photo" }
        val options = BitmapFactory.Options().apply { inSampleSize = 1 }
        val pixels = bounds.outWidth.toLong() * bounds.outHeight
        while (pixels / (options.inSampleSize * options.inSampleSize) > MAX_CROP_PIXELS) {
            options.inSampleSize *= 2
        }
        val decoded = checkNotNull(BitmapFactory.decodeFile(source.path, options))

        val turn = Matrix()
        val orientation = ExifInterface(source.path).getAttributeInt(
            ExifInterface.TAG_ORIENTATION,
            ExifInterface.ORIENTATION_NORMAL,
        )
        when (orientation) {
            ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> turn.postScale(-1f, 1f)
            ExifInterface.ORIENTATION_ROTATE_180 -> turn.postRotate(180f)
            ExifInterface.ORIENTATION_FLIP_VERTICAL -> turn.postScale(1f, -1f)
            ExifInterface.ORIENTATION_TRANSPOSE -> {
                turn.postRotate(90f)
                turn.postScale(-1f, 1f)
            }
            ExifInterface.ORIENTATION_ROTATE_90 -> turn.postRotate(90f)
            ExifInterface.ORIENTATION_TRANSVERSE -> {
                turn.postRotate(270f)
                turn.postScale(-1f, 1f)
            }
            ExifInterface.ORIENTATION_ROTATE_270 -> turn.postRotate(270f)
        }
        val upright =
            Bitmap.createBitmap(decoded, 0, 0, decoded.width, decoded.height, turn, true)
        if (upright !== decoded) decoded.recycle()

        val x = (left * upright.width).roundToInt().coerceIn(0, upright.width - 1)
        val y = (top * upright.height).roundToInt().coerceIn(0, upright.height - 1)
        val cut = Bitmap.createBitmap(
            upright,
            x,
            y,
            (width * upright.width).roundToInt().coerceIn(1, upright.width - x),
            (height * upright.height).roundToInt().coerceIn(1, upright.height - y),
        )
        val target = File(folder("unlinked"), "foto_${System.currentTimeMillis()}.jpg")
        target.outputStream().use { cut.compress(Bitmap.CompressFormat.JPEG, 92, it) }
        if (cut !== upright) cut.recycle()
        upright.recycle()
        copyDateAndPlace(Uri.fromFile(source), target)
        return target.absolutePath
    }

    /**
     * Temporary file for plate reading and the official form. Its folder name is
     * the link to the original; without lasting access it has no link.
     */
    private fun workingCopy(uri: Uri): String {
        val link = linkName(uri)
        // Access already held, or a row of the app's own, cannot be taken again.
        val keepsAccess = link.length <= MAX_FOLDER_NAME && (
            runCatching {
                resolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }.isSuccess || isReadable(uri)
            )
        val folder = folder(if (keepsAccess) link else "unlinked")

        // 112 accepts only JPG/PNG up to 15 MB; anything else becomes a JPG.
        val size = resolver.openAssetFileDescriptor(uri, "r")?.use { it.length } ?: 0L
        val type = resolver.getType(uri)
        val fits = (type == "image/jpeg" || type == "image/png") && size <= MAX_PORTAL_BYTES
        val name = if (keepsAccess) "foto" else "foto_${System.currentTimeMillis()}"
        if (fits || Build.VERSION.SDK_INT < Build.VERSION_CODES.P) {
            val extension = type?.substringAfter('/')?.replace("jpeg", "jpg") ?: "jpg"
            val target = File(folder, "$name.$extension")
            open(uri).use { source -> target.outputStream().use(source::copyTo) }
            return target.absolutePath
        }
        val target = File(folder, "$name.jpg")
        target.writeBytes(jpeg(uri, null))
        copyDateAndPlace(uri, target)
        return target.absolutePath
    }

    /** The photo as a JPG no larger than [maxSide]; rotation is applied. */
    private fun load(uri: Uri, maxSide: Int): ByteArray =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            jpeg(uri, maxSide)
        } else {
            open(uri).use(InputStream::readBytes)
        }

    @androidx.annotation.RequiresApi(Build.VERSION_CODES.P)
    private fun jpeg(uri: Uri, maxSide: Int?): ByteArray {
        val source = ImageDecoder.createSource(resolver, uri)
        val bitmap = ImageDecoder.decodeBitmap(source) { decoder, info, _ ->
            decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
            val side = maxOf(info.size.width, info.size.height)
            if (maxSide != null && side > maxSide) {
                decoder.setTargetSize(
                    maxOf(1, info.size.width * maxSide / side),
                    maxOf(1, info.size.height * maxSide / side),
                )
            }
        }
        return ByteArrayOutputStream().use {
            bitmap.compress(Bitmap.CompressFormat.JPEG, 88, it)
            bitmap.recycle()
            it.toByteArray()
        }
    }

    /** The photo's own date and place decide which address may be suggested. */
    private fun copyDateAndPlace(uri: Uri, target: File) {
        runCatching {
            val original = open(uri).use { ExifInterface(it) }
            val copy = ExifInterface(target.absolutePath)
            for (tag in KEPT_TAGS) original.getAttribute(tag)?.let { copy.setAttribute(tag, it) }
            copy.saveAttributes()
        }
    }

    private fun open(uri: Uri) = checkNotNull(resolver.openInputStream(uri))

    private companion object {
        const val MAX_PORTAL_BYTES = 15L * 1024 * 1024
        const val MAX_FOLDER_NAME = 200
        const val MAX_CROP_PIXELS = 24_000_000L
        val KEPT_TAGS = listOf(
            ExifInterface.TAG_DATETIME,
            ExifInterface.TAG_DATETIME_ORIGINAL,
            ExifInterface.TAG_GPS_LATITUDE,
            ExifInterface.TAG_GPS_LATITUDE_REF,
            ExifInterface.TAG_GPS_LONGITUDE,
            ExifInterface.TAG_GPS_LONGITUDE_REF,
        )
    }
}
