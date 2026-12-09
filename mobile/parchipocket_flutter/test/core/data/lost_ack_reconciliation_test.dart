import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parchipocket/app_state.dart';
import 'package:parchipocket/services/firestore_service.dart';

class _FakeUser extends Fake implements User {
  @override
  String get uid => 'lost-ack-user-1';
}

class _FakeAuth extends Fake implements FirebaseAuth {
  final _user = _FakeUser();

  @override
  User? get currentUser => _user;
}

// cloud_firestore 5.x seals DocumentSnapshot; Fake double is required for unit tests.
// ignore: subtype_of_sealed_class
class _FakeSnapshot extends Fake implements DocumentSnapshot<Map<String, dynamic>> {
  _FakeSnapshot(this._exists, this._data);
  final bool _exists;
  final Map<String, dynamic>? _data;

  @override
  bool get exists => _exists;

  @override
  Map<String, dynamic>? data() => _data;
}

// cloud_firestore 5.x seals DocumentReference; Fake double is required for unit tests.
// ignore: subtype_of_sealed_class
class _FakeDocRef extends Fake implements DocumentReference<Map<String, dynamic>> {
  _FakeDocRef(this.id, this.store);

  @override
  final String id;
  final _FakeStore store;

  @override
  CollectionReference<Map<String, dynamic>> collection(String path) =>
      _FakeCollectionRef(store);

  @override
  Future<void> set(Map<String, dynamic> data, [SetOptions? options]) async {
    store.setCalls++;
    await Future<void>.delayed(Duration.zero);
    if (store.setError != null) {
      throw store.setError!;
    }
    store.serverDoc = data;
  }

  @override
  Future<DocumentSnapshot<Map<String, dynamic>>> get([GetOptions? options]) async {
    if (options?.source == Source.cache) {
      throw FirebaseException(plugin: 'cloud_firestore', code: 'unavailable');
    }
    if (store.serverGetError != null) {
      throw store.serverGetError!;
    }
    return _FakeSnapshot(store.serverDoc != null, store.serverDoc);
  }
}

// cloud_firestore 5.x seals CollectionReference/Query; Fake double is required for unit tests.
// ignore: subtype_of_sealed_class
class _FakeCollectionRef extends Fake
    implements CollectionReference<Map<String, dynamic>> {
  _FakeCollectionRef(this.store);
  final _FakeStore store;

  @override
  DocumentReference<Map<String, dynamic>> doc([String? path]) =>
      _FakeDocRef(path ?? 'doc-1', store);
}

class _FakeTransaction extends Fake implements Transaction {
  _FakeTransaction(this.store);
  final _FakeStore store;

  @override
  Future<DocumentSnapshot<T>> get<T extends Object?>(
    DocumentReference<T> documentReference,
  ) async {
    return _FakeSnapshot(store.serverDoc != null, store.serverDoc)
        as DocumentSnapshot<T>;
  }

  @override
  Transaction set<T>(
    DocumentReference<T> documentReference,
    T data, [
    SetOptions? options,
  ]) {
    store.serverDoc = Map<String, dynamic>.from(data! as Map);
    return this;
  }
}

class _FakeStore extends Fake implements FirebaseFirestore {
  Map<String, dynamic>? serverDoc;
  Object? transactionError;
  Object? setError;
  Object? serverGetError;
  int setCalls = 0;

  @override
  CollectionReference<Map<String, dynamic>> collection(String collectionPath) =>
      _FakeCollectionRef(this);

  @override
  Future<T> runTransaction<T>(
    TransactionHandler<T> transactionHandler, {
    Duration timeout = const Duration(seconds: 30),
    int maxAttempts = 5,
  }) async {
    if (transactionError != null) {
      throw transactionError!;
    }
    return transactionHandler(_FakeTransaction(this));
  }
}

