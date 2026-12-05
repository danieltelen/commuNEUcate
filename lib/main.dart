import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:workmanager/workmanager.dart';
import 'services/push_notification_service.dart';
import 'theme/app_theme.dart';
import 'theme/app_theme_controller.dart';
import 'screens/login_screen.dart';
import 'widgets/network_wrapper.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Supabase.initialize(
    url: supabaseProjectUrl,
    publishableKey: supabasePublishableKey,
  );

  if (!kIsWeb && Platform.isAndroid) {
    await Workmanager().initialize(notificationBackgroundDispatcher);
  }
  await PushNotificationService().init();

  final themeController = await AppThemeController.load();
  runApp(QRASApp(themeController: themeController));
}

class QRASApp extends StatelessWidget {
  const QRASApp({required this.themeController, super.key});

  final AppThemeController themeController;

  @override
  Widget build(BuildContext context) {
    return AppThemeScope(
      controller: themeController,
      child: AnimatedBuilder(
        animation: themeController,
        builder: (context, _) => MaterialApp(
          title: 'CommNEUcate',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: themeController.themeMode,
          builder: (context, child) {
            return NetworkWrapper(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  if (constraints.maxWidth < 1200) return child!;
                  return Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1440),
                      child: child,
                    ),
                  );
                },
              ),
            );
          },
          home: const LoginScreen(),
        ),
      ),
    );
  }
}
