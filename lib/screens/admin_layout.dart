import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../services/push_notification_service.dart';
import 'admin_dashboard_screen.dart';
import 'admin_approvals_screen.dart';
import 'admin_scan_screen.dart';
import 'admin_disputes_screen.dart';
import 'admin_profile_screen.dart';

class AdminLayout extends StatefulWidget {
  const AdminLayout({super.key});

  @override
  State<AdminLayout> createState() => _AdminLayoutState();
}

class _AdminLayoutState extends State<AdminLayout> {
  int _currentIndex = 0;
  StreamSubscription<Map<String, dynamic>>? _tapSub;
  RealtimeChannel? _adminReportsChannel;
  RealtimeChannel? _adminClaimsChannel;
  RealtimeChannel? _adminMessagesChannel;

  @override
  void initState() {
    super.initState();
    _setupAdminNotifications();
  }

  Future<void> _setupAdminNotifications() async {
    final user = Supabase.instance.client.auth.currentUser;
    final push = PushNotificationService();
    await push.init(requestPermission: true);
    if (user != null) {
      await push.saveUserContext(userId: user.id, role: 'admin');
      await push.registerBackgroundSync();
      await push.runBackgroundSync();
    }

    _tapSub = push.onNotificationTap.listen(_handleNotificationTap);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final pending = push.consumePendingTap();
      if (pending != null) {
        _handleNotificationTap(pending);
      }
    });

    final supabase = Supabase.instance.client;
    try {
      _adminReportsChannel = supabase
          .channel('admin:reports_push')
          .onPostgresChanges(
            event: PostgresChangeEvent.insert,
            schema: 'public',
            table: 'reports',
            callback: (payload) {
              final r = payload.newRecord;
              if (r['status'] == 'pending_review') {
                unawaited(
                  push.showNotification(
                    stableKey: 'admin_rpt_${r['id']}_v${r['revalidation_count'] ?? 0}',
                    title: 'New Found Item Report',
                    body:
                        '"${r['item_name'] ?? 'Item'}" at ${r['location_found'] ?? 'campus'} needs approval.',
                    payload: {'target': 'admin_approvals', 'reportId': r['id']},
                  ),
                );
              }
            },
          )
          .subscribe();

      _adminClaimsChannel = supabase
          .channel('admin:claims_push')
          .onPostgresChanges(
            event: PostgresChangeEvent.insert,
            schema: 'public',
            table: 'claims',
            callback: (payload) {
              final c = payload.newRecord;
              if (c['status'] == 'pending') {
                unawaited(
                  push.showNotification(
                    stableKey: 'admin_claim_${c['id']}',
                    title: 'New Ownership Claim Request',
                    body:
                        'A user submitted a claim for report #${c['report_id']}. Tap to verify.',
                    payload: {
                      'target': 'admin_approvals',
                      'reportId': c['report_id'],
                    },
                  ),
                );
              }
            },
          )
          .subscribe();

      if (user != null) {
        _adminMessagesChannel = supabase
            .channel('admin:messages_push')
            .onPostgresChanges(
              event: PostgresChangeEvent.insert,
              schema: 'public',
              table: 'messages',
              callback: (payload) {
                final m = payload.newRecord;
                if (m['receiver_id'] == user.id) {
                  unawaited(
                    push.showNotification(
                      stableKey: 'chat_${m['id']}',
                      title: 'New User Message',
                      body: m['content']?.toString() ?? '',
                      payload: {'target': 'admin_messages'},
                    ),
                  );
                }
              },
            )
            .subscribe();
      }
    } catch (e) {
      debugPrint('Admin realtime push setup error: $e');
    }
  }

  void _handleNotificationTap(Map<String, dynamic> payload) {
    if (!mounted) return;
    final target = payload['target']?.toString() ?? 'admin_approvals';
    final nextIndex = switch (target) {
      'admin_disputes' => 3,
      'admin_settings' => 4,
      _ => 1,
    };
    setState(() => _currentIndex = nextIndex);
  }

  @override
  void dispose() {
    _tapSub?.cancel();
    final supabase = Supabase.instance.client;
    if (_adminReportsChannel != null) supabase.removeChannel(_adminReportsChannel!);
    if (_adminClaimsChannel != null) supabase.removeChannel(_adminClaimsChannel!);
    if (_adminMessagesChannel != null) supabase.removeChannel(_adminMessagesChannel!);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // If the screen width is 800 or more, treat it as Desktop/Web layout
    final isDesktop = MediaQuery.of(context).size.width >= 800;

    if (isDesktop) {
      return Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        body: Row(
          children: [
            _buildSidebar(context),
            Expanded(child: _buildBody()),
          ],
        ),
      );
    } else {
      return _buildMobileLayout(context);
    }
  }

  Widget _buildSidebar(BuildContext context) {
    return Container(
      width: 260,
      color: Theme.of(context).colorScheme.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 40, 24, 32),
            child: Text(
              'CommuNEUcate\nAdmin Portal',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: Theme.of(context).colorScheme.onSurface,
                height: 1.3,
              ),
            ),
          ),
          Expanded(
            child: ListView(
              children: [
                _buildSidebarItem(
                  context,
                  Icons.dashboard_outlined,
                  Icons.dashboard,
                  'Dashboard',
                  0,
                ),
                _buildSidebarItem(
                  context,
                  Icons.verified_outlined,
                  Icons.verified,
                  'Approvals',
                  1,
                ),
                _buildSidebarItem(
                  context,
                  Icons.qr_code_scanner,
                  Icons.qr_code_scanner,
                  'Scan QR',
                  2,
                ),
                _buildSidebarItem(
                  context,
                  Icons.gavel_outlined,
                  Icons.gavel,
                  'Disputes',
                  3,
                ),
                _buildSidebarItem(
                  context,
                  Icons.admin_panel_settings_outlined,
                  Icons.admin_panel_settings,
                  'Settings',
                  4,
                ),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.all(24.0),
            child: Text(
              'Version 1.0 (Web)',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSidebarItem(
    BuildContext context,
    IconData iconOutlined,
    IconData iconFilled,
    String label,
    int index,
  ) {
    final isSelected = _currentIndex == index;
    return InkWell(
      onTap: () => setState(() => _currentIndex = index),
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
        decoration: BoxDecoration(
          color: isSelected
              ? const Color(0xFF0FE0B0).withValues(alpha: 0.1)
              : Colors.transparent,
          border: Border(
            left: BorderSide(
              color: isSelected ? const Color(0xFF0FE0B0) : Colors.transparent,
              width: 4,
            ),
          ),
        ),
        child: Row(
          children: [
            Icon(
              isSelected ? iconFilled : iconOutlined,
              color: isSelected
                  ? const Color(0xFF0FE0B0)
                  : Theme.of(context).colorScheme.onSurfaceVariant,
              size: 24,
            ),
            const SizedBox(width: 16),
            Text(
              label,
              style: TextStyle(
                fontSize: 16,
                color: isSelected
                    ? const Color(0xFF0FE0B0)
                    : Theme.of(context).colorScheme.onSurfaceVariant,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMobileLayout(BuildContext context) {
    return Scaffold(
      body: _buildBody(),
      bottomNavigationBar: BottomAppBar(
        color: Theme.of(context).colorScheme.surface,
        shape: const CircularNotchedRectangle(),
        notchMargin: 8,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12.0),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _buildNavItem(
                context,
                Icons.dashboard_outlined,
                Icons.dashboard,
                'Dashboard',
                0,
              ),
              _buildNavItem(
                context,
                Icons.verified_outlined,
                Icons.verified,
                'Approvals',
                1,
              ),
              const SizedBox(width: 48), // Space for FAB
              _buildNavItem(
                context,
                Icons.gavel_outlined,
                Icons.gavel,
                'Disputes',
                3,
              ),
              _buildNavItem(
                context,
                Icons.admin_panel_settings_outlined,
                Icons.admin_panel_settings,
                'Settings',
                4,
              ),
            ],
          ),
        ),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
      floatingActionButton: Transform.translate(
        offset: const Offset(0, 15), // Lowers the FAB by 15 pixels
        child: FloatingActionButton(
          backgroundColor: const Color(0xFF0FE0B0),
          onPressed: () => setState(() => _currentIndex = 2),
          elevation: 0,
          child: Icon(
            Icons.qr_code_scanner,
            color: Theme.of(context).colorScheme.onSecondary,
            size: 28,
          ),
        ),
      ),
    );
  }

  Widget _buildNavItem(
    BuildContext context,
    IconData iconOutlined,
    IconData iconFilled,
    String label,
    int index,
  ) {
    final isSelected = _currentIndex == index;
    return InkWell(
      onTap: () => setState(() => _currentIndex = index),
      customBorder: const CircleBorder(),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4.0, vertical: 2.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              isSelected ? iconFilled : iconOutlined,
              color: isSelected
                  ? const Color(0xFF0FE0B0)
                  : Theme.of(context).colorScheme.onSurfaceVariant,
              size: 24,
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                fontSize: 10,
                color: isSelected
                    ? const Color(0xFF0FE0B0)
                    : Theme.of(context).colorScheme.onSurfaceVariant,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody() {
    switch (_currentIndex) {
      case 0:
        return const AdminDashboardScreen();
      case 1:
        return AdminApprovalsScreen(
          onNavigate: (index) {
            setState(() {
              _currentIndex = index;
            });
          },
        );
      case 2:
        return const AdminScanScreen();
      case 3:
        return AdminDisputesScreen(
          onNavigate: (index) {
            setState(() {
              _currentIndex = index;
            });
          },
        );
      case 4:
        return const AdminProfileScreen();
      default:
        return const SizedBox();
    }
  }
}
