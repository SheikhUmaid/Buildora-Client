import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:ui' show Color;

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show WidgetsBinding;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../firebase_options.dart';
import '../models/models.dart';
import '../providers/auth.dart';
import '../providers/data.dart';
import '../router.dart';

/// Push notifications through Firebase Cloud Messaging.
///
/// Shared by both apps. Stays off (and the app works normally) until Firebase is configured in
/// `lib/firebase_options.dart`. Managers (phone + PIN logins) don't receive pushes.

const _channel = AndroidNotificationChannel(
  'biltora_updates', // must match ANDROID_CHANNEL_ID in backend/src/services/push.js
  'Project updates',
  description: 'New site updates, client requests and replies',
  importance: Importance.high,
);
const _smallIcon = 'ic_stat_biltora'; // android/app/src/main/res/drawable/ic_stat_biltora.xml

@pragma('vm:entry-point')
Future<void> _onBackgroundMessage(RemoteMessage message) async {
  // Messages carry a `notification` block, so Android/iOS show them while the app is in the
  // background or closed. Nothing else to do here.
}

class Push {
  Push._();
  static bool enabled = false;

  /// Call once before runApp.
  static Future<void> init() async {
    try {
      final options = DefaultFirebaseOptions.currentPlatform;
      if (options != null) {
        await Firebase.initializeApp(options: options);
      } else {
        // Falls back to google-services.json / GoogleService-Info.plist if they were added natively.
        await Firebase.initializeApp();
      }
      FirebaseMessaging.onBackgroundMessage(_onBackgroundMessage);
      enabled = true;
    } catch (e) {
      debugPrint('Push notifications are off: Firebase is not configured ($e)');
    }
  }
}

/// Watch this once from the root widget. It keeps the device token registered with the backend
/// for the logged-in account and opens the right screen when a notification is tapped.
final pushControllerProvider = Provider<PushController>((ref) {
  final controller = PushController(ref);
  ref.onDispose(controller.dispose);
  controller.start();
  return controller;
});

class PushController {
  PushController(this._ref);
  final Ref _ref;
  final _subs = <StreamSubscription<dynamic>>[];
  final _local = FlutterLocalNotificationsPlugin();
  String? _token;
  String? _pendingRoute;
  bool _started = false;

  AppUser? get _user => _ref.read(authProvider).value;
  bool get _canReceive => _user != null && !_user!.isLaborer;

  Future<void> start() async {
    if (!Push.enabled || _started) return;
    _started = true;
    try {
      await _local.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings(_smallIcon),
          // Permission is asked through Firebase after login, not at launch.
          iOS: DarwinInitializationSettings(requestAlertPermission: false, requestBadgePermission: false, requestSoundPermission: false),
        ),
        onDidReceiveNotificationResponse: (r) => _openPayload(r.payload),
      );
      await _local.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.createNotificationChannel(_channel);

      final messaging = FirebaseMessaging.instance;
      // iOS: show banners while the app is open (Android uses a local notification instead).
      await messaging.setForegroundNotificationPresentationOptions(alert: true, badge: true, sound: true);

      _subs
        ..add(FirebaseMessaging.onMessage.listen(_onForeground))
        ..add(FirebaseMessaging.onMessageOpenedApp.listen((m) => _open(m.data)))
        // The Firebase Installation ID (FID) is this phone's push address; it fires after
        // register() and again whenever Firebase rotates it.
        ..add(messaging.onRegistered.listen((fid) {
          if (_canReceive) _register(fid);
        }));

      // Opened from a notification while the app was closed.
      final initial = await messaging.getInitialMessage();
      if (initial != null) _open(initial.data);
      final launch = await _local.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp ?? false) _openPayload(launch!.notificationResponse?.payload);

      _ref.listen<AsyncValue<AppUser?>>(authProvider, (_, next) => _onAuth(next.value), fireImmediately: true);
    } catch (e) {
      debugPrint('Push setup failed: $e');
    }
  }

  Future<void> _onAuth(AppUser? user) async {
    if (user == null || user.isLaborer) return;
    try {
      await FirebaseMessaging.instance.requestPermission(alert: true, badge: true, sound: true);
    } catch (e) {
      debugPrint('Could not ask for notification permission: $e');
    }
    unawaited(_registerWithRetry());
    final route = _pendingRoute;
    if (route != null) {
      _pendingRoute = null;
      _go(route);
    }
  }

  /// Firebase gives up after one failed registration (e.g. a brief network drop), so try a few
  /// more times while the user is still logged in. Success fires onRegistered, which saves the ID.
  Future<void> _registerWithRetry() async {
    const delays = [Duration.zero, Duration(seconds: 15), Duration(seconds: 60), Duration(minutes: 5)];
    for (final delay in delays) {
      if (delay > Duration.zero) await Future<void>.delayed(delay);
      if (!_canReceive || _token != null) return;
      try {
        await FirebaseMessaging.instance.register();
        return;
      } catch (e) {
        debugPrint('Could not register for push: $e');
      }
    }
  }

  Future<void> _register(String fid) async {
    final token = fid;
    try {
      await _ref.read(apiProvider).post('/notifications/devices', {
        'token': token,
        'platform': Platform.isIOS ? 'ios' : (Platform.isAndroid ? 'android' : 'other'),
      });
      _token = token;
    } catch (e) {
      debugPrint('Could not register push token: $e');
    }
  }

  /// Call before the session token is cleared, so this phone stops getting the account's pushes.
  Future<void> unregister() async {
    if (!Push.enabled) return;
    try {
      final token = _token;
      if (token != null) {
        await _ref.read(apiProvider).delete('/notifications/devices', {'token': token}).timeout(const Duration(seconds: 5));
      }
    } catch (_) {
      // Offline or already logged out: unregistering below makes the old ID stop working anyway.
    }
    try {
      await FirebaseMessaging.instance.unregister();
    } catch (_) {}
    _token = null;
  }

  void _onForeground(RemoteMessage message) {
    _ref.invalidate(notificationsProvider); // refresh the bell badge and list
    final n = message.notification;
    if (n == null || !Platform.isAndroid) return; // iOS shows it via presentation options
    _local.show(
      id: message.messageId.hashCode,
      title: n.title,
      body: n.body,
      payload: jsonEncode(message.data),
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          _channel.id,
          _channel.name,
          channelDescription: _channel.description,
          importance: Importance.high,
          priority: Priority.high,
          icon: _smallIcon,
          color: const Color(0xFFF26B1D),
        ),
      ),
    );
  }

  void _openPayload(String? payload) {
    if (payload == null || payload.isEmpty) return;
    try {
      _open(Map<String, dynamic>.from(jsonDecode(payload) as Map));
    } catch (_) {}
  }

  /// Same destinations as tapping an item in the notifications screen.
  void _open(Map<String, dynamic> data) {
    String? v(String k) {
      final s = data[k]?.toString() ?? '';
      return s.isEmpty ? null : s;
    }

    final id = v('notificationId');
    final requestId = v('requestId');
    final updateId = v('updateId');
    final projectId = v('projectId');
    final route = requestId != null
        ? '/requests/$requestId'
        : updateId != null
            ? '/updates/$updateId'
            : projectId != null
                ? '/projects/$projectId'
                : '/notifications';

    if (!_canReceive) {
      _pendingRoute = route; // opened before the session was restored: go there after login
      return;
    }
    if (id != null) {
      _ref.read(repoProvider).markRead(id).catchError((_) {});
    }
    _go(route);
  }

  void _go(String route) {
    WidgetsBinding.instance.addPostFrameCallback((_) => _ref.read(routerProvider).push(route));
  }

  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
  }
}
