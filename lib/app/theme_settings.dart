import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The user's choice of light or dark look; follows the phone until changed.
class ThemeSettings extends ValueNotifier<ThemeMode> {
  static const _key = 'theme_mode';

  ThemeSettings() : super(ThemeMode.system);

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    value = ThemeMode.values.asNameMap()[prefs.getString(_key)] ??
        ThemeMode.system;
  }

  Future<void> select(ThemeMode mode) async {
    value = mode;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, mode.name);
  }

  Future<void> clear() async {
    value = ThemeMode.system;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key);
  }
}
