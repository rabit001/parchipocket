import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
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
}

// cloud_firestore 5.x seals DocumentSnapshot; Fake double is required for unit tests.
// ignore: subtype_of_sealed_class
class _FakeDocSnapshot extends Fake
    implements DocumentSnapshot<Map<String, dynamic>> {
  _FakeDocSnapshot(this.id);
  @override
  final String id;
}

class _FakePaginationFirestoreService extends FirestoreService {
  Object? nextBillsError;
  Object? nextExpensesError;
  Object? nextHouseholdError;
  Completer<void>? pendingCompleter;

  @override
  Future<FirestorePage<DemoBill>> loadBillsPage({
    DocumentSnapshot<Map<String, dynamic>>? startAfter,
    int limit = 50,
  }) async {
    if (pendingCompleter != null) await pendingCompleter!.future;
    if (nextBillsError != null) throw nextBillsError!;
    return FirestorePage<DemoBill>(
      items: [
        DemoBill(
          id: startAfter == null ? 'b1' : 'b2',
          store: 'Store',
          items: [BillLine(name: 'Item', quantity: 1, unitPrice: 10)],
          createdAt: DateTime.utc(2026, 12, 7),
          paymentMode: 'Cash',
        ),
      ],
      lastDocument: _FakeDocSnapshot(startAfter == null ? 'b1' : 'b2'),
      hasMore: startAfter == null,
    );
  }

  @override
  Future<FirestorePage<DemoExpense>> loadExpensesPage({
    DocumentSnapshot<Map<String, dynamic>>? startAfter,
    int limit = 50,
  }) async {
    if (nextExpensesError != null) throw nextExpensesError!;
    return FirestorePage<DemoExpense>(
      items: [
        DemoExpense(
          id: startAfter == null ? 'e1' : 'e2',
          title: 'Exp',
          category: 'Other',
          amount: 10,
          createdAt: DateTime.utc(2026, 12, 7),
        ),
      ],
      lastDocument: _FakeDocSnapshot(startAfter == null ? 'e1' : 'e2'),
      hasMore: startAfter == null,
    );
  }

  @override
  Future<FirestorePage<HouseholdExpense>> loadHouseholdExpensesPage({
    DocumentSnapshot<Map<String, dynamic>>? startAfter,
    int limit = 50,
  }) async {
    if (nextHouseholdError != null) throw nextHouseholdError!;
    return FirestorePage<HouseholdExpense>(
      items: [
        HouseholdExpense(
          id: startAfter == null ? 'h1' : 'h2',
          title: 'HH',
          category: 'Groceries',
          amount: 20,
          source: 'manual',
          createdAt: DateTime.utc(2026, 12, 7),
        ),
      ],
      lastDocument: _FakeDocSnapshot(startAfter == null ? 'h1' : 'h2'),
      hasMore: startAfter == null,
    );
  }

  @override
  Future<List<HouseholdExpense>> loadHouseholdExpenses() async {
    final page = await loadHouseholdExpensesPage(limit: 50);
    return page.items;
  }
}

void main() {
  group('ARCH-04: Pagination error propagation & cursor preservation', () {
    late _FakeAuth auth;
    late _FakePaginationFirestoreService firestore;
    late AppState state;

    setUp(() {
      auth = _FakeAuth(_FakeUser('user-a'));
      firestore = _FakePaginationFirestoreService();
      state =
          AppState()
            ..isDemoMode = false
            ..role = UserRole.shopOwner
            ..auth = auth
            ..firestoreService = firestore
            ..bills.clear()
            ..expenses.clear()
            ..householdExpenses.clear();
    });

    tearDown(() => state.dispose());

    test('loadMoreBills surfaces error, preserves cursor/data, and allows retry', () async {
      await state.ensureBillsLoaded();
      expect(state.bills.length, 1);
      expect(state.hasMoreBills, isTrue);

      firestore.nextBillsError = FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
      );
      final ok1 = await state.loadMoreBills();
      expect(ok1, isFalse);
      expect(state.isLoadingMoreBills, isFalse);
      expect(state.cloudError, contains('permission-denied'));
      expect(state.bills.length, 1);
      expect(state.hasMoreBills, isTrue);

      // Retry succeeds
      firestore.nextBillsError = null;
      final ok2 = await state.loadMoreBills();
      expect(ok2, isTrue);
      expect(state.cloudError, isNull);
      expect(state.bills.length, 2);
      expect(state.hasMoreBills, isFalse);
    });

    test('loadMoreExpenses sets _isOffline and cloudError on network error', () async {
      await state.ensureExpensesLoaded();
      firestore.nextExpensesError = FirebaseException(
        plugin: 'cloud_firestore',
        code: 'unavailable',
      );

      final ok = await state.loadMoreExpenses();
      expect(ok, isFalse);
      expect(state.isLoadingMoreExpenses, isFalse);
      expect(state.isOffline, isTrue);
      expect(state.cloudError, contains('unavailable'));
    });

    test('loadMoreHouseholdExpenses surfaces error and preserves cursor', () async {
      await state.refreshHouseholdExpenses();
      firestore.nextHouseholdError = FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
      );

      final ok = await state.loadMoreHouseholdExpenses();
      expect(ok, isFalse);
      expect(state.isLoadingMoreHouseholdExpenses, isFalse);
      expect(state.cloudError, contains('permission-denied'));
    });
  });
}
