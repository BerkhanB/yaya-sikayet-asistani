package tr.yaya.sikayet.sikayet_uygulamasi

import android.content.ContentResolver
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.ImageDecoder
import android.media.ExifInterface
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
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
import java.util.concurrent.Executors

/**
 * Android's standard photo picker, keeping lasting access to the chosen photo
 * (no permission needed). Past complaints show the original from the gallery
 * instead of a copy. Dart side: gallery_photos_mobile.dart.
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

    private fun isReadable(uri: Uri): Boolean =
        resolver.persistedUriPermissions.any { it.uri == uri && it.isReadPermission } &&
            runCatching { open(uri).use { it.read() >= 0 } }.getOrDefault(false)

    /**
     * Temporary file for plate reading and the official form. Its folder name is
     * the link to the original; without lasting access it has no link.
     */
    private fun workingCopy(uri: Uri): String {
        val link = Base64.encodeToString(
            uri.toString().toByteArray(),
            Base64.URL_SAFE or Base64.NO_WRAP or Base64.NO_PADDING,
        )
        val keepsAccess = link.length <= MAX_FOLDER_NAME && runCatching {
            resolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }.isSuccess
        val folder = File(activity.cacheDir, "gallery/" + if (keepsAccess) link else "unlinked")
        folder.mkdirs()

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
