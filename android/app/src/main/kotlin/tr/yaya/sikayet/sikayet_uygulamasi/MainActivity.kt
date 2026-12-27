package tr.yaya.sikayet.sikayet_uygulamasi

import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(messenger, "${GalleryStrip.VIEW_TYPE}/support")
            .setMethodCallHandler { call, result ->
                if (call.method == "isSupported") {
                    result.success(GalleryStrip.isSupported())
                } else {
                    result.notImplemented()
                }
            }
        flutterEngine.platformViewsController.registry.registerViewFactory(
            GalleryStrip.VIEW_TYPE,
            GalleryStripFactory(this, messenger),
        )
    }
}
