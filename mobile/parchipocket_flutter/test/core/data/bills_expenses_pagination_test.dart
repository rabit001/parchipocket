// ignore_for_file: subtype_of_sealed_class

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parchipocket/app_state.dart';
import 'package:parchipocket/services/firestore_service.dart';

class _PaginatedDocSnapshot extends Fake
    implements DocumentSnapshot<Map<String, dynamic>> {
  _PaginatedDocSnapshot(this._id);
  final String _id;

  @override
  String get id => _id;
}

class _TestUser extends Fake implements User {
  _TestUser(this._uid);
  final String _uid;

  @override
  String get uid => _uid;

  @override
  String? get displayName => 'Shop Owner';

  @override
  String? get email => 'owner@example.com';

  @override
  String? get phoneNumber => null;
}

class _TestAuth extends Fake implements FirebaseAuth {
  final StreamController<User?> _controller =
      StreamController<User?>.broadcast();
  User? _currentUser;

  @override
  User? get currentUser => _currentUser;

  @override
  Stream<User?> authStateChanges() => _controller.stream;

  void emitUser(User? user) {
    _currentUser = user;
    _controller.add(user);
  }

  Future<void> close() => _controller.close();
}

class _PaginatedBillsExpensesService extends FirestoreService {
  _PaginatedBillsExpensesService({
    required this.allBills,
    required this.allExpenses,
    this.role = UserRole.shopOwner,
  });

  final List<DemoBill> allBills;
  final List<DemoExpense> allExpenses;
  final UserRole role;

  int billPageCalls = 0;
  int expensePageCalls = 0;
  final Set<String> pendingBills = <String>{};
  Completer<void>? holdBillPage;

  @override
  Set<String> get pendingBillIds => pendingBills;

  @override
  bool get hasPendingWrites => pendingBills.isNotEmpty;

  @override
  Future<Map<String, dynamic>?> loadUserProfile() async => <String, dynamic>{
    'name': 'Shop Owner',
    'role': role.name,
    'shopName': 'Test Shop',
  };

  @override
  Future<Set<String>> loadSavedShops() async => <String>{};

  @override
  Future<List<ClaimedReceipt>> loadClaimedReceipts() async =>
      <ClaimedReceipt>[];

  @override
  Future<HouseholdExpensePage> loadHouseholdExpensesPage({
    DocumentSnapshot<Map<String, dynamic>>? startAfter,
    int limit = 50,
  }) async =>
      const HouseholdExpensePage(items: <HouseholdExpense>[], hasMore: false);

  @override
  Future<FirestorePage<DemoBill>> loadBillsPage({
    DocumentSnapshot<Map<String, dynamic>>? startAfter,
    int limit = 50,
  }) async {
    billPageCalls++;
    if (holdBillPage != null) {
      await holdBillPage!.future;
    }
    final sorted =
        allBills.toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    var startIndex = 0;
    if (startAfter != null) {
      final idx = sorted.indexWhere((b) => b.id == startAfter.id);
      if (idx != -1) startIndex = idx + 1;
    }
    if (startIndex >= sorted.length) {
      return const FirestorePage<DemoBill>(items: <DemoBill>[], hasMore: false);
    }
    final endIndex =
        (startIndex + limit < sorted.length)
            ? startIndex + limit
            : sorted.length;
    final pageItems = sorted.sublist(startIndex, endIndex);
    return FirestorePage<DemoBill>(
      items: pageItems,
      lastDocument:
          pageItems.isNotEmpty
              ? _PaginatedDocSnapshot(pageItems.last.id)
              : null,
      hasMore: endIndex < sorted.length,
    );
  }

