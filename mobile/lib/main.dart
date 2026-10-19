import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'core/controller.dart';
import 'ui/app.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final controller = AppController(SecureVault(), localOnly: true);
  runApp(BuxgalterApp(controller));
  unawaited(controller.restore());
}

class BuxgalterApp extends StatelessWidget {
  const BuxgalterApp(this.controller, {super.key});
  final AppController controller;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) => MaterialApp(
      key: ValueKey(controller.navigationKey),
      title: 'AI Buxgalter',
      debugShowCheckedModeBanner: false,
      locale: Locale(controller.locale),
      supportedLocales: const [Locale('uz'), Locale('ru')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff087f72)),
        scaffoldBackgroundColor: const Color(0xfff4f7f6),
        inputDecorationTheme: const InputDecorationTheme(
          border: OutlineInputBorder(),
          filled: true,
          fillColor: Colors.white,
        ),
      ),
      home: Workspace(controller),
    ),
  );
}
