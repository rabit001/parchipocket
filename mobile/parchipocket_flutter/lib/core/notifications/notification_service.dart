import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:crypto/crypto.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum NotificationCategory {
  billsExpenses,
  paymentReminders,
  monthlySummaries,
  budgetAlerts,
  security,
  appUpdates,
}

class NotificationPreferences {
  const NotificationPreferences({
    this.billsExpenses = true,
    this.paymentReminders = true,
    this.monthlySummaries = true,
    this.budgetAlerts = true,
    this.security = true,
    this.appUpdates = true,
  });

  final bool billsExpenses;
  final bool paymentReminders;
  final bool monthlySummaries;
  final bool budgetAlerts;
  final bool security;
  final bool appUpdates;

  bool isEnabled(NotificationCategory category) => switch (category) {
    NotificationCategory.billsExpenses => billsExpenses,
    NotificationCategory.paymentReminders => paymentReminders,
    NotificationCategory.monthlySummaries => monthlySummaries,
    NotificationCategory.budgetAlerts => budgetAlerts,
    NotificationCategory.security => security,
    NotificationCategory.appUpdates => appUpdates,
  };

  NotificationPreferences copyWith({
    bool? billsExpenses,
    bool? paymentReminders,
    bool? monthlySummaries,
    bool? budgetAlerts,
    bool? security,
    bool? appUpdates,
  }) => NotificationPreferences(
    billsExpenses: billsExpenses ?? this.billsExpenses,
    paymentReminders: paymentReminders ?? this.paymentReminders,
    monthlySummaries: monthlySummaries ?? this.monthlySummaries,
    budgetAlerts: budgetAlerts ?? this.budgetAlerts,
    security: security ?? this.security,
    appUpdates: appUpdates ?? this.appUpdates,
  );
}

class NotificationService {
  NotificationService({
    FlutterLocalNotificationsPlugin? localNotifications,
    void Function(String route)? onNavigate,
  }) : _local = localNotifications ?? FlutterLocalNotificationsPlugin(),
       _onNavigate = onNavigate;

  final FlutterLocalNotificationsPlugin _local;
  void Function(String route)? _onNavigate;
  final Set<String> _seenMessageIds = <String>{};
  StreamSubscription<String>? _tokenRefreshSub;
  StreamSubscription<RemoteMessage>? _onMessageSub;
  StreamSubscription<RemoteMessage>? _onMessageOpenedSub;
  bool _initialized = false;

  static const String _prefPrefix = 'notif_cat_';
  static const String _promptedKey = 'notif_permission_prompted';

  void setNavigator(void Function(String route) onNavigate) {
    _onNavigate = onNavigate;
  }

  static String channelIdFor(NotificationCategory category) =>
      switch (category) {
        NotificationCategory.billsExpenses => 'parchipocket_bills',
        NotificationCategory.paymentReminders => 'parchipocket_reminders',
        NotificationCategory.monthlySummaries => 'parchipocket_summaries',
        NotificationCategory.budgetAlerts => 'parchipocket_budget',
        NotificationCategory.security => 'parchipocket_security',
        NotificationCategory.appUpdates => 'parchipocket_updates',
      };

  static String channelNameFor(NotificationCategory category) =>
      switch (category) {
        NotificationCategory.billsExpenses => 'Bill & Expense Updates',
        NotificationCategory.paymentReminders => 'Payment Reminders',
        NotificationCategory.monthlySummaries => 'Monthly Summaries',
        NotificationCategory.budgetAlerts => 'Budget Alerts',
        NotificationCategory.security => 'Account & Security',
        NotificationCategory.appUpdates => 'App Updates',
      };

  static const Set<String> allowedRoutes = <String>{
    'householdExpenses',
    'customerHome',
    'insights',
    'privacy',
    'appUpdates',
    'notifications',
    'customerProfile',
  };

  static String? sanitizeRoute(String? route) {
    if (route == null) return null;
    final trimmed = route.trim();
    return allowedRoutes.contains(trimmed) ? trimmed : null;
  }

