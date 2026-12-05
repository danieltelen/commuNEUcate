import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../services/notification_service.dart';
import '../services/push_notification_service.dart';
import 'home_screen.dart';
import 'browse_screen.dart';
import 'report_screen.dart';
import 'alerts_screen.dart';
import 'profile_screen.dart';
import 'item_details_screen.dart';
import 'unclaimed_items_list_screen.dart';
import 'chat_screen.dart';

class MainLayout extends StatefulWidget {
  const MainLayout({super.key});

  @override
  State<MainLayout> createState() => _MainLayoutState();
}

class _MainLayoutState extends State<MainLayout> {
  int _currentIndex = 0;

  StreamSubscription<Map<String, dynamic>>? _tapSub;

  @override
  void initState() {
    super.initState();
    NotificationService().addListener(_onNotificationsChanged);
    NotificationService().init();
    _tapSub = PushNotificationService().onNotificationTap.listen(_handleNotificationTap);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final pending = PushNotificationService().consumePendingTap();
      if (pending != null) {
        _handleNotificationTap(pending);
      }
    });
  }

  Future<void> _handleNotificationTap(Map<String, dynamic> payload) async {
    if (!mounted) return;
    final target = payload['target']?.toString() ?? 'alerts';
    if (target == 'unclaimed_list') {
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const UnclaimedItemsListScreen()),
      );
      return;
    }
    if (target == 'item_detail' && payload['reportId'] != null) {
      try {
        final item = await Supabase.instance.client
            .from('reports')
            .select('*')
            .eq('id', payload['reportId'])
            .maybeSingle();
        if (item != null && mounted) {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => ItemDetailsScreen(item: Map<String, dynamic>.from(item)),
            ),
          );
          return;
        }
      } catch (_) {}
    }
    if (target == 'chat' && payload['reportId'] != null) {
      final userId = Supabase.instance.client.auth.currentUser?.id;
      if (userId != null && mounted) {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => ChatScreen(
              itemId: payload['reportId'].toString(),
              receiverId: (payload['peerId'] ?? userId).toString(),
              chatTitle: 'Messages',
            ),
          ),
        );
        return;
      }
    }
    if (mounted) {
      setState(() => _currentIndex = 3);
    }
  }

  void _onNotificationsChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _tapSub?.cancel();
    NotificationService().removeListener(_onNotificationsChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.sizeOf(context).width >= 900;
    if (isWide) {
      return Scaffold(
        body: Row(
          children: [
            NavigationRail(
              backgroundColor: Theme.of(context).colorScheme.surface,
              selectedIndex: _currentIndex,
              onDestinationSelected: (index) =>
                  setState(() => _currentIndex = index),
              labelType: NavigationRailLabelType.all,
              destinations: const [
                NavigationRailDestination(
                  icon: Icon(Icons.home_outlined),
                  selectedIcon: Icon(Icons.home),
                  label: Text('Home'),
                ),
                NavigationRailDestination(
                  icon: Icon(Icons.search_outlined),
                  selectedIcon: Icon(Icons.search),
                  label: Text('Browse'),
                ),
                NavigationRailDestination(
                  icon: Icon(Icons.add_circle_outline),
                  selectedIcon: Icon(Icons.add_circle),
                  label: Text('Report'),
                ),
                NavigationRailDestination(
                  icon: Icon(Icons.notifications_outlined),
                  selectedIcon: Icon(Icons.notifications),
                  label: Text('Alerts'),
                ),
                NavigationRailDestination(
                  icon: Icon(Icons.person_outline),
                  selectedIcon: Icon(Icons.person),
                  label: Text('Profile'),
                ),
              ],
            ),
            const VerticalDivider(
              width: 1,
              thickness: 1,
              color: Color(0x1AFFFFFF),
            ),
            Expanded(child: _buildBody()),
          ],
        ),
      );
    }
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
                Icons.home_outlined,
                Icons.home,
                'Home',
                0,
              ),
              _buildNavItem(
                context,
                Icons.search_outlined,
                Icons.search,
                'Browse',
                1,
              ),
              const SizedBox(width: 48), // Space for FAB
              _buildNavItem(
                context,
                Icons.notifications_outlined,
                Icons.notifications,
                'Alerts',
                3,
              ),
              _buildNavItem(
                context,
                Icons.person_outline,
                Icons.person,
                'Profile',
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
          backgroundColor: const Color(0xFF7C6AFF),
          onPressed: () => setState(() => _currentIndex = 2),
          elevation: 0,
          child: const Icon(Icons.add, color: Colors.white, size: 28),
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
    final unreadCount = NotificationService().unreadCount;

    return InkWell(
      onTap: () => setState(() => _currentIndex = index),
      customBorder: const CircleBorder(),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4.0, vertical: 2.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Icon(
                  isSelected ? iconFilled : iconOutlined,
                  color: isSelected
                      ? const Color(0xFF7C6AFF)
                      : Theme.of(context).colorScheme.onSurfaceVariant,
                  size: 24,
                ),
                if (index == 3 && unreadCount > 0)
                  Positioned(
                    right: -6,
                    top: -6,
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: const BoxDecoration(
                        color: Colors.redAccent,
                        shape: BoxShape.circle,
                      ),
                      constraints: const BoxConstraints(
                        minWidth: 16,
                        minHeight: 16,
                      ),
                      child: Center(
                        child: Text(
                          '$unreadCount',
                          style: TextStyle(
                            color:
                                (Theme.of(context).brightness == Brightness.dark
                                ? Colors.white
                                : Theme.of(context).colorScheme.onSurface),
                            fontSize: 9,
                            fontWeight: FontWeight.bold,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                fontSize: 10,
                color: isSelected
                    ? const Color(0xFF7C6AFF)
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
        return HomeScreen(
          onNavigate: (index) {
            setState(() {
              _currentIndex = index;
            });
          },
        );
      case 1:
        return const BrowseScreen();
      case 2:
        return ReportScreen(
          onNavigate: (index) {
            setState(() {
              _currentIndex = index;
            });
          },
        );
      case 3:
        return const AlertsScreen();
      case 4:
        return const ProfileScreen();
      default:
        return const SizedBox();
    }
  }
}
