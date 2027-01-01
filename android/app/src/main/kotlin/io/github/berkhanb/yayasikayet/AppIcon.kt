package io.github.berkhanb.yayasikayet

import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * The icon on the home screen. Each one is an activity-alias of the manifest
 * and exactly one is enabled; Android keeps the choice, the app stores nothing.
 * Dart side: app_icon_settings.dart.
 */
class AppIcon(private val context: Context) {
    private val packages: PackageManager = context.packageManager

    fun listen(messenger: BinaryMessenger) =
        MethodChannel(messenger, "yaya/app_icon").setMethodCallHandler(::handle)

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "current" -> result.success(if (isEnabled(WHEELCHAIR)) "wheelchair" else "walk")
            "select" -> {
                val wheelchair = call.arguments == "wheelchair"
                // The new one first, so the app is never without an icon.
                enable(if (wheelchair) WHEELCHAIR else WALK, true)
                enable(if (wheelchair) WALK else WHEELCHAIR, false)
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun component(alias: String) =
        ComponentName(context.packageName, AppActivity::class.java.name.substringBeforeLast('.') + alias)

    private fun isEnabled(alias: String) =
        packages.getComponentEnabledSetting(component(alias)) ==
            PackageManager.COMPONENT_ENABLED_STATE_ENABLED

    private fun enable(alias: String, on: Boolean) = packages.setComponentEnabledSetting(
        component(alias),
        if (on) PackageManager.COMPONENT_ENABLED_STATE_ENABLED
        else PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
        PackageManager.DONT_KILL_APP,
    )

    private companion object {
        // Phones remember these names: never rename or remove one.
        const val WALK = ".MainActivity"
        const val WHEELCHAIR = ".WheelchairIcon"
    }
}
