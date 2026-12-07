import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parchipocket/core/state/app_state.dart';

class _FakePhoneAuthCredential extends Fake implements PhoneAuthCredential {}

class _FakeUserCredential extends Fake implements UserCredential {}

class _FakeUser extends Fake implements User {
  _FakeUser({required this.uid, this.phoneNumber});

  @override
  final String uid;

  @override
  final String? phoneNumber;

  Object? reauthError;

  @override
  Future<UserCredential> reauthenticateWithCredential(
    AuthCredential credential,
  ) async {
    if (reauthError != null) throw reauthError!;
    return _FakeUserCredential();
  }
}

class _FakeFirebaseAuth extends Fake implements FirebaseAuth {
  User? _currentUser;

  void setCurrentUser(User? user) {
    _currentUser = user;
  }

  @override
  User? get currentUser => _currentUser;

  @override
  Stream<User?> authStateChanges() => Stream<User?>.value(_currentUser);

  Future<void> Function({
    required String phoneNumber,
    required Duration timeout,
    int? forceResendingToken,
    required PhoneVerificationCompleted verificationCompleted,
    required PhoneVerificationFailed verificationFailed,
    required PhoneCodeSent codeSent,
    required PhoneCodeAutoRetrievalTimeout codeAutoRetrievalTimeout,
  })?
  onVerifyPhoneNumber;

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
    await onVerifyPhoneNumber!(
      phoneNumber: phoneNumber ?? '',
      timeout: timeout,
      forceResendingToken: forceResendingToken,
      verificationCompleted: verificationCompleted,
      verificationFailed: verificationFailed,
      codeSent: codeSent,
      codeAutoRetrievalTimeout: codeAutoRetrievalTimeout,
    );
  }
}

void main() {
  group('ARCH-05: Deletion OTP verification callback errors', () {
    late _FakeFirebaseAuth auth;
    late _FakeUser user;
    late AppState state;

    setUp(() async {
      auth = _FakeFirebaseAuth();
      user = _FakeUser(uid: 'uid-1', phoneNumber: '+923001234567');
      auth.setCurrentUser(user);
      state = AppState(auth: auth);
      await Future<void>.delayed(Duration.zero);
    });

    tearDown(() {
      state.dispose();
    });

    test('successful OTP codeSent sets verificationId and returns true', () async {
      auth.onVerifyPhoneNumber = ({
        required String phoneNumber,
        required Duration timeout,
        int? forceResendingToken,
        required PhoneVerificationCompleted verificationCompleted,
        required PhoneVerificationFailed verificationFailed,
        required PhoneCodeSent codeSent,
        required PhoneCodeAutoRetrievalTimeout codeAutoRetrievalTimeout,
      }) async {
        codeSent('vid-123', 42);
      };

      String? callbackVid;
      final ok = await state.sendDeletionReauthOtp(
        onCodeSent: (vId) => callbackVid = vId,
      );

      expect(ok, isTrue);
      expect(callbackVid, 'vid-123');
      expect(state.deletionVerificationId, 'vid-123');
      expect(state.deletionResendToken, 42);
      expect(state.deletionError, isNull);
    });

    test(
      'verificationCompleted failure sets deletionError and calls onError',
      () async {
        user.reauthError = FirebaseAuthException(
          code: 'invalid-credential',
          message: 'Bad cred',
        );
        auth.onVerifyPhoneNumber = ({
          required String phoneNumber,
          required Duration timeout,
          int? forceResendingToken,
          required PhoneVerificationCompleted verificationCompleted,
          required PhoneVerificationFailed verificationFailed,
          required PhoneCodeSent codeSent,
          required PhoneCodeAutoRetrievalTimeout codeAutoRetrievalTimeout,
        }) async {
          verificationCompleted(_FakePhoneAuthCredential());
        };

        String? callbackErr;
        final ok = await state.sendDeletionReauthOtp(
          onError: (err) => callbackErr = err,
        );

        expect(ok, isFalse);
        expect(state.deletionError, 'Bad cred');
        expect(callbackErr, 'Bad cred');
      },
    );

    test(
      'callback exception in onCodeSent propagates instead of hanging',
      () async {
        auth.onVerifyPhoneNumber = ({
          required String phoneNumber,
          required Duration timeout,
          int? forceResendingToken,
          required PhoneVerificationCompleted verificationCompleted,
          required PhoneVerificationFailed verificationFailed,
          required PhoneCodeSent codeSent,
          required PhoneCodeAutoRetrievalTimeout codeAutoRetrievalTimeout,
        }) async {
          await Future<void>.delayed(Duration.zero);
          codeSent('vid-err', 1);
        };

        await expectLater(
          state.sendDeletionReauthOtp(
            onCodeSent: (_) => throw StateError('UI callback failed'),
          ),
          throwsA(isA<StateError>()),
        );
      },
    );

    test(
      'retry after verificationFailed succeeds and clears deletionError',
      () async {
        var attempt = 0;
        auth.onVerifyPhoneNumber = ({
          required String phoneNumber,
          required Duration timeout,
          int? forceResendingToken,
          required PhoneVerificationCompleted verificationCompleted,
          required PhoneVerificationFailed verificationFailed,
          required PhoneCodeSent codeSent,
          required PhoneCodeAutoRetrievalTimeout codeAutoRetrievalTimeout,
        }) async {
          attempt++;
          if (attempt == 1) {
            verificationFailed(
              FirebaseAuthException(
                code: 'too-many-requests',
                message: 'Rate limited',
              ),
            );
          } else {
            codeSent('vid-retry', 9);
          }
        };

        final first = await state.sendDeletionReauthOtp();
        expect(first, isFalse);
        expect(state.deletionError, 'Rate limited');

        final second = await state.sendDeletionReauthOtp();
        expect(second, isTrue);
        expect(state.deletionError, isNull);
        expect(state.deletionVerificationId, 'vid-retry');
      },
    );

    test(
      'session change during in-flight verification ignores stale callback',
      () async {
        PhoneCodeSent? capturedCodeSent;
        auth.onVerifyPhoneNumber = ({
          required String phoneNumber,
          required Duration timeout,
          int? forceResendingToken,
          required PhoneVerificationCompleted verificationCompleted,
          required PhoneVerificationFailed verificationFailed,
          required PhoneCodeSent codeSent,
          required PhoneCodeAutoRetrievalTimeout codeAutoRetrievalTimeout,
        }) async {
          capturedCodeSent = codeSent;
        };

        final future = state.sendDeletionReauthOtp();
        await Future<void>.delayed(Duration.zero);

        auth.setCurrentUser(null);
        capturedCodeSent?.call('vid-stale', 99);

        final ok = await future;
        expect(ok, isFalse);
        expect(state.deletionVerificationId, isNull);
      },
    );
  });
}
