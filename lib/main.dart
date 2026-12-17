import 'package:flutter/material.dart';

import 'common/shape.dart';
import 'l10n/generated/strings.dart';
import 'views/dashboard.dart';

void main() => runApp(const FunClash());

class FunClash extends StatelessWidget {
  const FunClash({super.key});

  ThemeData _theme(Brightness brightness) {
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xff12675e),
      brightness: brightness,
    );
    const buttons = ButtonStyle(
      shape: WidgetStatePropertyAll(AppShape.control),
    );
    return ThemeData(
      colorScheme: scheme,
      filledButtonTheme: const FilledButtonThemeData(style: buttons),
      textButtonTheme: const TextButtonThemeData(style: buttons),
      snackBarTheme: const SnackBarThemeData(shape: AppShape.control),
      popupMenuTheme: const PopupMenuThemeData(shape: AppShape.control),
    );
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'FunClash',
    debugShowCheckedModeBanner: false,
    theme: _theme(Brightness.light),
    darkTheme: _theme(Brightness.dark),
    localizationsDelegates: Strings.localizationsDelegates,
    supportedLocales: Strings.supportedLocales,
    home: const Dashboard(),
  );
}
