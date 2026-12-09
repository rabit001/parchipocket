import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parchipocket/core/notifications/notification_service.dart';
import 'package:parchipocket/core/state/app_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeUser extends Fake implements User {
  _FakeUser(this.uid);
  @override
  final String uid;
  @override
  List<UserInfo> get providerData => const <UserInfo>[];
}

class _FakeAuth extends Fake implements FirebaseAuth {
  User? _user;
  _FakeAuth(this._user);
  @override
  User? get currentUser => _user;
  @override
  Stream<User?> authStateChanges() => Stream<User?>.value(_user);
  @override
  Future<void> signOut() async {
    _user = null;
  }
}

class _FakeNotificationService extends NotificationService {
  Object? unregisterError;
  Completer<void>? unregisterCompleter;
  final List<String> unregisteredUids = <String>[];

  @override
  Future<void> unregisterTokenForUser(String uid) async {
    if (unregisterCompleter != null) {
      await unregisterCompleter!.future;
    }
    if (unregisterError != null) throw unregisterError!;
    unregisteredUids.add(uid);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('RT-04: Offline sign-out FCM cleanup', () {
    test('online sign-out unregisters token and clears pending key', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'pending_fcm_unregister_uid': 'u1',
      });
      final prefs = await SharedPreferences.getInstance();
      final auth = _FakeAuth(_FakeUser('u1'));
      final notifications = _FakeNotificationService();
      final state = AppState(
        prefs: prefs,
        auth: auth,
        notificationService: notifications,
      );
      await Future<void>.delayed(Duration.zero);

      final ok = await state.signOut();
      expect(ok, isTrue);
      expect(notifications.unregisteredUids, <String>['u1']);
      expect(prefs.getString('pending_fcm_unregister_uid'), isNull);

      state.dispose();
    });

    test('offline sign-out completes locally and persists pending uid',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final auth = _FakeAuth(_FakeUser('u2'));
      final notifications = _FakeNotificationService()
        ..unregisterError = StateError('offline');
      final state = AppState(
        prefs: prefs,
        auth: auth,
        notificationService: notifications,
      );
      await Future<void>.delayed(Duration.zero);

      final ok = await state.signOut();
      expect(ok, isTrue);
      expect(prefs.getString('pending_fcm_unregister_uid'), 'u2');

      // Repeated sign-out remains safe.
      final second = await state.signOut();
      expect(second, isTrue);

      state.dispose();
    });

    test('reconcilePendingFcmUnregister does nothing when no pending uid',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final notifications = _FakeNotificationService();
      final state = AppState(
        prefs: prefs,
        auth: _FakeAuth(_FakeUser('u1')),
        notificationService: notifications,
      );
      await Future<void>.delayed(Duration.zero);

      await state.reconcilePendingFcmUnregister('u1');
      expect(notifications.unregisteredUids, isEmpty);
      state.dispose();
    });

    test('reconcilePendingFcmUnregister clears marker when pending == current',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'pending_fcm_unregister_uid': 'u1',
      });
      final prefs = await SharedPreferences.getInstance();
      final notifications = _FakeNotificationService();
      final state = AppState(
        prefs: prefs,
        auth: _FakeAuth(_FakeUser('u1')),
        notificationService: notifications,
      );
      await Future<void>.delayed(Duration.zero);

      await state.reconcilePendingFcmUnregister('u1');
      expect(notifications.unregisteredUids, isEmpty);
      expect(prefs.getString('pending_fcm_unregister_uid'), isNull);
      state.dispose();
    });

    test('reconcilePendingFcmUnregister unregisters stale uid and clears marker',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'pending_fcm_unregister_uid': 'old-u1',
      });
      final prefs = await SharedPreferences.getInstance();
      final notifications = _FakeNotificationService();
      final state = AppState(
        prefs: prefs,
        auth: _FakeAuth(_FakeUser('new-u2')),
        notificationService: notifications,
      );
      await Future<void>.delayed(Duration.zero);

      expect(notifications.unregisteredUids, <String>['old-u1']);
      expect(prefs.getString('pending_fcm_unregister_uid'), isNull);
      state.dispose();
    });

    test('reconcilePendingFcmUnregister retains marker on failure and guards concurrency',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'pending_fcm_unregister_uid': 'old-u1',
      });
      final prefs = await SharedPreferences.getInstance();
      final completer = Completer<void>();
      final notifications = _FakeNotificationService()
        ..unregisterCompleter = completer
        ..unregisterError = StateError('still offline');
      final state = AppState(
        prefs: prefs,
        auth: _FakeAuth(null),
        notificationService: notifications,
      );
      await Future<void>.delayed(Duration.zero);

      final first = state.reconcilePendingFcmUnregister('new-u2');
      final second = state.reconcilePendingFcmUnregister('new-u2');
      completer.complete();
      await Future.wait(<Future<void>>[first, second]);

      expect(notifications.unregisteredUids, isEmpty);
      expect(prefs.getString('pending_fcm_unregister_uid'), 'old-u1');
      state.dispose();
    });
  });
}