  @override
  Future<FirestorePage<DemoExpense>> loadExpensesPage({
    DocumentSnapshot<Map<String, dynamic>>? startAfter,
    int limit = 50,
  }) async {
    expensePageCalls++;
    final sorted =
        allExpenses.toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    var startIndex = 0;
    if (startAfter != null) {
      final idx = sorted.indexWhere((e) => e.id == startAfter.id);
      if (idx != -1) startIndex = idx + 1;
    }
    if (startIndex >= sorted.length) {
      return const FirestorePage<DemoExpense>(
        items: <DemoExpense>[],
        hasMore: false,
      );
    }
    final endIndex =
        (startIndex + limit < sorted.length)
            ? startIndex + limit
            : sorted.length;
    final pageItems = sorted.sublist(startIndex, endIndex);
    return FirestorePage<DemoExpense>(
      items: pageItems,
      lastDocument:
          pageItems.isNotEmpty
              ? _PaginatedDocSnapshot(pageItems.last.id)
              : null,
      hasMore: endIndex < sorted.length,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Finding 1: Paginated & Lazy-Loaded Bills and Seller Expenses', () {
    test(
      'Startup issues 0 bill/expense reads; customer skips seller expenses',
      () async {
        final auth = _TestAuth();
        final service = _PaginatedBillsExpensesService(
          role: UserRole.customer,
          allBills: <DemoBill>[],
          allExpenses: <DemoExpense>[],
        );
        final state = AppState(auth: auth)..firestoreService = service;

        auth.emitUser(_TestUser('cust-1'));
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        expect(service.billPageCalls, 0);
        expect(service.expensePageCalls, 0);

        // Customer accounts skip seller-only expenses
        await state.ensureExpensesLoaded(loadAll: true);
        expect(service.expensePageCalls, 0);

        await auth.close();
        state.dispose();
      },
    );

    test(
      'ensureBillsLoaded(loadAll: false) loads 50 items, loadMoreBills appends without duplicates',
      () async {
        final now = DateTime(2026, 11, 1);
        final bills = List<DemoBill>.generate(
          75,
          (i) => DemoBill(
            id: 'bill-$i',
            store: 'Test Shop',
            items: <BillLine>[
              BillLine(name: 'Item', quantity: 1, unitPrice: 100.0),
            ],
            createdAt: now.subtract(Duration(hours: i)),
            paymentMode: 'Cash',
          ),
        );

        final auth = _TestAuth();
        final service = _PaginatedBillsExpensesService(
          allBills: bills,
          allExpenses: <DemoExpense>[],
        );
        final state = AppState(auth: auth)..firestoreService = service;

        auth.emitUser(_TestUser('shop-1'));
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        await state.ensureBillsLoaded();
        expect(service.billPageCalls, 1);
        expect(state.bills.length, 50);
        expect(state.hasMoreBills, isTrue);

        final loadedMore = await state.loadMoreBills();
        expect(loadedMore, isTrue);
        expect(service.billPageCalls, 2);
        expect(state.bills.length, 75);
        expect(state.bills.map((b) => b.id).toSet().length, 75);
        expect(state.hasMoreBills, isFalse);

        await auth.close();
        state.dispose();
      },
    );

    test(
      'Concurrent ensureBillsLoaded() and ensureBillsLoaded(loadAll: true) coalesce without duplicate fetches',
      () async {
        final now = DateTime(2026, 11, 1);
        final bills = List<DemoBill>.generate(
          120,
          (i) => DemoBill(
            id: 'b-$i',
            store: 'Test Shop',
            items: <BillLine>[
              BillLine(name: 'Item', quantity: 1, unitPrice: 50.0),
            ],
            createdAt: now.subtract(Duration(minutes: i)),
            paymentMode: i % 3 == 0 ? 'Udhaar' : 'Cash',
            isUdhaar: i % 3 == 0,
            isSettled: false,
          ),
        );

        final auth = _TestAuth();
        final service = _PaginatedBillsExpensesService(
          allBills: bills,
          allExpenses: <DemoExpense>[],
        );
        final state = AppState(auth: auth)..firestoreService = service;

        auth.emitUser(_TestUser('shop-2'));
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        await Future.wait(<Future<void>>[
          state.ensureBillsLoaded(),
          state.ensureBillsLoaded(loadAll: true),
          state.ensureBillsLoaded(loadAll: true),
        ]);

        // 120 bills with pageSize 50 => exactly 3 page calls (50 + 50 + 20)
        expect(service.billPageCalls, 3);
        expect(state.bills.length, 120);
        expect(state.grossSales, 6000.0);
        expect(state.udhaarBills.length, 40);
        expect(state.outstandingTotal, 2000.0);

        await auth.close();
        state.dispose();
      },
    );

    test(
      'retryConnection skips unloaded collections and preserves pages 2..N + upserts synced bills',
      () async {
        final now = DateTime(2026, 11, 1);
        final bills = List<DemoBill>.generate(
          70,
          (i) => DemoBill(
            id: 'rb-$i',
            store: 'Test Shop',
            items: <BillLine>[
              BillLine(name: 'Item', quantity: 1, unitPrice: 10.0),
            ],
            createdAt: now.subtract(Duration(hours: i)),
            paymentMode: 'Cash',
            isSaved: i != 0,
          ),
        );

        final auth = _TestAuth();
        final service = _PaginatedBillsExpensesService(
          allBills: bills,
          allExpenses: <DemoExpense>[],
        );
        final state = AppState(auth: auth)..firestoreService = service;

        auth.emitUser(_TestUser('shop-3'));
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        // Unloaded -> retryConnection does 0 bill/expense reads
        await state.retryConnection();
        expect(service.billPageCalls, 0);
        expect(service.expensePageCalls, 0);

        // Load all 70 bills
        await state.ensureBillsLoaded(loadAll: true);
        expect(state.bills.length, 70);
        expect(state.bills.first.isSaved, isFalse);

        // Simulate server ack on rb-0, then retryConnection
        bills[0] = DemoBill(
          id: 'rb-0',
          store: 'Test Shop',
          items: <BillLine>[
            BillLine(name: 'Item', quantity: 1, unitPrice: 10.0),
          ],
          createdAt: bills[0].createdAt,
          paymentMode: 'Cash',
          isSaved: true,
        );
        await state.retryConnection();
        expect(state.bills.length, 70);
        expect(state.bills.first.isSaved, isTrue);

        await auth.close();
        state.dispose();
      },
    );
  });
}
