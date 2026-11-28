import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'api.dart';

/// Top-level background message handler required by Firebase Messaging.
@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  // If needed, initialize Firebase here:
  await Firebase.initializeApp();
  debugPrint('FCM background message received: ${message.messageId} - ${message.notification?.title}');
}

/// Manages Firebase Cloud Messaging push notifications for Android & iOS.
class PushNotifications {
  PushNotifications._();
  static final PushNotifications instance = PushNotifications._();

  final FlutterLocalNotificationsPlugin _localNotifications = FlutterLocalNotificationsPlugin();
  bool _initialized = false;
  String? _fcmToken;

  static const AndroidNotificationChannel _channel = AndroidNotificationChannel(
    'ljmr_push_notifications',
    'General Notifications',
    description: 'Instant mobile alerts and updates from LJMR Transport Services.',
    importance: Importance.max,
  );

  /// Initializes Firebase and FCM listeners. Safe to call on all platforms (no-op on Web).
  Future<void> init() async {
    if (kIsWeb) return;
    if (_initialized) return;

    try {
      await Firebase.initializeApp();
      FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);

      // Setup Android notification channel for heads-up notifications
      if (Platform.isAndroid) {
        final androidPlugin = _localNotifications.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
        await androidPlugin?.createNotificationChannel(_channel);
      }

      // Initialize local notifications for displaying foreground FCM messages
      const initSettings = InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(requestAlertPermission: false, requestBadgePermission: false, requestSoundPermission: false),
      );
      await _localNotifications.initialize(settings: initSettings);

      // Handle foreground notifications
      FirebaseMessaging.onMessage.listen((RemoteMessage message) {
        debugPrint('FCM foreground message received: ${message.notification?.title}');
        final notification = message.notification;
        if (notification != null) {
          _localNotifications.show(
            id: message.hashCode,
            title: notification.title,
            body: notification.body,
            notificationDetails: NotificationDetails(
              android: AndroidNotificationDetails(
                _channel.id,
                _channel.name,
                channelDescription: _channel.description,
                importance: Importance.max,
                priority: Priority.high,
                icon: '@mipmap/ic_launcher',
              ),
              iOS: const DarwinNotificationDetails(presentAlert: true, presentBadge: true, presentSound: true),
            ),
          );
        }
      });

      // Handle token refresh
      FirebaseMessaging.instance.onTokenRefresh.listen((newToken) {
        _fcmToken = newToken;
        registerTokenWithBackend();
      });

      _initialized = true;
    } catch (e) {
      debugPrint('Failed to initialize Firebase Messaging: $e');
    }
  }

  /// Requests permission from the user (required on iOS and Android 13+) and registers token.
  Future<void> requestPermissionAndRegister() async {
    if (kIsWeb) return;
    try {
      await init();
      final messaging = FirebaseMessaging.instance;
      final settings = await messaging.requestPermission(
        alert: true,
        announcement: false,
        badge: true,
        carPlay: false,
        criticalAlert: false,
        provisional: false,
        sound: true,
      );

      if (settings.authorizationStatus == AuthorizationStatus.authorized ||
          settings.authorizationStatus == AuthorizationStatus.provisional) {
        _fcmToken = await messaging.getToken();
        await registerTokenWithBackend();
      }
    } catch (e) {
      debugPrint('Error requesting FCM permissions: $e');
    }
  }

  /// Sends the current device token to the backend.
  Future<void> registerTokenWithBackend() async {
    if (kIsWeb || _fcmToken == null || _fcmToken!.isEmpty) return;
    try {
      final platform = Platform.isIOS ? 'ios' : 'android';
      await ApiClient.instance.post('/api/device-tokens', <String, dynamic>{
        'token': _fcmToken,
        'platform': platform,
      });
      debugPrint('Device push token successfully registered with backend.');
    } catch (e) {
      debugPrint('Could not register device push token: $e');
    }
  }

  /// Removes the device token on logout so the user stops receiving pushes on this device.
  Future<void> unregisterToken() async {
    if (kIsWeb || _fcmToken == null || _fcmToken!.isEmpty) return;
    try {
      await ApiClient.instance.delete('/api/device-tokens', <String, dynamic>{
        'token': _fcmToken,
      });
      _fcmToken = null;
    } catch (e) {
      debugPrint('Could not unregister device push token: $e');
    }
  }
}
