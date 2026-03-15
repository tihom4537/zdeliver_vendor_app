// services/notification_service.dart

import 'dart:async';
import 'dart:convert';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import '../main.dart'; // For navigatorKey
// import 'package:mrs_gorilla_vendor/map_screen.dart';

import '../mapview.dart'; // <-- Make sure this import is correct

class NotificationService {
  // Singleton pattern
  static final NotificationService _instance = NotificationService._internal();
  factory NotificationService() => _instance;
  NotificationService._internal();

  final storage = FlutterSecureStorage();
  final _firebaseMessaging = FirebaseMessaging.instance;
  final _localNotifications = FlutterLocalNotificationsPlugin();

  // Define notification channel for Android
  final androidChannel = const AndroidNotificationChannel(
    'high_importance_channel',
    'High Importance Notifications',
    description: 'This channel is used for important notifications',
    importance: Importance.max,
    enableLights: true,
    enableVibration: true,
    playSound: true,
  );

  // Initialize the notification service
  Future<void> initialize() async {
    try {
      await _requestPermissions();
      await initLocalNotifications();
      await initPushNotifications();
      print('Notification service initialized successfully');
    } catch (e) {
      print('Error initializing notification service: $e');
      FirebaseCrashlytics.instance.recordError(
        e,
        StackTrace.current,
        reason: 'Error initializing notification service',
      );
    }
  }



  // Request notification permissions
  Future<void> _requestPermissions() async {
    try {
      final settings = await _firebaseMessaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
        provisional: false,
      );
      print('Notification permission status: ${settings.authorizationStatus}');
    } catch (e) {
      print('Error requesting notification permissions: $e');
      FirebaseCrashlytics.instance.recordError(
        e,
        StackTrace.current,
        reason: 'Error requesting notification permissions',
      );
    }
  }

  // Setup FCM token and store it
  Future<String?> setupToken() async {
    try {
      await FirebaseMessaging.instance.deleteToken();
      final fcmToken = await FirebaseMessaging.instance.getToken();
      print('New FCM token: $fcmToken');
      if (fcmToken != null) {
        await storage.write(key: 'fcmToken', value: fcmToken);
        return fcmToken;
      }
      return null;
    } catch (e) {
      print('Error getting FCM token: $e');
      FirebaseCrashlytics.instance.recordError(
        e,
        StackTrace.current,
        reason: 'Error getting FCM token',
      );
    }
  }

  // Initialize local notifications
  Future<void> initLocalNotifications() async {
    const darwinSettings = DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );
    const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
    const initSettings = InitializationSettings(
      android: androidSettings,
      iOS: darwinSettings,
    );
    await _localNotifications.initialize(
      initSettings,
      onDidReceiveNotificationResponse: (response) {
        if (response.payload != null) {
          try {
            final message = RemoteMessage.fromMap(jsonDecode(response.payload!));
            handleMessage(message);
          } catch (e) {
            print('Error processing notification payload: $e');
          }
        }
      },
    );
    final androidPlugin =
    _localNotifications.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    await androidPlugin?.createNotificationChannel(androidChannel);
  }

  // Initialize push notifications
  Future<void> initPushNotifications() async {
    await _firebaseMessaging.setForegroundNotificationPresentationOptions(
      alert: true,
      badge: true,
      sound: true,
    );

    // App opened from terminated state
    FirebaseMessaging.instance.getInitialMessage().then((message) {
      if (message != null) {
        print('App opened from terminated state with message: ${message.messageId}');
        handleMessage(message);
      }
    });

    // App opened from background
    FirebaseMessaging.onMessageOpenedApp.listen((message) {
      print('App opened from background state with message: ${message.messageId}');
      handleMessage(message);
    });

    // Foreground messages
    FirebaseMessaging.onMessage.listen((message) {
      print('FCM DEBUG: Message received in foreground');
      _showForegroundNotification(message);
      handleMessage(message); // Always update map immediately
    });
  }


  // Show foreground notification
  void _showForegroundNotification(RemoteMessage message) {
    final notification = message.notification;
    if (notification == null) return;

    _localNotifications.show(
      notification.hashCode,
      notification.title,
      notification.body,
      NotificationDetails(
        android: AndroidNotificationDetails(
          androidChannel.id,
          androidChannel.name,
          channelDescription: androidChannel.description,
          icon: '@mipmap/ic_launcher',
          importance: Importance.max,
          priority: Priority.high,
          playSound: true,
        ),
        iOS: const DarwinNotificationDetails(
          presentAlert: true,
          presentBadge: true,
          presentSound: true,
        ),
      ),
      payload: jsonEncode(message.toMap()),
    );
  }

  // Handle message and navigate to MapScreen
  void handleMessage(RemoteMessage? message) async {
    if (message == null) return;

    try {
      if (navigatorKey.currentState == null) {
        print('Navigator key is not available yet');
        return;
      }
      Map<String, dynamic> data = message.data;

      // Extract order data from FCM
      final bookingId = data['booking_id']?.toString() ?? '';

      await storage.write(key: 'booking_id', value: bookingId);
      final customerLat = double.tryParse(data['userLatitude']?.toString() ?? '');
      final customerLng = double.tryParse(data['userLongitude']?.toString() ?? '');
      final vendorId = data['vendorId']?.toString() ?? '';

      if (customerLat == null || customerLng == null) {
        print('Invalid customer location data');
        return;
      }

      final context = navigatorKey.currentContext;
      if (context != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => MapScreen(
                bookingId: bookingId,
                customerLatitude: customerLat,
                customerLongitude: customerLng,
                vendorId: vendorId,
              ),
            ),
          );
        });
      }
    } catch (e) {
      print('Error handling message: $e');
      FirebaseCrashlytics.instance.recordError(
        e,
        StackTrace.current,
        reason: 'Error handling push notification message',
      );
    }
  }

  // Send FCM token to server (optional, unchanged)
  Future<void> sendTokenToServer(String token) async {
    try {
      const String url = 'https://your-api-endpoint.com/fcm-token';
      final response = await http.post(
        Uri.parse(url),
        headers: {
          'Content-Type': 'application/json',
        },
        body: jsonEncode({'token': token}),
      );
      if (response.statusCode == 200) {
        print('Token successfully sent to server');
      } else {
        print('Failed to send token to server: ${response.statusCode}');
      }
    } catch (e) {
      print('Error sending token to server: $e');
      FirebaseCrashlytics.instance.recordError(e, StackTrace.current);
    }
  }
}