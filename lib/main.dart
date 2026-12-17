import 'package:flutter/material.dart';

import 'common/shape.dart';
import 'l10n/generated/strings.dart';
import 'views/dashboard.dart';

void main() => runApp(const FunClash());

class FunClash extends StatefulWidget {
  const FunClash({super.key});

  @override
  State<FunClash> createState() => _FunClashState();
}

class _FunClashState extends State<FunClash> {
  ThemeMode mode = ThemeMode.system;
  Locale? locale;

  ThemeData _theme(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final scheme =
        ColorScheme.fromSeed(
          seedColor: const Color(0xff803873),
          brightness: brightness,
        ).copyWith(
          onPrimary: dark ? const Color(0xff4c1643) : Colors.white,
          surface: dark ? const Color(0xff161315) : const Color(0xfffff7f9),
          surfaceContainerLowest: dark ? const Color(0xff231f21) : Colors.white,
          surfaceContainerLow: dark
              ? const Color(0xff231f21)
              : const Color(0xfff4ebee),
          surfaceContainer: dark
              ? const Color(0xff2d272b)
              : const Color(0xffeee6e8),
          secondaryContainer: dark
              ? const Color(0xff403039)
              : const Color(0xffe6d7e0),
          primary: dark ? const Color(0xffffabec) : const Color(0xff7e3772),
          primaryContainer: dark
              ? const Color(0xff5d3c55)
              : const Color(0xffffd3f3),
          outlineVariant: dark
              ? const Color(0xff41393d)
              : const Color(0xffe4dbdf),
        );
    const buttons = ButtonStyle(
      shape: WidgetStatePropertyAll(AppShape.control),
    );
    return ThemeData(
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      filledButtonTheme: const FilledButtonThemeData(style: buttons),
      textButtonTheme: const TextButtonThemeData(style: buttons),
      snackBarTheme: const SnackBarThemeData(
        shape: AppShape.control,
        behavior: SnackBarBehavior.floating,
      ),
      popupMenuTheme: const PopupMenuThemeData(shape: AppShape.control),
      dialogTheme: const DialogThemeData(shape: AppShape.surface),
      iconButtonTheme: const IconButtonThemeData(
        style: ButtonStyle(shape: WidgetStatePropertyAll(AppShape.pill)),
      ),
      switchTheme: SwitchThemeData(
        trackColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) ? scheme.primary : null,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'FunClash',
    debugShowCheckedModeBanner: false,
    theme: _theme(Brightness.light),
    darkTheme: _theme(Brightness.dark),
    themeMode: mode,
    locale: locale,
    localizationsDelegates: Strings.localizationsDelegates,
    supportedLocales: Strings.supportedLocales,
    home: Dashboard(
      mode: mode,
      locale: locale,
      changeMode: (value) => setState(() => mode = value),
      changeLocale: (value) => setState(() => locale = value),
    ),
  );
}
