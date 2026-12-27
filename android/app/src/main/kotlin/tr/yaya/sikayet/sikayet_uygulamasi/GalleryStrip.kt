package tr.yaya.sikayet.sikayet_uygulamasi

import android.content.Context
import android.graphics.Bitmap
import android.graphics.ImageDecoder
import android.media.ExifInterface
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ext.SdkExtensions
import android.view.SurfaceView
import android.view.View
import android.widget.photopicker.EmbeddedPhotoPickerFeatureInfo
import android.widget.photopicker.EmbeddedPhotoPickerProviderFactory
import android.widget.photopicker.EmbeddedPhotoPickerSession
import androidx.annotation.RequiresApi
import androidx.annotation.RequiresExtension
import androidx.photopicker.embedded.EmbeddedPhotoPickerView
import androidx.photopicker.embedded.ExperimentalPhotoPickerApi
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import java.io.File
import java.util.UUID
import java.util.concurrent.Executors

/**
 * Android's own photo picker inside the camera screen. Needs no photo permission:
 * the app only receives the photo the user taps (Android 14+, SDK extension 15+).
 */
object GalleryStrip {
    const val VIEW_TYPE = "yaya/gallery_strip"

    fun isSupported(): Boolean =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE &&
            SdkExtensions.getExtensionVersion(Build.VERSION_CODES.UPSIDE_DOWN_CAKE) >= 15
}

class GalleryStripFactory(
    private val activityContext: Context,
    private val messenger: BinaryMessenger,
) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    // The picker needs the activity, not Flutter's wrapped view context.
    @android.annotation.SuppressLint("NewApi")
    override fun create(context: Context?, viewId: Int, args: Any?): PlatformView {
        val channel = MethodChannel(messenger, "${GalleryStrip.VIEW_TYPE}/$viewId")
        return try {
            check(GalleryStrip.isSupported()) { "Embedded photo picker is not available" }
            GalleryStripView(activityContext, channel)
        } catch (error: Throwable) {
            UnavailableStripView(activityContext, channel)
        }
    }
}

/** Tells Flutter to show its gallery button instead of crashing the camera screen. */
private class UnavailableStripView(context: Context, channel: MethodChannel) : PlatformView {
    private val empty = View(context)

    init {
        Handler(Looper.getMainLooper()).post { channel.invokeMethod("unavailable", null) }
    }

    override fun getView(): View = empty

    override fun dispose() = Unit
}

@OptIn(ExperimentalPhotoPickerApi::class)
@RequiresApi(Build.VERSION_CODES.UPSIDE_DOWN_CAKE)
@RequiresExtension(extension = Build.VERSION_CODES.UPSIDE_DOWN_CAKE, version = 15)
private class GalleryStripView(
    private val context: Context,
    private val channel: MethodChannel,
) : PlatformView, EmbeddedPhotoPickerView.EmbeddedPhotoPickerStateChangeListener {
    private val main = Handler(Looper.getMainLooper())
    private val copier = Executors.newSingleThreadExecutor()
    private var disposed = false

    private val picker = EmbeddedPhotoPickerView(context).apply {
        addEmbeddedPhotoPickerStateChangeListener(this@GalleryStripView)
        setProvider(EmbeddedPhotoPickerProviderFactory.create(context))
    }

    /**
     * Setting the feature info opens the session. The library throws on the main
     * thread when the view has no window yet, so wait until it is laid out.
     */
    private val openWhenLaidOut = object : View.OnLayoutChangeListener {
        override fun onLayoutChange(
            view: View, left: Int, top: Int, right: Int, bottom: Int,
            oldLeft: Int, oldTop: Int, oldRight: Int, oldBottom: Int,
        ) {
            if (right <= left || bottom <= top) return
            view.removeOnLayoutChangeListener(this)
            view.post { openSession() }
        }
    }

    init {
        picker.addOnLayoutChangeListener(openWhenLaidOut)
    }

    private fun openSession() {
        if (disposed) return
        val surface = picker.getChildAt(0) as? SurfaceView
        if (!picker.isAttachedToWindow || surface?.hostToken == null) {
            send("unavailable", null)
            return
        }
        picker.setEmbeddedPhotoPickerFeatureInfo(
            EmbeddedPhotoPickerFeatureInfo.Builder()
                .setMaxSelectionLimit(1)
                .setMimeTypes(listOf("image/*"))
                .build(),
        )
    }

    override fun getView(): View = picker

    override fun dispose() {
        disposed = true
        picker.removeOnLayoutChangeListener(openWhenLaidOut)
        picker.removeEmbeddedPhotoPickerStateChangeListener(this)
        copier.shutdown()
    }

    override fun onSessionOpened(newSession: EmbeddedPhotoPickerSession) = Unit

    override fun onSessionError(throwable: Throwable) = send("unavailable", null)

    override fun onUriPermissionGranted(uris: List<Uri>) {
        val uri = uris.firstOrNull() ?: return
        copier.execute {
            val path = runCatching { copyToCache(uri) }.getOrNull()
            if (path == null) send("unavailable", null) else send("picked", path)
        }
    }

    override fun onUriPermissionRevoked(uris: List<Uri>) = Unit

    override fun onSelectionComplete() = Unit

    private fun send(method: String, argument: Any?) {
        main.post { if (!disposed) channel.invokeMethod(method, argument) }
    }

    /**
     * Access to the picked photo ends with the session, so keep a private copy.
     * 112 accepts only JPG/PNG up to 15 MB; anything else is saved as JPG.
     */
    private fun copyToCache(uri: Uri): String {
        val resolver = context.contentResolver
        val size = resolver.openAssetFileDescriptor(uri, "r")?.use { it.length } ?: 0L
        val extension = when (resolver.getType(uri)) {
            "image/jpeg" -> "jpg"
            "image/png" -> "png"
            else -> null
        }
        if (extension != null && size <= MAX_PORTAL_BYTES) {
            val target = File(context.cacheDir, "strip_${UUID.randomUUID()}.$extension")
            open(uri).use { source -> target.outputStream().use(source::copyTo) }
            return target.absolutePath
        }

        val jpeg = File(context.cacheDir, "strip_${UUID.randomUUID()}.jpg")
        // ImageDecoder already applies the photo's rotation.
        val bitmap = ImageDecoder.decodeBitmap(ImageDecoder.createSource(resolver, uri)) { decoder, _, _ ->
            decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
        }
        jpeg.outputStream().use { bitmap.compress(Bitmap.CompressFormat.JPEG, 88, it) }
        bitmap.recycle()
        // The photo's own date decides whether "here and now" may be used.
        runCatching {
            val original = open(uri).use { ExifInterface(it) }
            val copy = ExifInterface(jpeg.absolutePath)
            for (tag in listOf(ExifInterface.TAG_DATETIME, ExifInterface.TAG_DATETIME_ORIGINAL)) {
                original.getAttribute(tag)?.let { copy.setAttribute(tag, it) }
            }
            copy.saveAttributes()
        }
        return jpeg.absolutePath
    }

    private fun open(uri: Uri) = checkNotNull(context.contentResolver.openInputStream(uri))

    private companion object {
        const val MAX_PORTAL_BYTES = 15L * 1024 * 1024
    }
}
