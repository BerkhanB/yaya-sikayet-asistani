package tr.yaya.sikayet.sikayet_uygulamasi

import android.os.Bundle
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterFragmentActivity() {
    private val galleryPhotos by lazy { GalleryPhotos(this) }

    override fun onCreate(savedInstanceState: Bundle?) {
        galleryPhotos
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        galleryPhotos.listen(flutterEngine.dartExecutor.binaryMessenger)
    }

    override fun onDestroy() {
        galleryPhotos.close()
        super.onDestroy()
    }
}
