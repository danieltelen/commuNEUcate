import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../services/push_notification_service.dart';
import '../theme/app_theme_controller.dart';
import 'login_screen.dart';

class AdminProfileScreen extends StatefulWidget {
  const AdminProfileScreen({super.key});

  @override
  State<AdminProfileScreen> createState() => _AdminProfileScreenState();
}

class _AdminProfileScreenState extends State<AdminProfileScreen> {
  String _adminEmail = 'Loading...';

  @override
  void initState() {
    super.initState();
    _fetchAdminDetails();
  }

  void _fetchAdminDetails() {
    final user = Supabase.instance.client.auth.currentUser;
    if (user != null && user.email != null) {
      setState(() {
        _adminEmail = user.email!;
      });
    } else {
      setState(() {
        _adminEmail = 'admin@admin.com';
      });
    }
  }

  Future<void> _handleLogout() async {
    try {
      await PushNotificationService().clearUserContext();
      await Supabase.instance.client.auth.signOut();
      if (mounted) {
        Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(builder: (context) => const LoginScreen()),
          (route) => false,
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Error logging out: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Admin Settings'),
        automaticallyImplyLeading: false,
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const CircleAvatar(
            radius: 50,
            backgroundColor: Color(0xFF0FE0B0),
            child: Icon(
              Icons.admin_panel_settings,
              size: 50,
              color: Colors.black,
            ),
          ),
          const SizedBox(height: 16),
          const Center(
            child: Text(
              'System Administrator',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
            ),
          ),
          Center(
            child: Text(
              _adminEmail,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(height: 32),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  secondary: Icon(
                    Theme.of(context).brightness == Brightness.dark
                        ? Icons.dark_mode_outlined
                        : Icons.light_mode_outlined,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  title: const Text('Dark mode'),
                  subtitle: const Text('Choose a comfortable appearance'),
                  value: Theme.of(context).brightness == Brightness.dark,
                  onChanged: (isDark) => AppThemeScope.of(
                    context,
                  ).setThemeMode(isDark ? ThemeMode.dark : ThemeMode.light),
                ),
                Divider(height: 1, color: Theme.of(context).dividerColor),
                ValueListenableBuilder<bool>(
                  valueListenable: PushNotificationService().enabledNotifier,
                  builder: (context, enabled, _) => SwitchListTile(
                    secondary: Icon(
                      enabled
                          ? Icons.notifications_active_outlined
                          : Icons.notifications_off_outlined,
                      color: const Color(0xFF0FE0B0),
                    ),
                    title: const Text('Push notifications'),
                    subtitle: const Text(
                      'Receive alerts for new reports, claims & messages',
                    ),
                    value: enabled,
                    onChanged: (value) =>
                        PushNotificationService().setEnabled(value),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: ListTile(
              leading: const Icon(Icons.logout, color: Colors.redAccent),
              title: const Text(
                'Logout',
                style: TextStyle(color: Colors.redAccent),
              ),
              onTap: _handleLogout,
            ),
          ),
        ],
      ),
    );
  }
}
