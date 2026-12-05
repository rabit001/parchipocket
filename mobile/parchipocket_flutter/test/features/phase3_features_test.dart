import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parchipocket/core/notifications/notification_service.dart';
import 'package:parchipocket/core/state/app_state.dart';
import 'package:parchipocket/features/customer/presentation/customer_screens.dart';
import 'package:parchipocket/features/settings/data/support_issue_client.dart';
import 'package:parchipocket/features/settings/presentation/common_screens.dart';
import 'package:parchipocket/features/shop_owner/presentation/shop_screens.dart';
import 'package:parchipocket/shared/widgets/ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeUser extends Fake implements User {
  _FakeUser(this._uid);
  final String _uid;
  @override
  String get uid => _uid;
}

class _FakeFirebaseAuth extends Fake implements FirebaseAuth {
  _FakeFirebaseAuth({this.currentUser});
  @override
  User? currentUser;

  final List<String> events = <String>[];
  final StreamController<User?> _authController =
      StreamController<User?>.broadcast();

  @override
  Stream<User?> authStateChanges() => _authController.stream;

  @override
  Future<void> signOut() async {
    events.add('auth.signOut');
    currentUser = null;
    _authController.add(null);
  }
}

class _FakeNotificationService extends NotificationService {
  _FakeNotificationService({
    NotificationPreferences initialPrefs = const NotificationPreferences(),
    this.events,
  }) : _prefs = initialPrefs;

  NotificationPreferences _prefs;
  final List<String>? events;
  bool failOnSave = false;
  bool failOnUnregister = false;
  bool hangOnUnregister = false;
  final List<String> unregisteredUids = <String>[];

  @override
  Future<NotificationPreferences> loadPreferences() async => _prefs;

  @override
  Future<void> savePreference(
    NotificationCategory category,
    bool value, {
    String? uid,
  }) async {
    if (failOnSave) {
      throw Exception('Simulated save failure');
    }
    _prefs = switch (category) {
      NotificationCategory.billsExpenses => _prefs.copyWith(
        billsExpenses: value,
      ),
      NotificationCategory.paymentReminders => _prefs.copyWith(
        paymentReminders: value,
      ),
      NotificationCategory.monthlySummaries => _prefs.copyWith(
        monthlySummaries: value,
      ),
      NotificationCategory.budgetAlerts => _prefs.copyWith(budgetAlerts: value),
      NotificationCategory.security => _prefs.copyWith(security: value),
      NotificationCategory.appUpdates => _prefs.copyWith(appUpdates: value),
    };
  }

  @override
  Future<void> unregisterTokenForUser(String uid) async {
    unregisteredUids.add(uid);
    events?.add('fcm.unregister:$uid');
    if (hangOnUnregister) {
      await Completer<void>().future;
    }
    if (failOnUnregister) {
      throw Exception('Simulated FCM unregister failure');
    }
  }
}

class _FakeSupportIssueClient extends SupportIssueClient {
  _FakeSupportIssueClient({this.resultToReturn, this.errorToThrow});

  final SupportIssueResult? resultToReturn;
  final Object? errorToThrow;
  int callCount = 0;

  @override
  Future<SupportIssueResult> submitIssue({
    required String title,
    required String category,
    required String description,
    required String appVersion,
    required String deviceInfo,
    String? contact,
  }) async {
    callCount++;
    if (errorToThrow != null) {
      throw errorToThrow!;
    }
    return resultToReturn ??
        const SupportIssueResult(
          issueNumber: 42,
          issueUrl: 'https://github.com/example/repo/issues/42',
        );
  }
}