  static String defaultRouteFor(NotificationCategory category) =>
      switch (category) {
        NotificationCategory.billsExpenses => 'householdExpenses',
        NotificationCategory.paymentReminders => 'customerHome',
        NotificationCategory.monthlySummaries => 'insights',
        NotificationCategory.budgetAlerts => 'insights',
        NotificationCategory.security => 'privacy',
        NotificationCategory.appUpdates => 'appUpdates',
      };

  Future<void> initialize() async {
    if (_initialized || kIsWeb) return;
    _initialized = true;
    try {
      const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
      const initSettings = InitializationSettings(android: androidInit);
      await _local.initialize(
        settings: initSettings,
        onDidReceiveNotificationResponse: (details) {
          final safeRoute = sanitizeRoute(details.payload);
          if (safeRoute != null) {
            _onNavigate?.call(safeRoute);
          }
        },
      );

      final androidPlugin =
          _local
              .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin
              >();
      if (androidPlugin != null) {
        for (final category in NotificationCategory.values) {
          await androidPlugin.createNotificationChannel(
            AndroidNotificationChannel(
              channelIdFor(category),
              channelNameFor(category),
              importance:
                  category == NotificationCategory.security
                      ? Importance.high
                      : Importance.defaultImportance,
            ),
          );
        }
      }
    } catch (_) {
      // Safe no-op in widget tests where platform plugins are uninitialized.
    }

    try {
      await _onMessageSub?.cancel();
      await _onMessageOpenedSub?.cancel();
      _onMessageSub = FirebaseMessaging.onMessage.listen((message) async {
        final prefs = await loadPreferences();
        await handleRemoteMessage(message, prefs);
      });
      _onMessageOpenedSub = FirebaseMessaging.onMessageOpenedApp.listen((
        message,
      ) {
        final route = message.data['route'] as String?;
        if (route != null && route.isNotEmpty) {
          _onNavigate?.call(route);
        }
      });
      final initial = await FirebaseMessaging.instance.getInitialMessage();
      final initialRoute = initial?.data['route'] as String?;
      if (initialRoute != null && initialRoute.isNotEmpty) {
        _onNavigate?.call(initialRoute);
      }
    } catch (_) {
      // Safe no-op in unit tests or when Firebase Messaging is unavailable.
    }
  }

  Future<AuthorizationStatus> requestPermissionOnce() async {
    final prefs = await SharedPreferences.getInstance();
    final alreadyPrompted = prefs.getBool(_promptedKey) ?? false;
    final settings = await FirebaseMessaging.instance.getNotificationSettings();
    if (alreadyPrompted &&
        settings.authorizationStatus != AuthorizationStatus.notDetermined) {
      return settings.authorizationStatus;
    }
    await prefs.setBool(_promptedKey, true);
    final updated = await FirebaseMessaging.instance.requestPermission();
    return updated.authorizationStatus;
  }

  Future<NotificationPreferences> loadPreferences() async {
    final prefs = await SharedPreferences.getInstance();
    return NotificationPreferences(
      billsExpenses:
          prefs.getBool(
            '$_prefPrefix${NotificationCategory.billsExpenses.name}',
          ) ??
          true,
      paymentReminders:
          prefs.getBool(
            '$_prefPrefix${NotificationCategory.paymentReminders.name}',
          ) ??
          true,
      monthlySummaries:
          prefs.getBool(
            '$_prefPrefix${NotificationCategory.monthlySummaries.name}',
          ) ??
          true,
      budgetAlerts:
          prefs.getBool(
            '$_prefPrefix${NotificationCategory.budgetAlerts.name}',
          ) ??
          true,
      security:
          prefs.getBool('$_prefPrefix${NotificationCategory.security.name}') ??
          true,
      appUpdates:
          prefs.getBool(
            '$_prefPrefix${NotificationCategory.appUpdates.name}',
          ) ??
          true,
    );
  }

