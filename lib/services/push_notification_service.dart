import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show ValueNotifier, debugPrint, kIsWeb;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:workmanager/workmanager.dart';

const String supabaseProjectUrl = 'https://xsehqejkzjnlhoniozxb.supabase.co';
const String supabasePublishableKey =
    'sb_publishable_uqT0sdPo5cwm-grSyI6-Ig_xphbjwCC';

const String kNotificationsEnabledKey = 'push_notifications_enabled';
const String kPushedIdsKey = 'pushed_notification_ids';
const String kPushedSeededKey = 'pushed_ids_seeded';
const String kBgUserIdKey = 'bg_user_id';
const String kBgUserRoleKey = 'bg_user_role';

const String kBgSyncUniqueName = 'communeucate_bg_notification_sync';
const String kBgSyncTaskName = 'checkNotificationsTask';

const String _channelId = 'communeucate_alerts';
const String _channelName = 'CommNEUcate Alerts';
const String _channelDesc =
    'Notifications for item reports, claims, matches, and messages';

@pragma('vm:entry-point')
void notificationBackgroundDispatcher() {
  Workmanager().executeTask((taskName, inputData) async {
    try {
      await PushNotificationService().runBackgroundSync();
      return true;
    } catch (e) {
      debugPrint('Background notification sync failed: $e');
      return false;
    }
  });
}

class PushNotificationService {
  static final PushNotificationService _instance =
      PushNotificationService._internal();
  factory PushNotificationService() => _instance;
  PushNotificationService._internal();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  final ValueNotifier<bool> enabledNotifier = ValueNotifier<bool>(true);
  final StreamController<Map<String, dynamic>> _tapController =
      StreamController<Map<String, dynamic>>.broadcast();

  Stream<Map<String, dynamic>> get onNotificationTap => _tapController.stream;

  bool _initialized = false;
  Map<String, dynamic>? _pendingTapPayload;

  Map<String, dynamic>? consumePendingTap() {
    final payload = _pendingTapPayload;
    _pendingTapPayload = null;
    return payload;
  }

  Future<void> init({bool requestPermission = false}) async {
    final prefs = await SharedPreferences.getInstance();
    final enabled = prefs.getBool(kNotificationsEnabledKey) ?? true;
    enabledNotifier.value = enabled;

    if (!_initialized && !kIsWeb && Platform.isAndroid) {
      const androidSettings = AndroidInitializationSettings(
        '@mipmap/ic_launcher',
      );
      const initSettings = InitializationSettings(android: androidSettings);
      await _plugin.initialize(
        settings: initSettings,
        onDidReceiveNotificationResponse: _handleResponse,
      );

      final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      await androidPlugin?.createNotificationChannel(
        const AndroidNotificationChannel(
          _channelId,
          _channelName,
          description: _channelDesc,
          importance: Importance.max,
          playSound: true,
          enableVibration: true,
        ),
      );

      final launchDetails = await _plugin.getNotificationAppLaunchDetails();
      if (launchDetails?.didNotificationLaunchApp == true) {
        final rawPayload = launchDetails?.notificationResponse?.payload;
        final parsed = _parsePayload(rawPayload);
        if (parsed != null) {
          _pendingTapPayload = parsed;
        }
      }

      _initialized = true;
    }

    if (requestPermission && enabled) {
      await requestPermissions();
      await registerBackgroundSync();
    }
  }

  void _handleResponse(NotificationResponse response) {
    final parsed = _parsePayload(response.payload);
    if (parsed == null) return;
    _pendingTapPayload = parsed;
    _tapController.add(parsed);
  }