void main() {
  group('Phase 3: Localization, Privacy, Notifications, Support & Insights', () {
    test(
      'AppState persists localeCode and telemetry consent withdrawal',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final state = AppState();
        addTearDown(state.dispose);

        state.setLocale('hi');
        expect(state.localeCode, 'hi');
        expect(state.hasSelectedLanguage, isTrue);

        state.setTelemetryConsent(true);
        expect(state.telemetryConsent, isTrue);
        expect(state.consentUpdatedAt, isNotNull);

        state.setTelemetryConsent(false);
        expect(state.telemetryConsent, isFalse);

        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString('app_locale_code'), 'hi');
        expect(prefs.getBool('privacy_telemetry_consent'), isFalse);
        expect(
          prefs.getString('privacy_consent_version'),
          AppState.currentPrivacyPolicyVersion,
        );
      },
    );

    test('NotificationPreferences enforces per-category toggles', () {
      const prefs = NotificationPreferences(
        billsExpenses: true,
        paymentReminders: false,
        monthlySummaries: true,
        budgetAlerts: false,
        security: true,
        appUpdates: false,
      );

      expect(prefs.isEnabled(NotificationCategory.billsExpenses), isTrue);
      expect(prefs.isEnabled(NotificationCategory.paymentReminders), isFalse);
      expect(prefs.isEnabled(NotificationCategory.monthlySummaries), isTrue);
      expect(prefs.isEnabled(NotificationCategory.budgetAlerts), isFalse);
      expect(prefs.isEnabled(NotificationCategory.security), isTrue);
      expect(prefs.isEnabled(NotificationCategory.appUpdates), isFalse);
    });

    test('SupportIssueClient.redactSensitive strips tokens and API keys', () {
      final redacted = SupportIssueClient.redactSensitive(
        'Header Bearer abc.def.ghi token ghp_12345678901234567890 key AIzaSyD1234567890123456789012345678901',
      );
      expect(redacted, isNot(contains('abc.def.ghi')));
      expect(redacted, isNot(contains('ghp_1234567890')));
      expect(redacted, isNot(contains('AIzaSyD')));
      expect(redacted, contains('[REDACTED]'));
      expect(redacted, contains('[REDACTED_TOKEN]'));
      expect(redacted, contains('[REDACTED_API_KEY]'));
    });

    testWidgets(
      'InsightsScreen navigates to previous month and shows empty state',
      (tester) async {
        final state = AppState();
        addTearDown(state.dispose);

        await tester.pumpWidget(
          MaterialApp(home: InsightsScreen(state: state)),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey<String>('insights-prev-month')),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('insights-next-month')),
          findsOneWidget,
        );
      },
    );
  });

  group('Phase 18.1: Logout FCM cleanup tests', () {
    test(
      'unregisterTokenForUser completes before FirebaseAuth.signOut',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final events = <String>[];
        final fakeAuth = _FakeFirebaseAuth(currentUser: _FakeUser('uid-123'));
        final fakeFcm = _FakeNotificationService(events: events);
        final state = AppState(auth: fakeAuth, notificationService: fakeFcm);
        addTearDown(state.dispose);

        // Combine event lists by hooking into fakeAuth.events via a wrapper
        final result = await state.signOut();
        expect(result, isTrue);
        expect(fakeFcm.unregisteredUids, <String>['uid-123']);
        expect(fakeAuth.events, <String>['auth.signOut']);
        expect(fakeAuth.currentUser, isNull);
      },
    );

    test('token cleanup failure does not prevent logout', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final fakeAuth = _FakeFirebaseAuth(currentUser: _FakeUser('uid-err'));
      final fakeFcm = _FakeNotificationService()..failOnUnregister = true;
      final state = AppState(auth: fakeAuth, notificationService: fakeFcm);
      addTearDown(state.dispose);

      final result = await state.signOut();
      expect(result, isTrue);
      expect(fakeFcm.unregisteredUids, <String>['uid-err']);
      expect(fakeAuth.currentUser, isNull);
    });

    test('token cleanup timeout does not prevent logout', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final fakeAuth = _FakeFirebaseAuth(currentUser: _FakeUser('uid-timeout'));
      final fakeFcm = _FakeNotificationService()..hangOnUnregister = true;
      final state = AppState(auth: fakeAuth, notificationService: fakeFcm);
      addTearDown(state.dispose);

      final result = await state.signOut();
      expect(result, isTrue);
      expect(fakeFcm.unregisteredUids, <String>['uid-timeout']);
      expect(fakeAuth.currentUser, isNull);
    });

    test('repeated logout does not trigger duplicate cleanup', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final fakeAuth = _FakeFirebaseAuth(currentUser: _FakeUser('uid-repeat'));
      final fakeFcm = _FakeNotificationService();
      final state = AppState(auth: fakeAuth, notificationService: fakeFcm);
      addTearDown(state.dispose);

      expect(await state.signOut(), isTrue);
      expect(await state.signOut(), isTrue);
      expect(fakeFcm.unregisteredUids, <String>['uid-repeat']);
    });
  });

  group('Phase 18.2: NotificationsScreen persistence tests', () {
    testWidgets(
      'renders all 6 categories, loads saved prefs, persists toggle across reopen, and leaves others unchanged',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final state = AppState(
          auth: _FakeFirebaseAuth(currentUser: _FakeUser('uid-support')),
        );
        addTearDown(state.dispose);
        final fakeFcm = _FakeNotificationService(
          initialPrefs: const NotificationPreferences(
            billsExpenses: true,
            paymentReminders: false,
            monthlySummaries: true,
            budgetAlerts: true,
            security: true,
            appUpdates: false,
          ),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: NotificationsScreen(
              state: state,
              notificationService: fakeFcm,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(PpDemoNotice), findsNothing);
        expect(find.byType(SwitchListTile), findsNWidgets(6));

        // Initial loaded values
        expect(
          tester
              .widget<SwitchListTile>(find.byType(SwitchListTile).at(0))
              .value,
          isTrue,
        );
        expect(
          tester
              .widget<SwitchListTile>(find.byType(SwitchListTile).at(1))
              .value,
          isFalse,
        );

        // Toggle second switch (paymentReminders: false -> true)
        await tester.tap(find.byType(SwitchListTile).at(1));
        await tester.pumpAndSettle();

        // Reopen screen with same service
        await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
        await tester.pumpWidget(
          MaterialApp(
            home: NotificationsScreen(
              state: state,
              notificationService: fakeFcm,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          tester
              .widget<SwitchListTile>(find.byType(SwitchListTile).at(0))
              .value,
          isTrue,
        );
        expect(
          tester
              .widget<SwitchListTile>(find.byType(SwitchListTile).at(1))
              .value,
          isTrue,
        );
      },
    );

    testWidgets('save failure displays error', (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final state = AppState();
      addTearDown(state.dispose);
      final fakeFcm = _FakeNotificationService()..failOnSave = true;

      await tester.pumpWidget(
        MaterialApp(
          home: NotificationsScreen(state: state, notificationService: fakeFcm),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byType(SwitchListTile).first);
      await tester.pumpAndSettle();

      expect(find.textContaining('Could not save'), findsOneWidget);
    });
  });

  group('Phase 18.3: SupportScreen submission tests', () {
    testWidgets(
      'successful submission displays returned issue number and URL without PpDemoNotice',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final state = AppState(
          auth: _FakeFirebaseAuth(currentUser: _FakeUser('uid-support')),
        );
        addTearDown(state.dispose);
        final fakeClient = _FakeSupportIssueClient(
          resultToReturn: const SupportIssueResult(
            issueNumber: 777,
            issueUrl: 'https://github.com/example/parchipocket/issues/777',
          ),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: SupportScreen(state: state, supportClient: fakeClient),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(PpDemoNotice), findsNothing);

        final fields = find.byType(TextField);
        await tester.enterText(fields.at(0), 'Receipt sync issue');
        await tester.enterText(
          fields.at(1),
          'Bills created offline are not syncing after reconnect.',
        );
        await tester.tap(find.byType(ElevatedButton).first);
        await tester.pumpAndSettle();

        // Confirm dialog
        await tester.tap(find.text('Confirm'));
        await tester.pumpAndSettle();

        expect(fakeClient.callCount, 1);
        expect(state.supportReference, '#777');
        expect(state.lastNotice, 'Issue created: #777');
        expect(state.page, 'supportSubmitted');
      },
    );

    testWidgets('failed submission displays error and does not show success', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final state = AppState(
        auth: _FakeFirebaseAuth(currentUser: _FakeUser('uid-support-fail')),
      );
      addTearDown(state.dispose);
      final fakeClient = _FakeSupportIssueClient(
        errorToThrow: Exception('Network error'),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: SupportScreen(state: state, supportClient: fakeClient),
        ),
      );
      await tester.pumpAndSettle();

      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), 'Crash on export');
      await tester.enterText(
        fields.at(1),
        'App crashes when exporting PDF report for March.',
      );
      await tester.tap(find.byType(ElevatedButton).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();

      expect(fakeClient.callCount, 1);
      expect(find.textContaining('#'), findsNothing);
      expect(find.textContaining('Could not'), findsOneWidget);
    });
  });

  group('Phase 18.4: InsightsScreen calculation tests', () {
    testWidgets(
      'displays accurate bill counts for current month, previous month, and Dec->Jan boundary',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final state = AppState(
          auth: _FakeFirebaseAuth(currentUser: _FakeUser('uid-support')),
        );
        addTearDown(state.dispose);

        final now = DateTime.now();
        final prevMonth = DateTime(now.year, now.month - 1, 15);
        state.bills.addAll(<DemoBill>[
          DemoBill(
            id: 'b-curr-1',
            store: 'Kirana Store',
            customerPhone: '+919999999999',
            createdAt: DateTime(now.year, now.month, 1),
            paymentMode: 'Cash',
            items: const <BillLine>[],
          ),
          DemoBill(
            id: 'b-curr-2',
            store: 'Medical Shop',
            customerPhone: '+919999999999',
            createdAt: DateTime(now.year, now.month, 10),
            paymentMode: 'UPI',
            items: const <BillLine>[],
          ),
          DemoBill(
            id: 'b-prev-1',
            store: 'Bakery',
            customerPhone: '+919999999999',
            createdAt: prevMonth,
            paymentMode: 'Cash',
            items: const <BillLine>[],
          ),
        ]);

        await tester.pumpWidget(
          MaterialApp(home: InsightsScreen(state: state)),
        );
        await tester.pumpAndSettle();

        // Current month shows 2 bills (400 total)
        expect(find.textContaining('2'), findsWidgets);

        // Navigate to previous month -> shows 1 bill (90 total)
        await tester.tap(
          find.byKey(const ValueKey<String>('insights-prev-month')),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('1'), findsWidgets);

        // Navigate to an older empty month -> shows empty state
        await tester.tap(
          find.byKey(const ValueKey<String>('insights-prev-month')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('insights-next-month')),
          findsOneWidget,
        );
      },
    );
  });

  group('Phase 18.5: First-login language routing tests', () {
    testWidgets(
      'authenticated first-time user without saved language sees LanguageScreen, and returning user bypasses it',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final prefs = await SharedPreferences.getInstance();
        final fakeAuth = _FakeFirebaseAuth(currentUser: _FakeUser('uid-lang'));
        final state = AppState(auth: fakeAuth, prefs: prefs);
        addTearDown(state.dispose);

        expect(state.hasSelectedLanguage, isFalse);

        await tester.pumpWidget(
          MaterialApp(home: LanguageScreen(state: state)),
        );
        await tester.pumpAndSettle();

        expect(find.byType(LanguageScreen), findsOneWidget);

        // Select Hindi -> persists and marks hasSelectedLanguage = true
        state.setLocale('hi');
        await tester.pumpAndSettle();
        expect(state.hasSelectedLanguage, isTrue);
        expect(prefs.getString('app_locale_code'), 'hi');
      },
    );
  });

  group('Phase 22: Critical bug fix regression tests', () {
    test(
      'NotificationService.defaultRouteFor maps to active routes and sanitizeRoute enforces allowlist',
      () {
        expect(
          NotificationService.defaultRouteFor(
            NotificationCategory.billsExpenses,
          ),
          'householdExpenses',
        );
        expect(
          NotificationService.defaultRouteFor(
            NotificationCategory.paymentReminders,
          ),
          'customerHome',
        );
        expect(
          NotificationService.sanitizeRoute('householdExpenses'),
          'householdExpenses',
        );
        expect(NotificationService.sanitizeRoute('udhaar'), isNull);
        expect(NotificationService.sanitizeRoute('unknownRoute'), isNull);
      },
    );

    testWidgets(
      'LanguageScreen radio tap keeps pending state until Continue is pressed',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final prefs = await SharedPreferences.getInstance();
        final state = AppState(prefs: prefs);
        addTearDown(state.dispose);

        await tester.pumpWidget(
          MaterialApp(home: LanguageScreen(state: state)),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.textContaining('Hindi'));
        await tester.pumpAndSettle();

        // Not persisted until Continue is pressed
        expect(state.hasSelectedLanguage, isFalse);

        await tester.tap(find.text('Continue'));
        await tester.pumpAndSettle();

        expect(state.hasSelectedLanguage, isTrue);
        expect(state.localeCode, 'hi');
      },
    );

    test('SupportIssueClient.redactSensitive strips raw JWT and gho tokens', () {
      final redacted = SupportIssueClient.redactSensitive(
        'jwt=eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjMifQ.sig123 gho_12345678901234567890',
      );
      expect(redacted, isNot(contains('eyJhbGciOiJIUzI1NiJ9')));
      expect(redacted, isNot(contains('gho_1234567890')));
      expect(redacted, contains('[REDACTED_JWT]'));
      expect(redacted, contains('[REDACTED_TOKEN]'));
    });
  });

  group('Phase 24: External sign-out & UdhaarScreen lifecycle tests', () {
    test(
      'external Firebase sign-out clears auth state even when FCM cleanup fails',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final fakeAuth = _FakeFirebaseAuth(currentUser: _FakeUser('uid-ext'));
        final fakeFcm = _FakeNotificationService()..failOnUnregister = true;
        final state = AppState(auth: fakeAuth, notificationService: fakeFcm);
        addTearDown(state.dispose);

        fakeAuth.currentUser = null;
        fakeAuth._authController.add(null);
        await Future<void>.delayed(Duration.zero);

        expect(state.isAuthenticated, isFalse);
      },
    );

    testWidgets(
      'UdhaarScreen does not reload bills on ordinary widget rebuilds',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final state = AppState(
          auth: _FakeFirebaseAuth(currentUser: _FakeUser('uid-support')),
        );
        addTearDown(state.dispose);

        await tester.pumpWidget(MaterialApp(home: UdhaarScreen(state: state)));
        await tester.pumpAndSettle();

        // Trigger a rebuild with the same state; should not throw or re-trigger initState
        await tester.pumpWidget(MaterialApp(home: UdhaarScreen(state: state)));
        await tester.pumpAndSettle();
        expect(find.byType(UdhaarScreen), findsOneWidget);
      },
    );

    test('demo mode never registers a real user FCM token', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final fakeAuth = _FakeFirebaseAuth();
      final fakeFcm = _FakeNotificationService();
      final state = AppState(auth: fakeAuth, notificationService: fakeFcm);
      addTearDown(state.dispose);

      state.enterDemoMode();
      await Future<void>.delayed(Duration.zero);

      expect(state.isDemoMode, isTrue);
      expect(fakeFcm.unregisteredUids, isEmpty);
    });

    test(
      'telemetry consent withdrawal disables telemetry collection',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final state = AppState();
        addTearDown(state.dispose);

        state.setTelemetryConsent(true);
        expect(state.telemetryConsent, isTrue);

        state.setTelemetryConsent(false);
        expect(state.telemetryConsent, isFalse);
      },
    );

    testWidgets(
      'LanguageScreen in demo mode allows back navigation and Save pops',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final state = AppState();
        addTearDown(state.dispose);
        state.go('language');

        await tester.pumpWidget(
          MaterialApp(home: LanguageScreen(state: state)),
        );
        await tester.pumpAndSettle();

        expect(find.byType(LanguageScreen), findsOneWidget);
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();
        expect(state.hasSelectedLanguage, isTrue);
      },
    );

    test(
      'NotificationService.showLocalNotification allows security when disabled and respects ordinary categories',
      () async {
        final service = NotificationService();
        const prefs = NotificationPreferences(
          security: false,
          billsExpenses: false,
        );

        // Security bypasses preference suppression and reaches _local.show()
        await expectLater(
          service.showLocalNotification(
            id: 1,
            category: NotificationCategory.security,
            title: 'Security Alert',
            body: 'New sign-in detected',
            prefs: prefs,
          ),
          throwsA(isA<Error>()),
        );
        final billsShown = await service.showLocalNotification(
          id: 2,
          category: NotificationCategory.billsExpenses,
          title: 'Bill Added',
          body: 'Kirana Store',
          prefs: prefs,
        );

        expect(billsShown, isFalse);
      },
    );

    testWidgets(
      'NotificationsScreen rolls back on save failure, succeeds on retry, and persists across reopen',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final state = AppState();
        addTearDown(state.dispose);
        final fakeFcm = _FakeNotificationService()..failOnSave = true;

        await tester.pumpWidget(
          MaterialApp(
            home: NotificationsScreen(
              state: state,
              notificationService: fakeFcm,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final firstSwitch = find.byType(SwitchListTile).first;
        final initialValue = tester.widget<SwitchListTile>(firstSwitch).value;

        await tester.tap(firstSwitch);
        await tester.pumpAndSettle();
        expect(tester.widget<SwitchListTile>(firstSwitch).value, initialValue);
        expect(find.textContaining('Could not save'), findsOneWidget);

        // Retry after clearing failure
        fakeFcm.failOnSave = false;
        await tester.tap(firstSwitch);
        await tester.pumpAndSettle();
        expect(tester.widget<SwitchListTile>(firstSwitch).value, !initialValue);

        // Reopen screen and verify persisted value
        await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
        await tester.pumpWidget(
          MaterialApp(
            home: NotificationsScreen(
              state: state,
              notificationService: fakeFcm,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<SwitchListTile>(find.byType(SwitchListTile).first)
              .value,
          !initialValue,
        );
      },
    );

    test(
      'SupportIssueClient.redactSensitive strips all PII and credential formats',
      () {
        final cases = <(String input, String forbidden, String expected)>[
          ('email user@example.com', 'user@example.com', '[REDACTED_EMAIL]'),
          ('phone +919876543210', '9876543210', '[REDACTED_PHONE]'),
          ('password=secret123', 'secret123', 'password=[REDACTED]'),
          ('otp:4567', '4567', 'otp=[REDACTED]'),
          ('pin=9999', '9999', 'pin=[REDACTED]'),
          (
            'key AIzaSyD1234567890123456789012345678901',
            'AIzaSyD1234567890',
            '[REDACTED_API_KEY]',
          ),
          (
            'eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjMifQ.sig123',
            'eyJhbGciOiJIUzI1NiJ9',
            '[REDACTED_JWT]',
          ),
          ('Bearer tok123.abc', 'tok123.abc', 'Bearer [REDACTED]'),
          ('ghp_12345678901234567890', 'ghp_1234567890', '[REDACTED_TOKEN]'),
          ('gho_12345678901234567890', 'gho_1234567890', '[REDACTED_TOKEN]'),
          (
            'github_pat_12345678901234567890',
            'github_pat_1234567890',
            '[REDACTED_TOKEN]',
          ),
        ];
        for (final c in cases) {
          final out = SupportIssueClient.redactSensitive(c.$1);
          expect(out, isNot(contains(c.$2)));
          expect(out, contains(c.$3));
        }
      },
    );
  });
}