  Future<void> savePreference(
    NotificationCategory category,
    bool enabled, {
    String? uid,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('$_prefPrefix${category.name}', enabled);
    if (uid != null && uid.isNotEmpty) {
      try {
        await FirebaseFirestore.instance
            .collection('users')
            .doc(uid)
            .collection('notificationPreferences')
            .doc('settings')
            .set(<String, Object?>{
              category.name: enabled,
              'updatedAt': FieldValue.serverTimestamp(),
            }, SetOptions(merge: true));
      } catch (_) {}
    }
  }

  static String tokenDocId(String token) =>
      sha256.convert(utf8.encode(token)).toString();

  Future<void> registerTokenForUser(String uid) async {
    if (kIsWeb || uid.isEmpty) return;
    try {
      await _tokenRefreshSub?.cancel();
      _tokenRefreshSub = null;
      final token = await FirebaseMessaging.instance.getToken();
      if (token != null && token.isNotEmpty) {
        await _writeToken(uid, token);
      }
      _tokenRefreshSub = FirebaseMessaging.instance.onTokenRefresh.listen((
        newToken,
      ) async {
        if (newToken.isNotEmpty) {
          await _writeToken(uid, newToken);
        }
      });
    } catch (_) {}
  }

  Future<void> _writeToken(String uid, String token) async {
    await FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('fcmTokens')
        .doc(tokenDocId(token))
        .set(<String, Object?>{
          'token': token,
          'platform': defaultTargetPlatform.name,
          'updatedAt': FieldValue.serverTimestamp(),
        });
  }

  Future<void> dispose() async {
    await _tokenRefreshSub?.cancel();
    _tokenRefreshSub = null;
    await _onMessageSub?.cancel();
    _onMessageSub = null;
    await _onMessageOpenedSub?.cancel();
    _onMessageOpenedSub = null;
    _initialized = false;
  }

  Future<void> unregisterTokenForUser(String uid) async {
    await _tokenRefreshSub?.cancel();
    _tokenRefreshSub = null;
    if (kIsWeb || uid.isEmpty) return;
    try {
      final token = await FirebaseMessaging.instance.getToken();
      if (token != null && token.isNotEmpty) {
        await FirebaseFirestore.instance
            .collection('users')
            .doc(uid)
            .collection('fcmTokens')
            .doc(tokenDocId(token))
            .delete();
      }
    } catch (_) {}
  }

  Future<bool> handleRemoteMessage(
    RemoteMessage message,
    NotificationPreferences prefs,
  ) async {
    final id = message.messageId;
    if (id != null && !_seenMessageIds.add(id)) {
      return false;
    }
    final categoryName = message.data['category'] as String?;
    final category = NotificationCategory.values.firstWhere(
      (c) => c.name == categoryName,
      orElse: () => NotificationCategory.billsExpenses,
    );
    if (category != NotificationCategory.security &&
        !prefs.isEnabled(category)) {
      return false;
    }
    final title =
        message.notification?.title ??
        (message.data['title'] as String?) ??
        'ParchiPocket';
    final body =
        message.notification?.body ?? (message.data['body'] as String?) ?? '';
    final route =
        (message.data['route'] as String?) ?? defaultRouteFor(category);
    await showLocalNotification(
      id: (id ?? '${title}_$body').hashCode,
      category: category,
      title: title,
      body: body,
      route: route,
      prefs: prefs,
    );
    return true;
  }

  Future<bool> showLocalNotification({
    required int id,
    required NotificationCategory category,
    required String title,
    required String body,
    required NotificationPreferences prefs,
    String? route,
  }) async {
    if (category != NotificationCategory.security &&
        !prefs.isEnabled(category)) {
      return false;
    }
    await _local.show(
      id: id,
      title: title,
      body: body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          channelIdFor(category),
          channelNameFor(category),
          importance:
              category == NotificationCategory.security
                  ? Importance.high
                  : Importance.defaultImportance,
        ),
      ),
      payload: route ?? defaultRouteFor(category),
    );
    return true;
  }
}
