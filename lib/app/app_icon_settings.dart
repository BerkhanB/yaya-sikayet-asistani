import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Icons the user can choose for the home screen; drawn by
/// `scripts/build_app_icons.py`.
enum AppIcon {
  walk('Yürüyen'),
  wheelchair('Tekerlekli sandalye');

  const AppIcon(this.label);

  final String label;

  String get asset => 'assets/app_icons/$name.png';
}

/// The chosen icon; null where it cannot be changed (only Android can).
/// Android keeps the choice itself, so the app stores nothing about it.
class AppIconSettings extends ValueNotifier<AppIcon?> {
  static const channel = MethodChannel('yaya/app_icon');

  AppIconSettings() : super(null);

  Future<void> load() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      value = AppIcon.values
          .asNameMap()[await channel.invokeMethod<String>('current')];
    } on MissingPluginException {
      value = null;
    } on PlatformException {
      value = null;
    }
  }

  Future<void> select(AppIcon icon) async {
    if (value == null || value == icon) return;
    await channel.invokeMethod<void>('select', icon.name);
    value = icon;
  }

  Future<void> clear() => select(AppIcon.walk);
}
