import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parchipocket/core/notifications/notification_service.dart';

void main() {
  group('ARCH-02: NotificationService token refresh race & error guards', () {
    late NotificationService service;
    late StreamController<String> refreshController;
    late List<String> writtenTokens;
    late List<String> deletedTokens;

    setUp(() {
      refreshController = StreamController<String>.broadcast();
      writtenTokens = [];
      deletedTokens = [];
      service =
          NotificationService()
            ..onTokenRefreshOverrideForTest = refreshController.stream
            ..writeTokenOverrideForTest =
                (uid, tok) async {
                  writtenTokens.add('$uid:$tok');
                }
            ..deleteTokenOverrideForTest =
                (uid, tok) async {
                  deletedTokens.add('$uid:$tok');
                };
    });

    tearDown(() async {
      await service.dispose();
      await refreshController.close();
    });

    test('normal sign-in registers token and handles refresh for current user', () async {
      service.getTokenOverrideForTest = () async => 'tok-1';
      await service.registerTokenForUser('user-a');

      refreshController.add('tok-2');
      await Future<void>.delayed(Duration.zero);

      expect(writtenTokens, ['user-a:tok-1', 'user-a:tok-2']);
    });

    test('sign-out while getToken is pending prevents stale token write', () async {
      final tokenCompleter = Completer<String?>();
      service.getTokenOverrideForTest = () => tokenCompleter.future;
      final regFuture = service.registerTokenForUser('user-a');

      service.getTokenOverrideForTest = () async => 'tok-old';
      await service.unregisterTokenForUser('user-a');

      tokenCompleter.complete('tok-stale');
      await regFuture;

      expect(writtenTokens, isEmpty);
      expect(deletedTokens, ['user-a:tok-old']);
    });

    test('account switch while registration is pending prevents User A write', () async {
      final userACompleter = Completer<String?>();
      service.getTokenOverrideForTest = () => userACompleter.future;
      final regA = service.registerTokenForUser('user-a');

      service.getTokenOverrideForTest = () async => 'tok-b';
      await service.registerTokenForUser('user-b');

      userACompleter.complete('tok-a');
      await regA;

      expect(writtenTokens, ['user-b:tok-b']);
    });

    test('token refresh write error is caught and does not throw unhandled async error', () async {
      service.getTokenOverrideForTest = () async => 'tok-1';
      service.writeTokenOverrideForTest = (uid, tok) async {
        if (tok == 'tok-fail') throw Exception('permission-denied');
        writtenTokens.add('$uid:$tok');
      };
      await service.registerTokenForUser('user-a');

      refreshController.add('tok-fail');
      await Future<void>.delayed(Duration.zero);

      expect(writtenTokens, ['user-a:tok-1']);
    });

    test('concurrent onTokenRefresh events preserve newest token as final write', () async {
      final firstWriteStarted = Completer<void>();
      final allowFirstWrite = Completer<void>();
      String? lastWrittenToken;

      service.getTokenOverrideForTest = () async => 'tok-init';
      service.writeTokenOverrideForTest = (uid, tok) async {
        if (tok == 'tok-stale') {
          firstWriteStarted.complete();
          await allowFirstWrite.future;
        }
        lastWrittenToken = tok;
        writtenTokens.add('$uid:$tok');
      };
      await service.registerTokenForUser('user-a');

      refreshController.add('tok-stale');
      await firstWriteStarted.future;
      refreshController.add('tok-fresh');
      await Future<void>.delayed(Duration.zero);

      allowFirstWrite.complete();
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(lastWrittenToken, 'tok-fresh');
      expect(writtenTokens, [
        'user-a:tok-init',
        'user-a:tok-stale',
        'user-a:tok-fresh',
      ]);
    });

    test('in-flight writeToken cannot recreate token after unregisterTokenForUser', () async {
      final firestoreState = <String, String>{};
      final writeStarted = Completer<void>();
      final allowWrite = Completer<void>();

      service.getTokenOverrideForTest = () async => 'tok-1';
      service.writeTokenOverrideForTest = (uid, tok) async {
        writeStarted.complete();
        await allowWrite.future;
        firestoreState['$uid:$tok'] = tok;
      };
      service.deleteTokenOverrideForTest = (uid, tok) async {
        firestoreState.remove('$uid:$tok');
      };

      final regFuture = service.registerTokenForUser('user-a');
      await writeStarted.future;

      final unregFuture = service.unregisterTokenForUser('user-a');
      allowWrite.complete();

      await Future.wait([regFuture, unregFuture]);
      expect(firestoreState, isEmpty);
    });

    test('stale unregisterTokenForUser suspended at getToken cannot delete new session token', () async {
      final firestoreState = <String, String>{};
      final oldGetToken = Completer<String?>();

      service.writeTokenOverrideForTest = (uid, tok) async {
        firestoreState['$uid:$tok'] = tok;
      };
      service.deleteTokenOverrideForTest = (uid, tok) async {
        firestoreState.remove('$uid:$tok');
      };

      service.getTokenOverrideForTest = () => oldGetToken.future;
      final oldUnreg = service.unregisterTokenForUser('user-a');

      // User A signs back in before old unregister's getToken completes
      service.getTokenOverrideForTest = () async => 'tok-1';
      await service.registerTokenForUser('user-a');

      oldGetToken.complete('tok-1');
      await oldUnreg;

      expect(firestoreState['user-a:tok-1'], 'tok-1');
    });

    test('overlapping cancel() does not clear newer account subscription', () async {
      final cancelCompleter = Completer<void>();
      final oldController = StreamController<String>.broadcast(
        onCancel: () => cancelCompleter.future,
      );
      final newController = StreamController<String>.broadcast();
      var newListenerCancelled = false;
      newController.onCancel = () {
        newListenerCancelled = true;
      };

      service.getTokenOverrideForTest = () async => 'tok-a';
      service.onTokenRefreshOverrideForTest = oldController.stream;
      await service.registerTokenForUser('user-a');

      // Start unregistering user-a (blocks in oldController's onCancel)
      final unregA = service.unregisterTokenForUser('user-a');

      // Immediately register user-b with a new stream
      service.getTokenOverrideForTest = () async => 'tok-b';
      service.onTokenRefreshOverrideForTest = newController.stream;
      await service.registerTokenForUser('user-b');

      // Complete old cancel; user-b's subscription must still be active
      cancelCompleter.complete();
      await unregA;

      newController.add('tok-b-2');
      await Future<void>.delayed(Duration.zero);
      expect(writtenTokens, ['user-a:tok-a', 'user-b:tok-b', 'user-b:tok-b-2']);
      expect(newListenerCancelled, isFalse);

      // Unregistering user-b must still cancel user-b's subscription (not leaked)
      await service.unregisterTokenForUser('user-b');
      expect(newListenerCancelled, isTrue);

      await oldController.close();
      await newController.close();
    });

    test('dispose() during initialize() prevents subscriptions, initial navigation, and re-init', () async {
      final localInitCompleter = Completer<void>();
      final navigated = <String>[];
      final msgController = StreamController<RemoteMessage>.broadcast();
      final openedController = StreamController<RemoteMessage>.broadcast();

      service.setNavigator((route) => navigated.add(route));
      service.localInitOverrideForTest = () => localInitCompleter.future;
      service.onMessageStreamOverrideForTest = msgController.stream;
      service.onMessageOpenedAppStreamOverrideForTest = openedController.stream;
      service.getInitialMessageOverrideForTest = () async => const RemoteMessage(
        data: {'route': 'bills'},
      );

      final initFuture = service.initialize();
      await service.dispose();
      localInitCompleter.complete();
      await initFuture;

      // Re-initialization after dispose() is a no-op
      await service.initialize();

      expect(msgController.hasListener, isFalse);
      expect(openedController.hasListener, isFalse);
      expect(navigated, isEmpty);

      await msgController.close();
      await openedController.close();
    });

    test('dispose() while getInitialMessage() is pending cancels subscriptions and blocks navigation', () async {
      final initialCompleter = Completer<RemoteMessage?>();
      final navigated = <String>[];
      final msgController = StreamController<RemoteMessage>.broadcast();
      final openedController = StreamController<RemoteMessage>.broadcast();

      service.setNavigator((route) => navigated.add(route));
      service.localInitOverrideForTest = () async {};
      service.onMessageStreamOverrideForTest = msgController.stream;
      service.onMessageOpenedAppStreamOverrideForTest = openedController.stream;
      service.getInitialMessageOverrideForTest = () => initialCompleter.future;

      final initFuture = service.initialize();
      await Future<void>.delayed(Duration.zero);
      expect(msgController.hasListener, isTrue);
      expect(openedController.hasListener, isTrue);

      await service.dispose();
      expect(msgController.hasListener, isFalse);
      expect(openedController.hasListener, isFalse);

      initialCompleter.complete(const RemoteMessage(data: {'route': 'bills'}));
      await initFuture;
      expect(navigated, isEmpty);

      await msgController.close();
      await openedController.close();
    });

    test('token registration, refresh, and unregister errors are reported without poisoning chain', () async {
      final reported = <String>[];
      service.onTokenErrorForTest = (op, _) => reported.add(op);
      service.getTokenOverrideForTest = () async => 'tok-1';
      service.writeTokenOverrideForTest = (uid, tok) async {
        if (tok == 'tok-fail') throw Exception('permission-denied');
        writtenTokens.add('$uid:$tok');
      };
      service.deleteTokenOverrideForTest = (_, __) async {
        throw Exception('delete-failed');
      };

      await service.registerTokenForUser('user-a');
      refreshController.add('tok-fail');
      await Future<void>.delayed(Duration.zero);
      refreshController.add('tok-ok');
      await Future<void>.delayed(Duration.zero);
      await service.unregisterTokenForUser('user-a');

      expect(reported, ['onTokenRefresh', 'unregisterToken']);
      expect(writtenTokens, ['user-a:tok-1', 'user-a:tok-ok']);
    });

    test('repeated register and unregister calls leave no duplicate listeners or stale tokens', () async {
      final firestoreState = <String, String>{};
      service.getTokenOverrideForTest = () async => 'tok-1';
      service.writeTokenOverrideForTest = (uid, tok) async {
        firestoreState['$uid:$tok'] = tok;
      };
      service.deleteTokenOverrideForTest = (uid, tok) async {
        firestoreState.remove('$uid:$tok');
      };

      await service.registerTokenForUser('user-a');
      await service.unregisterTokenForUser('user-a');
      await service.registerTokenForUser('user-a');
      refreshController.add('tok-2');
      await Future<void>.delayed(Duration.zero);
      expect(firestoreState, {'user-a:tok-1': 'tok-1', 'user-a:tok-2': 'tok-2'});

      await service.unregisterTokenForUser('user-a');
      expect(refreshController.hasListener, isFalse);
    });

    test('late message and message-opened callbacks after dispose() are ignored', () async {
      final navigated = <String>[];
      final msgController = StreamController<RemoteMessage>.broadcast();
      final openedController = StreamController<RemoteMessage>.broadcast();

      service.setNavigator((route) => navigated.add(route));
      service.localInitOverrideForTest = () async {};
      service.onMessageStreamOverrideForTest = msgController.stream;
      service.onMessageOpenedAppStreamOverrideForTest = openedController.stream;
      service.getInitialMessageOverrideForTest = () async => null;

      await service.initialize();
      await service.dispose();

      msgController.add(const RemoteMessage(messageId: 'late-1'));
      openedController.add(const RemoteMessage(data: {'route': 'bills'}));
      await Future<void>.delayed(Duration.zero);

      expect(msgController.hasListener, isFalse);
      expect(openedController.hasListener, isFalse);
      expect(navigated, isEmpty);

      await msgController.close();
      await openedController.close();
    });
  });
}
