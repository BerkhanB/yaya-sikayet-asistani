import 'package:material_ui/material_ui.dart';

import 'app/app_controller.dart';
import 'app/app_theme.dart';
import 'features/home/home_shell.dart';
import 'features/shared/keyboard.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final controller = AppController()..initialize();
  runApp(SikayetUygulamasiApp(controller: controller));
}

class SikayetUygulamasiApp extends StatelessWidget {
  final AppController controller;

  const SikayetUygulamasiApp({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: controller.theme,
      builder: (_, themeMode, _) => MaterialApp(
        title: 'Yaya Şikayet Asistanı',
        debugShowCheckedModeBanner: false,
        locale: const Locale('tr', 'TR'),
        supportedLocales: const [
          Locale('tr', 'TR'),
          Locale('en', 'US'),
        ],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        themeMode: themeMode,
        home: StillWhenCovered(child: HomeShell(controller: controller)),
      ),
    );
  }
}