  Map<String, dynamic>? _parsePayload(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return Map<String, dynamic>.from(decoded);
      }
    } catch (_) {}
    return null;
  }

  Future<bool> requestPermissions() async {
    if (kIsWeb || !Platform.isAndroid) return true;
    final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    final granted = await androidPlugin?.requestNotificationsPermission();
    return granted ?? true;
  }

  Future<void> setEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(kNotificationsEnabledKey, enabled);
    enabledNotifier.value = enabled;

    if (kIsWeb || !Platform.isAndroid) return;

    if (enabled) {
      await init(requestPermission: true);
    } else {
      await _plugin.cancelAll();
      try {
        await Workmanager().cancelByUniqueName(kBgSyncUniqueName);
      } catch (_) {}
    }
  }

  Future<void> saveUserContext({
    required String userId,
    required String role,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(kBgUserIdKey, userId);
    await prefs.setString(kBgUserRoleKey, role);
  }

  Future<void> clearUserContext() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(kBgUserIdKey);
    await prefs.remove(kBgUserRoleKey);
    await prefs.remove(kPushedIdsKey);
    await prefs.setBool(kPushedSeededKey, false);
    if (!kIsWeb && Platform.isAndroid) {
      await _plugin.cancelAll();
      try {
        await Workmanager().cancelByUniqueName(kBgSyncUniqueName);
      } catch (_) {}
    }
  }

  Future<void> registerBackgroundSync() async {
    if (kIsWeb || !Platform.isAndroid) return;
    final prefs = await SharedPreferences.getInstance();
    final enabled = prefs.getBool(kNotificationsEnabledKey) ?? true;
    if (!enabled) return;

    try {
      await Workmanager().registerPeriodicTask(
        kBgSyncUniqueName,
        kBgSyncTaskName,
        frequency: const Duration(minutes: 15),
        existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
        constraints: Constraints(networkType: NetworkType.connected),
      );
    } catch (e) {
      debugPrint('Could not register background notification task: $e');
    }
  }

  Future<bool> isAlreadySeeded() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(kPushedSeededKey) ?? false;
  }

  Future<void> seedKeys(Iterable<String> keys) async {
    final prefs = await SharedPreferences.getInstance();
    final existing = (prefs.getStringList(kPushedIdsKey) ?? []).toList();
    final set = existing.toSet()..addAll(keys);
    final trimmed = set.length > 350 ? set.skip(set.length - 350).toList() : set.toList();
    await prefs.setStringList(kPushedIdsKey, trimmed);
    await prefs.setBool(kPushedSeededKey, true);
  }

  Future<void> showNotification({
    required String stableKey,
    required String title,
    required String body,
    Map<String, dynamic>? payload,
  }) async {
    if (kIsWeb || !Platform.isAndroid) return;
    final prefs = await SharedPreferences.getInstance();
    final enabled = prefs.getBool(kNotificationsEnabledKey) ?? true;
    if (!enabled) return;

    final existing = prefs.getStringList(kPushedIdsKey) ?? [];
    if (existing.contains(stableKey)) return;

    if (!_initialized) {
      await init();
    }

    final updated = [...existing, stableKey];
    final trimmed = updated.length > 350
        ? updated.sublist(updated.length - 350)
        : updated;
    await prefs.setStringList(kPushedIdsKey, trimmed);

    final notificationId = stableKey.hashCode & 0x7fffffff;
    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription: _channelDesc,
        importance: Importance.max,
        priority: Priority.high,
        icon: '@mipmap/ic_launcher',
        playSound: true,
        enableVibration: true,
        styleInformation: BigTextStyleInformation(body),
      ),
    );

    await _plugin.show(
      id: notificationId,
      title: title,
      body: body,
      notificationDetails: details,
      payload: payload != null ? jsonEncode(payload) : null,
    );
  }

  /// Executed by Android WorkManager even when the app is minimized or closed.
  Future<void> runBackgroundSync() async {
    final prefs = await SharedPreferences.getInstance();
    final enabled = prefs.getBool(kNotificationsEnabledKey) ?? true;
    if (!enabled) return;

    final userId = prefs.getString(kBgUserIdKey);
    if (userId == null || userId.isEmpty) return;
    final role = prefs.getString(kBgUserRoleKey) ?? 'user';

    await init();

    SupabaseClient client;
    try {
      client = Supabase.instance.client;
    } catch (_) {
      await Supabase.initialize(
        url: supabaseProjectUrl,
        publishableKey: supabasePublishableKey,
      );
      client = Supabase.instance.client;
    }

    if (client.auth.currentUser == null) return;

    final seeded = prefs.getBool(kPushedSeededKey) ?? false;
    final events = <_PushEvent>[];

    if (role == 'admin') {
      final pendingReports = await client
          .from('reports')
          .select('id,item_name,location_found,revalidation_count')
          .eq('status', 'pending_review')
          .isFilter('deleted_at', null)
          .order('created_at', ascending: false)
          .limit(25);
      for (final r in pendingReports) {
        final rev = (r['revalidation_count'] as int?) ?? 0;
        events.add(
          _PushEvent(
            key: 'admin_rpt_${r['id']}_v$rev',
            title: rev > 0 ? 'Report Revalidation Submitted' : 'New Found Item Report',
            body:
                '"${r['item_name'] ?? 'Item'}" at ${r['location_found'] ?? 'campus'} needs approval.',
            payload: {'target': 'admin_approvals', 'reportId': r['id']},
          ),
        );
      }

      final pendingClaims = await client
          .from('claims')
          .select('id,report_id,reports(item_name)')
          .eq('status', 'pending')
          .order('created_at', ascending: false)
          .limit(25);
      for (final c in pendingClaims) {
        final itemName = (c['reports'] as Map?)?['item_name'] ?? 'an item';
        events.add(
          _PushEvent(
            key: 'admin_claim_${c['id']}',
            title: 'New Ownership Claim Request',
            body: 'Someone submitted a claim for "$itemName". Tap to verify.',
            payload: {'target': 'admin_approvals', 'reportId': c['report_id']},
          ),
        );
      }
    } else {
      final myReports = await client
          .from('reports')
          .select('id,item_name,status')
          .eq('reporter_id', userId)
          .order('created_at', ascending: false)
          .limit(30);
      for (final r in myReports) {
        final status = r['status']?.toString() ?? '';
        if (status == 'unclaimed' || status == 'claimed') {
          events.add(
            _PushEvent(
              key: 'rpt_${r['id']}_approved',
              title: 'Report Approved',
              body: 'Your report for "${r['item_name']}" was approved and published.',
              payload: {'target': 'item_detail', 'reportId': r['id']},
            ),
          );
        } else if (status == 'rejected') {
          events.add(
            _PushEvent(
              key: 'rpt_${r['id']}_rejected',
              title: 'Report Returned for Review',
              body: 'Your report for "${r['item_name']}" needs changes. Tap to review.',
              payload: {'target': 'alerts', 'reportId': r['id']},
            ),
          );
        }
      }

      final claimsOnMyItems = await client
          .from('claims')
          .select('id,report_id,status,reports!inner(id,item_name,reporter_id)')
          .eq('reports.reporter_id', userId)
          .order('created_at', ascending: false)
          .limit(20);
      for (final c in claimsOnMyItems) {
        final itemName = (c['reports'] as Map?)?['item_name'] ?? 'your item';
        events.add(
          _PushEvent(
            key: 'claim_${c['id']}_received',
            title: 'Someone claimed your item!',
            body: '"$itemName" received a new claim request.',
            payload: {'target': 'item_detail', 'reportId': c['report_id']},
          ),
        );
      }

      final myClaims = await client
          .from('claims')
          .select('id,report_id,status,reports(id,item_name)')
          .eq('claimer_id', userId)
          .order('created_at', ascending: false)
          .limit(20);
      for (final c in myClaims) {
        final status = c['status']?.toString() ?? '';
        if (status != 'approved' && status != 'rejected') continue;
        final itemName = (c['reports'] as Map?)?['item_name'] ?? 'the item';
        events.add(
          _PushEvent(
            key: 'claim_${c['id']}_$status',
            title: status == 'approved' ? 'Claim Approved!' : 'Claim Not Approved',
            body: status == 'approved'
                ? 'Your claim for "$itemName" was approved. Visit OSAS to pick it up.'
                : 'Your claim for "$itemName" was not approved.',
            payload: {'target': 'item_detail', 'reportId': c['report_id']},
          ),
        );
      }
    }

    final recentMessages = await client
        .from('messages')
        .select('id,item_id,sender_id,content')
        .eq('receiver_id', userId)
        .order('created_at', ascending: false)
        .limit(20);
    for (final m in recentMessages) {
      final content = m['content']?.toString() ?? '';
      if (content.startsWith('[SYSTEM_ALERT_UNCLAIMED]')) {
        events.add(
          _PushEvent(
            key: 'msg_${m['id']}_unclaimed_broadcast',
            title: 'Active Unclaimed Items Alert',
            body: 'Admin sent an unclaimed items reminder. Tap to view.',
            payload: {'target': 'unclaimed_list'},
          ),
        );
      } else if (content.startsWith('[SYSTEM_ALERT]')) {
        events.add(
          _PushEvent(
            key: 'msg_${m['id']}_manual',
            title: 'Admin Alert',
            body: content.replaceAll('[SYSTEM_ALERT]', '').trim(),
            payload: {'target': 'alerts', 'reportId': m['item_id']},
          ),
        );
      } else {
        events.add(
          _PushEvent(
            key: 'chat_${m['id']}',
            title: 'New Message',
            body: content,
            payload: {
              'target': role == 'admin' ? 'admin_messages' : 'chat',
              'reportId': m['item_id'],
              'peerId': m['sender_id'],
            },
          ),
        );
      }
    }

    if (!seeded) {
      await seedKeys(events.map((e) => e.key));
      return;
    }

    for (final event in events) {
      await showNotification(
        stableKey: event.key,
        title: event.title,
        body: event.body,
        payload: event.payload,
      );
    }
  }
}

class _PushEvent {
  const _PushEvent({
    required this.key,
    required this.title,
    required this.body,
    required this.payload,
  });

  final String key;
  final String title;
  final String body;
  final Map<String, dynamic> payload;
}
