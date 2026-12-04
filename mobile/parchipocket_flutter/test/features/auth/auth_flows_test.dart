import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:parchipocket/core/state/app_state.dart';
import 'package:parchipocket/features/settings/presentation/common_screens.dart';
import 'package:parchipocket/shared/theme/theme.dart';

class _FakePhoneUser extends Fake implements User {
  @override
  String get uid => 'phone-user-1';

  @override
  String? get phoneNumber => '+16505551234';

  @override
  List<UserInfo> get providerData => <UserInfo>[];
}

class _FakeAuth extends Fake implements FirebaseAuth {
  _FakeAuth({this.current});

  final StreamController<User?> _events = StreamController<User?>.broadcast(
    sync: true,
  );
  User? current;
  Object? signOutError;
  Completer<void>? signOutGate;
  int signOutCalls = 0;
  int verifyPhoneCalls = 0;
  bool failVerifyPhone = false;

  @override
  User? get currentUser => current;

  @override
  Stream<User?> authStateChanges() => _events.stream;

  void emitAuth(User? user) {
    current = user;
    _events.add(user);
  }

  @override
  Future<void> verifyPhoneNumber({
    String? phoneNumber,
    PhoneMultiFactorInfo? multiFactorInfo,
    required PhoneVerificationCompleted verificationCompleted,
    required PhoneVerificationFailed verificationFailed,
    required PhoneCodeSent codeSent,
    required PhoneCodeAutoRetrievalTimeout codeAutoRetrievalTimeout,
    String? autoRetrievedSmsCodeForTesting,
    Duration timeout = const Duration(seconds: 30),
    int? forceResendingToken,
    MultiFactorSession? multiFactorSession,
  }) async {
    verifyPhoneCalls++;
    if (failVerifyPhone) {
      verificationFailed(
        FirebaseAuthException(
          code: 'invalid-phone-number',
          message: 'Invalid synthetic phone number.',
        ),
      );
      return;
    }
    codeSent('verif-123', 1);
  }

  @override
  Future<void> signOut() async {
    signOutCalls++;
    if (signOutGate != null) {
      await signOutGate!.future;
    }
    if (signOutError != null) {
      throw signOutError!;
    }
    current = null;
    _events.add(null);
  }

  void close() {
    unawaited(_events.close());
  }
}

