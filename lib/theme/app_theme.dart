import 'package:flutter/material.dart';

/// Shared CommNEUcate colors and component styling for both appearance modes.
class AppTheme {
  static const Color primary = Color(0xFF7C6AFF);
  static const Color secondary = Color(0xFF0FE0B0);
  static const Color darkBackground = Color(0xFF07070E);
  static const Color darkSurface = Color(0xFF111120);
  static const Color lightBackground = Color(0xFFF7F7F4);
  static const Color lightSurface = Color(0xFFFFFFFF);

  static ThemeData get darkTheme {
    const scheme = ColorScheme.dark(
      primary: primary,
      secondary: secondary,
      surface: darkSurface,
      onPrimary: darkBackground,
      onSecondary: darkBackground,
      onSurface: Colors.white,
      onSurfaceVariant: Colors.grey,
      surfaceContainerHigh: Color(0xFF1A1A2E),
      surfaceContainerHighest: Color(0xFF1E1E32),
    );

    return ThemeData.dark().copyWith(
      scaffoldBackgroundColor: darkBackground,
      canvasColor: darkBackground,
      dividerColor: const Color(0x1AFFFFFF),
      colorScheme: scheme,
      appBarTheme: const AppBarTheme(
        backgroundColor: darkBackground,
        elevation: 0,
        centerTitle: true,
        titleTextStyle: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.bold,
          color: Colors.white,
        ),
        iconTheme: IconThemeData(color: Colors.white),
        actionsIconTheme: IconThemeData(color: Colors.white),
      ),
      bottomNavigationBarTheme: const BottomNavigationBarThemeData(
        backgroundColor: darkSurface,
        selectedItemColor: primary,
        unselectedItemColor: Colors.grey,
      ),
      cardTheme: const CardThemeData(
        color: darkSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(16)),
          side: BorderSide(color: Color(0x1AFFFFFF)),
        ),
      ),
    );
  }

  static ThemeData get lightTheme {
    const background = lightBackground;
    const surface = lightSurface;
    const border = Color(0xFFE8E7E1);
    const text = Color(0xFF292A35);
    const mutedText = Color(0xFF697080);
    const scheme = ColorScheme.light(
      primary: primary,
      secondary: secondary,
      surface: surface,
      onPrimary: Colors.white,
      onSecondary: Color(0xFF10231D),
      onSurface: text,
      onSurfaceVariant: mutedText,
      outline: border,
      outlineVariant: border,
      surfaceContainerHigh: Color(0xFFF4F3EF),
      surfaceContainerHighest: Color(0xFFF0F0EC),
    );

    return ThemeData.light().copyWith(
      scaffoldBackgroundColor: background,
      canvasColor: background,
      dividerColor: border,
      colorScheme: scheme,
      textTheme: ThemeData.light().textTheme.apply(
        bodyColor: text,
        displayColor: text,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: background,
        foregroundColor: text,
        elevation: 0,
        centerTitle: true,
      ),
      bottomNavigationBarTheme: const BottomNavigationBarThemeData(
        backgroundColor: surface,
        selectedItemColor: primary,
        unselectedItemColor: mutedText,
        elevation: 0,
      ),
      cardTheme: const CardThemeData(
        color: surface,
        elevation: 1,
        shadowColor: Color(0x120F172A),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(16)),
          side: BorderSide(color: border),
        ),
      ),
      inputDecorationTheme: const InputDecorationTheme(
        filled: true,
        fillColor: surface,
        hintStyle: TextStyle(color: mutedText),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(12)),
          borderSide: BorderSide(color: border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(12)),
          borderSide: BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(12)),
          borderSide: BorderSide(color: primary, width: 1.5),
        ),
      ),
    );
  }
}
