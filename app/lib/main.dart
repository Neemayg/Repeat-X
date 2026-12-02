import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdfrx/pdfrx.dart';

import 'data/database.dart';
import 'data/key_store.dart';
import 'screens/splash_screen.dart';
import 'screens/subjects_screen.dart';
import 'screens/welcome_screen.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // PDF text and page rendering for on-device reading (PDFium).
  await pdfrxFlutterInitialize();
  final keys = KeyStore();
  final services = Services(keys: keys, db: await AppDatabase.open());
  services.themeMode.value = switch (await keys.readPref('theme')) {
    'light' => ThemeMode.light,
    'dark' => ThemeMode.dark,
    _ => ThemeMode.system,
  };
  final onboarded = await keys.readPref('onboarded') == '1';
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  runApp(RepeatXApp(services: services, onboarded: onboarded));
}

/// App-wide services, handed down through [ServicesScope].
class Services {
  Services({required this.keys, required this.db});
  final KeyStore keys;
  final AppDatabase db;
  final themeMode = ValueNotifier(ThemeMode.system);

  Future<void> setThemeMode(ThemeMode mode) async {
    themeMode.value = mode;
    await keys.savePref('theme', mode.name);
  }
}

class ServicesScope extends InheritedWidget {
  const ServicesScope({super.key, required this.services, required super.child});
  final Services services;

  static Services of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ServicesScope>()!.services;

  @override
  bool updateShouldNotify(ServicesScope oldWidget) => services != oldWidget.services;
}

class RepeatXApp extends StatelessWidget {
  const RepeatXApp({super.key, required this.services, required this.onboarded});
  final Services services;
  final bool onboarded;

  @override
  Widget build(BuildContext context) {
    return ServicesScope(
      services: services,
      child: ValueListenableBuilder<ThemeMode>(
        valueListenable: services.themeMode,
        builder: (_, mode, __) => MaterialApp(
          title: 'RepeatX',
          debugShowCheckedModeBanner: false,
          theme: RX.theme(Brightness.light),
          darkTheme: RX.theme(Brightness.dark),
          themeMode: mode,
          themeAnimationDuration: Motion.medium,
          themeAnimationCurve: Motion.curve,
          home: SplashScreen(next: onboarded ? const SubjectsScreen() : const WelcomeScreen()),
        ),
      ),
    );
  }
}
