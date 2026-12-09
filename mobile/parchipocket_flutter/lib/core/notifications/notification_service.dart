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

  @visibleForTesting
  Stream<RemoteMessage>? onMessageStreamOverrideForTest;
  @visibleForTesting
  Stream<RemoteMessage>? onMessageOpenedAppStreamOverrideForTest;
  @visibleForTesting
  Future<RemoteMessage?> Function()? getInitialMessageOverrideForTest;
  @visibleForTesting
  Future<void> Function()? localInitOverrideForTest;

  Future<void> initialize() async {
    if (_initialized || _disposed || kIsWeb) return;
    _initialized = true;
    try {
      if (localInitOverrideForTest != null) {
        await localInitOverrideForTest!();
      } else {
        const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
        const initSettings = InitializationSettings(android: androidInit);
        await _local.initialize(
          settings: initSettings,
          onDidReceiveNotificationResponse: (details) {
            if (_disposed) return;
            final safeRoute = sanitizeRoute(details.payload);
            if (safeRoute != null) {
              _onNavigate?.call(safeRoute);
            }
          },
        );
      }
      if (_disposed) return;

      final androidPlugin =
          _local
              .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin
              >();
      if (androidPlugin != null) {
        for (final category in NotificationCategory.values) {
          if (_disposed) return;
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
    if (_disposed) return;

    try {
      final prevMsgSub = _onMessageSub;
      _onMessageSub = null;
      final prevOpenedSub = _onMessageOpenedSub;
      _onMessageOpenedSub = null;
      await prevMsgSub?.cancel();
      await prevOpenedSub?.cancel();
      if (_disposed) return;

      final msgStream =
          onMessageStreamOverrideForTest ?? FirebaseMessaging.onMessage;
      final openedStream =
          onMessageOpenedAppStreamOverrideForTest ??
          FirebaseMessaging.onMessageOpenedApp;

      _onMessageSub = msgStream.listen((message) async {
        if (_disposed) return;
        final prefs = await loadPreferences();
        if (_disposed) return;
        await handleRemoteMessage(message, prefs);
      });
      _onMessageOpenedSub = openedStream.listen((message) {
        if (_disposed) return;
        final route = message.data['route'] as String?;
        if (route != null && route.isNotEmpty) {
          _onNavigate?.call(route);
        }
      });
      final getInitialFn =
          getInitialMessageOverrideForTest ??
          () => FirebaseMessaging.instance.getInitialMessage();
      final initial = await getInitialFn();
      if (_disposed) return;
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

  @visibleForTesting
  Future<void> Function(
    String uid,
    NotificationCategory category,
    bool enabled,
  )?
  writePreferenceOverrideForTest;

  Future<void> savePreference(
    NotificationCategory category,
    bool enabled, {
    String? uid,
  }) async {
    if (uid != null && uid.isNotEmpty) {
      if (writePreferenceOverrideForTest != null) {
        await writePreferenceOverrideForTest!(uid, category, enabled);
      } else {
        await FirebaseFirestore.instance
            .collection('users')
            .doc(uid)
            .collection('notificationPreferences')
            .doc('settings')
            .set(<String, Object?>{
              category.name: enabled,
              'updatedAt': FieldValue.serverTimestamp(),
            }, SetOptions(merge: true));
      }
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('$_prefPrefix${category.name}', enabled);
  }

  int _tokenGeneration = 0;
  int _refreshSequence = 0;
  Future<void> _refreshWriteChain = Future<void>.value();
  bool _disposed = false;

  @visibleForTesting
  Future<String?> Function()? getTokenOverrideForTest;
  @visibleForTesting
  Stream<String>? onTokenRefreshOverrideForTest;
  @visibleForTesting
  Future<void> Function(String uid, String token)? writeTokenOverrideForTest;
  @visibleForTesting
  Future<void> Function(String uid, String token)? deleteTokenOverrideForTest;
  @visibleForTesting
  void Function(String operation, Object error)? onTokenErrorForTest;

  void _logTokenError(String operation, Object error) {
    onTokenErrorForTest?.call(operation, error);
    debugPrint('NotificationService.$operation failed: ${error.runtimeType}');
  }

  static String tokenDocId(String token) =>
      sha256.convert(utf8.encode(token)).toString();

  Future<void> registerTokenForUser(String uid) async {
    if (kIsWeb || uid.isEmpty || _disposed) return;
    final gen = ++_tokenGeneration;
    try {
      final previousSub = _tokenRefreshSub;
      _tokenRefreshSub = null;
      await previousSub?.cancel();
      if (_disposed || gen != _tokenGeneration) return;

      final getTokenFn =
          getTokenOverrideForTest ?? () => FirebaseMessaging.instance.getToken();
      final writeTokenFn = writeTokenOverrideForTest ?? _writeToken;
      final token = await getTokenFn();
      if (_disposed || gen != _tokenGeneration) return;

      if (token != null && token.isNotEmpty) {
        await (_refreshWriteChain = _refreshWriteChain.then((_) async {
          if (_disposed || gen != _tokenGeneration) return;
          try {
            await writeTokenFn(uid, token);
          } catch (e) {
            _logTokenError('registerToken', e);
          }
        }));
      }
      if (_disposed || gen != _tokenGeneration) return;

      final refreshStream =
          onTokenRefreshOverrideForTest ??
          FirebaseMessaging.instance.onTokenRefresh;
      _tokenRefreshSub = refreshStream.listen((newToken) {
        if (_disposed || gen != _tokenGeneration || newToken.isEmpty) return;
        final seq = ++_refreshSequence;
        _refreshWriteChain = _refreshWriteChain.then((_) async {
          if (_disposed ||
              gen != _tokenGeneration ||
              seq != _refreshSequence) {
            return;
          }
          try {
            await writeTokenFn(uid, newToken);
          } catch (e) {
            _logTokenError('onTokenRefresh', e);
          }
        });
      });
    } catch (e) {
      _logTokenError('registerTokenForUser', e);
    }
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
    _disposed = true;
    ++_tokenGeneration;
    _onNavigate = null;
    final prevTokenSub = _tokenRefreshSub;
    _tokenRefreshSub = null;
    final prevMsgSub = _onMessageSub;
    _onMessageSub = null;
    final prevOpenedSub = _onMessageOpenedSub;
    _onMessageOpenedSub = null;
    await prevTokenSub?.cancel();
    await prevMsgSub?.cancel();
    await prevOpenedSub?.cancel();
    _initialized = false;
  }

  Future<void> unregisterTokenForUser(String uid) async {
    final gen = ++_tokenGeneration;
    final previousSub = _tokenRefreshSub;
    _tokenRefreshSub = null;
    await previousSub?.cancel();
    if (gen != _tokenGeneration) return;
    if (kIsWeb || uid.isEmpty) return;
    try {
      final getTokenFn =
          getTokenOverrideForTest ?? () => FirebaseMessaging.instance.getToken();
      final token = await getTokenFn();
      if (gen != _tokenGeneration) return;
      if (token != null && token.isNotEmpty) {
        await (_refreshWriteChain = _refreshWriteChain.then((_) async {
          if (gen != _tokenGeneration) return;
          try {
            if (deleteTokenOverrideForTest != null) {
              await deleteTokenOverrideForTest!(uid, token);
            } else {
              await FirebaseFirestore.instance
                  .collection('users')
                  .doc(uid)
                  .collection('fcmTokens')
                  .doc(tokenDocId(token))
                  .delete();
            }
          } catch (e) {
            _logTokenError('unregisterToken', e);
          }
        }));
      }
    } catch (e) {
      _logTokenError('unregisterTokenForUser', e);
    }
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