void main() {
  group('DATA-02: Lost transaction ACK reconciliation', () {
    late _FakeStore store;
    late FirestoreService service;
    late List<String> syncedIds;
    late List<Object> rejectedErrors;

    setUp(() {
      store = _FakeStore();
      service = FirestoreService(firestore: store, auth: _FakeAuth());
      syncedIds = [];
      rejectedErrors = [];
      service.onBillSynced = (id, _) => syncedIds.add(id);
      service.onBillRejected = (_, __, err) => rejectedErrors.add(err);
      service.onExpenseSynced = (id, _) => syncedIds.add(id);
      service.onExpenseRejected = (_, __, err) => rejectedErrors.add(err);
      service.onHouseholdExpenseSynced = (id, _) => syncedIds.add(id);
      service.onHouseholdExpenseRejected = (_, __, err) => rejectedErrors.add(err);
    });

    test('normal transaction success writes to server without fallback set()', () async {
      final expense = DemoExpense(
        id: 'exp-normal-1',
        title: 'Tea',
        category: 'Other',
        amount: 20,
        createdAt: DateTime.utc(2026, 12, 7),
      );
      await service.addExpense(expense);

      expect(store.setCalls, 0);
      expect(store.serverDoc?['title'], 'Tea');
      expect(service.lastOperationWasOffline, isFalse);
      expect(service.hasPendingWrites, isFalse);
    });

    test('lost ACK on addExpense reconciles matching server doc as synced', () async {
      final createdAt = DateTime.utc(2026, 12, 7, 10, 0);
      final expense = DemoExpense(
        id: 'exp-lost-ack-1',
        title: 'Milk',
        category: 'Groceries',
        amount: 60,
        createdAt: createdAt,
      );
      // Simulate: transaction committed on server, then client got unavailable,
      // and fallback set() was rejected with permission-denied.
      store.serverDoc = {
        'id': 'exp-lost-ack-1',
        'title': 'Milk',
        'category': 'Groceries',
        'amount': 60.0,
        'createdAt': Timestamp.fromDate(createdAt),
      };
      store.transactionError = FirebaseException(
        plugin: 'cloud_firestore',
        code: 'unavailable',
      );
      store.setError = FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
      );

      await service.addExpense(expense);
      await Future<void>.delayed(Duration.zero);

      expect(syncedIds, ['exp-lost-ack-1']);
      expect(rejectedErrors, isEmpty);
      expect(service.hasPendingWrites, isFalse);
    });

    test('lost ACK on addHouseholdExpense reconciles matching server doc as synced', () async {
      final createdAt = DateTime.utc(2026, 12, 7, 10, 5);
      final expense = HouseholdExpense(
        id: 'hh-lost-ack-1',
        title: 'Bread',
        category: 'Groceries',
        amount: 40,
        source: 'manual',
        createdAt: createdAt,
      );
      store.serverDoc = {
        'id': 'hh-lost-ack-1',
        'title': 'Bread',
        'category': 'Groceries',
        'amount': 40.0,
        'source': 'manual',
        'createdAt': Timestamp.fromDate(createdAt),
      };
      store.transactionError = FirebaseException(
        plugin: 'cloud_firestore',
        code: 'deadline-exceeded',
      );
      store.setError = FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
      );

      await service.addHouseholdExpense(expense);
      await Future<void>.delayed(Duration.zero);

      expect(syncedIds, ['hh-lost-ack-1']);
      expect(rejectedErrors, isEmpty);
      expect(service.hasPendingWrites, isFalse);
    });

    test('conflicting server doc reports ExpenseIdCollisionException instead of false sync', () async {
      final createdAt = DateTime.utc(2026, 12, 7, 10, 10);
      final expense = DemoExpense(
        id: 'exp-conflict-1',
        title: 'Requested Item',
        category: 'Other',
        amount: 100,
        createdAt: createdAt,
      );
      store.serverDoc = {
        'id': 'exp-conflict-1',
        'title': 'Different Existing Item',
        'category': 'Other',
        'amount': 999.0,
        'createdAt': Timestamp.fromDate(createdAt),
      };
      store.transactionError = FirebaseException(
        plugin: 'cloud_firestore',
        code: 'unavailable',
      );
      store.setError = FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
      );

      await service.addExpense(expense);
      await Future<void>.delayed(Duration.zero);

      expect(syncedIds, isEmpty);
      expect(rejectedErrors.single, isA<ExpenseIdCollisionException>());
      expect(service.hasPendingWrites, isFalse);
    });

    test('genuine permission-denied when server doc does not exist reports rejection', () async {
      final expense = DemoExpense(
        id: 'exp-denied-1',
        title: 'Blocked',
        category: 'Other',
        amount: 50,
        createdAt: DateTime.utc(2026, 12, 7),
      );
      store.serverDoc = null;
      store.transactionError = FirebaseException(
        plugin: 'cloud_firestore',
        code: 'unavailable',
      );
      store.setError = FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
      );

      await service.addExpense(expense);
      await Future<void>.delayed(Duration.zero);

      expect(syncedIds, isEmpty);
      expect(rejectedErrors.single, isA<FirebaseException>());
      expect((rejectedErrors.single as FirebaseException).code, 'permission-denied');
      expect(service.hasPendingWrites, isFalse);
    });

    test('createBill lost ACK reconciles matching server doc as synced', () async {
      final createdAt = DateTime.utc(2026, 12, 7, 11, 0);
      final bill = DemoBill(
        id: 'bill-lost-ack-1',
        store: 'Test Store',
        customerPhone: '9876543210',
        paymentMode: 'Cash',
        items: [BillLine(name: 'Rice', quantity: 1, unitPrice: 200)],
        createdAt: createdAt,
      );
      // First commit on server (simulating server-side transaction commit),
      // then client retries after lost ACK and hits permission-denied on set().
      await service.createBill(bill);
      store.transactionError = FirebaseException(
        plugin: 'cloud_firestore',
        code: 'unavailable',
      );
      store.setError = FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
      );

      await service.createBill(bill);
      await Future<void>.delayed(Duration.zero);

      expect(syncedIds, ['bill-lost-ack-1']);
      expect(rejectedErrors, isEmpty);
      expect(service.hasPendingWrites, isFalse);
    });

    test('createBill conflicting server doc reports BillIdCollisionException', () async {
      final createdAt = DateTime.utc(2026, 12, 7, 11, 5);
      final bill = DemoBill(
        id: 'bill-conflict-1',
        store: 'Test Store',
        customerPhone: '9876543210',
        paymentMode: 'Cash',
        items: [BillLine(name: 'Rice', quantity: 1, unitPrice: 200)],
        createdAt: createdAt,
      );
      store.serverDoc = {
        'id': 'bill-conflict-1',
        'customerPhone': '1111111111',
        'paymentMode': 'UPI',
        'total': 999.0,
        'items': [
          {'name': 'Other', 'quantity': 1, 'unitPrice': 999.0},
        ],
        'createdAt': Timestamp.fromDate(createdAt),
      };
      store.transactionError = FirebaseException(
        plugin: 'cloud_firestore',
        code: 'unavailable',
      );
      store.setError = FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
      );

      await service.createBill(bill);
      await Future<void>.delayed(Duration.zero);

      expect(syncedIds, isEmpty);
      expect(rejectedErrors.single, isA<BillIdCollisionException>());
      expect(service.hasPendingWrites, isFalse);
    });

    test('serverGetError during reconciliation fails closed with permission-denied', () async {
      final expense = DemoExpense(
        id: 'exp-server-err-1',
        title: 'Blocked',
        category: 'Other',
        amount: 50,
        createdAt: DateTime.utc(2026, 12, 7),
      );
      store.transactionError = FirebaseException(
        plugin: 'cloud_firestore',
        code: 'unavailable',
      );
      store.setError = FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
      );
      store.serverGetError = FirebaseException(
        plugin: 'cloud_firestore',
        code: 'unavailable',
      );

      await service.addExpense(expense);
      await Future<void>.delayed(Duration.zero);

      expect(syncedIds, isEmpty);
      expect(rejectedErrors.single, isA<FirebaseException>());
      expect((rejectedErrors.single as FirebaseException).code, 'permission-denied');
      expect(service.hasPendingWrites, isFalse);
    });
  });
}
