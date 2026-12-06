import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'services/app_controller.dart';
import 'ui/home_page.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final controller = AppController();
  await controller.initialize();
  runApp(W820NBApp(controller: controller));
}

class W820NBApp extends StatelessWidget {
  final AppController controller;

  const W820NBApp({super.key, required this.controller});

  static String? get _platformFontFamily {
    if (kIsWeb) return null;
    if (Platform.isWindows) return 'Microsoft YaHei UI';
    return null;
  }

  static const List<String> _cjkFontFallbacks = [
    'Microsoft YaHei UI',
    'Microsoft YaHei',
    'PingFang SC',
    'Hiragino Sans GB',
    'Noto Sans CJK SC',
    'Source Han Sans SC',
    'WenQuanYi Micro Hei',
    'sans-serif',
  ];

  static ThemeData _buildTheme({
    required Color seedColor,
    required Brightness brightness,
    required Color surfaceColor,
  }) {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: seedColor,
      brightness: brightness,
      surface: surfaceColor,
    );
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      fontFamily: _platformFontFamily,
      fontFamilyFallback: _cjkFontFallbacks,
    );
    return base.copyWith(
      textTheme: base.textTheme.apply(
        fontFamily: _platformFontFamily,
        fontFamilyFallback: _cjkFontFallbacks,
      ),
      primaryTextTheme: base.primaryTextTheme.apply(
        fontFamily: _platformFontFamily,
        fontFamilyFallback: _cjkFontFallbacks,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'W820NB 智眠',
      debugShowCheckedModeBanner: false,
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [
        Locale('zh', 'CN'),
        Locale('en', 'US'),
      ],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      themeMode: ThemeMode.system,
      theme: _buildTheme(
        seedColor: const Color(0xFF2563EB),
        brightness: Brightness.light,
        surfaceColor: const Color(0xFFF7F8FA),
      ),
      darkTheme: _buildTheme(
        seedColor: const Color(0xFF38BDF8),
        brightness: Brightness.dark,
        surfaceColor: const Color(0xFF101216),
      ),
      home: HomePage(controller: controller),
    );
  }
}
