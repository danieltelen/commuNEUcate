import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppThemeController extends ChangeNotifier {
  static const _preferenceKey = 'communeucate-app-theme';

  AppThemeController._(this._themeMode);

  ThemeMode _themeMode;
  ThemeMode get themeMode => _themeMode;

  static Future<AppThemeController> load() async {
    final preferences = await SharedPreferences.getInstance();
    final savedTheme = preferences.getString(_preferenceKey);
    return AppThemeController._(
      savedTheme == 'light' ? ThemeMode.light : ThemeMode.dark,
    );
  }

  Future<void> setThemeMode(ThemeMode themeMode) async {
    if (_themeMode == themeMode) return;
    _themeMode = themeMode;
    notifyListeners();

    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(
      _preferenceKey,
      themeMode == ThemeMode.light ? 'light' : 'dark',
    );
  }
}

class AppThemeScope extends InheritedNotifier<AppThemeController> {
  const AppThemeScope({
    required AppThemeController controller,
    required super.child,
    super.key,
  }) : super(notifier: controller);

  static AppThemeController of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppThemeScope>();
    assert(scope != null, 'AppThemeScope is missing above this context.');
    return scope!.notifier!;
  }
}
