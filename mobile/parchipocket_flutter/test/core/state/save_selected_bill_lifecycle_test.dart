import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parchipocket/app_state.dart';
import 'package:parchipocket/services/firestore_service.dart';

class _FakeUser extends Fake implements User {
  _FakeUser(this.uid);
  @override
  final String uid;
}

class _FakeAuth extends Fake implements FirebaseAuth {
  _FakeAuth(this.user);
  User? user;

  @override
  User? get currentUser => user;

  @override
  Future<void> signOut() async {
    user = null;
  }
}

class _FakeFirestoreService extends FirestoreService {
  Completer<void>? saveBillCompleter;
  Object? saveBillError;
  bool pendingWrites = false;

  @override
  bool get hasPendingWrites => pendingWrites;

  @override
  Future<void> saveBill(DemoBill bill) async {
    if (saveBillCompleter != null) {
      await saveBillCompleter!.future;
    }
    if (saveBillError != null) {
      throw saveBillError!;
    }
  }
}

void main() {
  group('DATA-03: saveSelectedBill loading & disposal lifecycle', () {
    late _FakeAuth auth;
    late _FakeFirestoreService firestore;
    late AppState state;
    late DemoBill bill;

    setUp(() {
      auth = _FakeAuth(_FakeUser('user-a'));
      firestore = _FakeFirestoreService();
      bill = DemoBill(
        id: 'bill-1',
        store: 'Test Store',
        items: [BillLine(name: 'Milk', quantity: 1, unitPrice: 60)],
        createdAt: DateTime.utc(2026, 12, 7),
        paymentMode: 'Cash',
        isSaved: false,
      );
      state =
          AppState()
            ..isDemoMode = false
            ..auth = auth
            ..firestoreService = firestore
            ..bills.add(bill)
            ..selectedBill = bill;
    });

    test('online success marks bill saved and clears isCloudLoading', () async {
      final ok = await state.saveSelectedBill();
      expect(ok, isTrue);
      expect(state.isCloudLoading, isFalse);
      expect(state.selectedBill?.isSaved, isTrue);
      expect(state.cloudError, isNull);
      state.dispose();
    });

    test('failure clears isCloudLoading and keeps state usable', () async {
      firestore.saveBillError = FirebaseException(
        plugin: 'cloud_firestore',
        code: 'unavailable',
      );
      final ok = await state.saveSelectedBill();
      expect(ok, isFalse);
      expect(state.isCloudLoading, isFalse);
      expect(state.cloudError, isNotNull);
      state.dispose();
    });

    test('completion after AppState.dispose() does not throw', () async {
      firestore.saveBillCompleter = Completer<void>();
      final future = state.saveSelectedBill();
      expect(state.isCloudLoading, isTrue);

      state.dispose();
      firestore.saveBillCompleter!.complete();
      final ok = await future;
      expect(ok, isFalse);
    });

    test('completion after account switch does not clear new session loading', () async {
      firestore.saveBillCompleter = Completer<void>();
      final future = state.saveSelectedBill();
      expect(state.isCloudLoading, isTrue);

      // Switch to demo/new session while saveBill is in flight
      await state.enterDemoMode();
      state.isCloudLoading = true; // Simulate new session loading

      firestore.saveBillCompleter!.complete();
      final ok = await future;
      expect(ok, isFalse);
      expect(state.isCloudLoading, isTrue);
      state.dispose();
    });

    test('preserves _isOffline when other pending writes exist', () async {
      state.setOffline(true);
      firestore.pendingWrites = true;
      final ok = await state.saveSelectedBill();
      expect(ok, isTrue);
      expect(state.isOffline, isTrue);
      state.dispose();
    });

    test('signOut() completes while saveSelectedBill() is awaiting server ACK', () async {
      firestore.saveBillCompleter = Completer<void>();
      final saveFuture = state.saveSelectedBill();
      expect(state.isCloudLoading, isTrue);

      final signedOut = await state.signOut();
      expect(signedOut, isTrue);
      expect(state.isCloudLoading, isFalse);

      firestore.saveBillCompleter!.complete();
      final saveResult = await saveFuture;
      expect(saveResult, isFalse);
      state.dispose();
    });
  });
}