void main() {
  group('Pass 10H: Phone OTP, Logout & Session Persistence', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    test(
      'Phone OTP request success, cooldown, failure recovery, and invalid code',
      () async {
        final auth = _FakeAuth();
        addTearDown(auth.close);
        final state = AppState(auth: auth);
        addTearDown(state.dispose);

        var codeSent = false;
        String? otpError;
        await state.sendPhoneOtp(
          rawPhone: '+16505551234',
          onSuccessCodeSent: () => codeSent = true,
          onError: (msg) => otpError = msg,
        );
        expect(auth.verifyPhoneCalls, 1);
        expect(codeSent, isTrue);
        expect(otpError, isNull);
        expect(state.otpCooldownSecondsRemaining, greaterThan(0));

        // Cooldown blocks duplicate sendPhoneOtp
        String? cooldownError;
        await state.sendPhoneOtp(
          rawPhone: '+16505551234',
          onSuccessCodeSent: () {},
          onError: (msg) => cooldownError = msg,
        );
        expect(auth.verifyPhoneCalls, 1);
        expect(cooldownError, isNotNull);

        // Invalid OTP (< 6 digits) sets phoneAuthError without authenticating
        String? verifyError;
        await state.verifySmsCode(
          smsCode: '12',
          onError: (msg) => verifyError = msg,
        );
        expect(verifyError, isNotNull);
        expect(state.phoneAuthError, isNotNull);
        expect(state.isAuthenticated, isFalse);

        // Failure recovery
        final failAuth = _FakeAuth()..failVerifyPhone = true;
        addTearDown(failAuth.close);
        final failState = AppState(auth: failAuth);
        addTearDown(failState.dispose);
        String? failError;
        await failState.sendPhoneOtp(
          rawPhone: '+16505551234',
          onSuccessCodeSent: () {},
          onError: (msg) => failError = msg,
        );
        expect(failError, isNotNull);
        expect(failState.phoneAuthError, isNotNull);
      },
    );

    testWidgets(
      'LogoutScreen handles success, failure, and duplicate tap guard',
      (tester) async {
        final gate = Completer<void>();
        final auth = _FakeAuth(current: _FakePhoneUser())..signOutGate = gate;
        addTearDown(auth.close);
        final state = AppState(auth: auth);
        addTearDown(state.dispose);

        // Duplicate signOut calls while in-flight are guarded
        final f1 = state.signOut();
        final f2 = state.signOut();
        gate.complete();
        await Future.wait(<Future<void>>[f1, f2]);
        expect(auth.signOutCalls, 1);
        expect(state.signOutError, isNull);
        expect(state.isDemoMode, isTrue);

        // Failure surfaces signOutError on LogoutScreen
        final errAuth = _FakeAuth(current: _FakePhoneUser())
          ..signOutError = Exception('network-error');
        addTearDown(errAuth.close);
        final errState = AppState(auth: errAuth);
        addTearDown(errState.dispose);
        await errState.signOut();
        expect(errState.signOutError, isNotNull);

        await tester.pumpWidget(
          MaterialApp(
            theme: buildPpDarkTheme(),
            home: LogoutScreen(state: errState),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text(errState.signOutError!), findsOneWidget);
      },
    );

    test('Session persistence reflects currentUser and authStateChanges', () {
      final unauth = _FakeAuth(current: null);
      addTearDown(unauth.close);
      final unauthState = AppState(auth: unauth);
      addTearDown(unauthState.dispose);
      expect(unauthState.isAuthenticated, isFalse);
      expect(unauthState.isDemoMode, isTrue);

      final user = _FakePhoneUser();
      final authed = _FakeAuth(current: user);
      addTearDown(authed.close);
      final authedState = AppState(auth: authed);
      addTearDown(authedState.dispose);
      expect(authedState.isAuthenticated, isTrue);

      authed.emitAuth(null);
      expect(authedState.isAuthenticated, isFalse);
      expect(authedState.isDemoMode, isTrue);
    });

    test('sendPhoneOtp enforces cooldown even when isResend is true', () async {
      final auth = _FakeAuth();
      addTearDown(auth.close);
      final state = AppState(auth: auth);
      addTearDown(state.dispose);

      final errors = <String>[];
      await state.sendPhoneOtp(
        rawPhone: '+16505551234',
        onSuccessCodeSent: () {},
        onError: errors.add,
      );
      expect(auth.verifyPhoneCalls, 1);

      await state.sendPhoneOtp(
        rawPhone: '+16505551234',
        isResend: true,
        onSuccessCodeSent: () {},
        onError: errors.add,
      );
      expect(auth.verifyPhoneCalls, 1);
      expect(errors.last, contains('Please wait'));
    });

    test('verifySmsCode rejects non-numeric 6-character codes', () async {
      final auth = _FakeAuth();
      addTearDown(auth.close);
      final state = AppState(auth: auth);
      addTearDown(state.dispose);

      final errors = <String>[];
      await state.verifySmsCode(smsCode: '12ab56', onError: errors.add);
      expect(errors, isNotEmpty);
      expect(errors.last, contains('6-digit'));
    });

    test('signOut failure does not expose raw exception details', () async {
      final auth = _FakeAuth(current: _FakePhoneUser())
        ..signOutError = StateError('internal-secret-token');
      addTearDown(auth.close);
      final state = AppState(auth: auth);
      addTearDown(state.dispose);

      final ok = await state.signOut();
      expect(ok, isFalse);
      expect(state.signOutError, isNotNull);
      expect(state.signOutError, isNot(contains('internal-secret-token')));
    });
  });
}
