package io.github.berkhanb.yayasikayet

import android.os.Bundle
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine

/** The only screen of the app; `.MainActivity` is the alias that starts it. */
class AppActivity : FlutterFragmentActivity() {
    private val galleryPhotos by lazy { GalleryPhotos(this) }

    override fun onCreate(savedInstanceState: Bundle?) {
        galleryPhotos
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        galleryPhotos.listen(flutterEngine.dartExecutor.binaryMessenger)
        AppIcon(applicationContext).listen(flutterEngine.dartExecutor.binaryMessenger)
    }

    override fun onDestroy() {
        galleryPhotos.close()
        super.onDestroy()
    }
}
