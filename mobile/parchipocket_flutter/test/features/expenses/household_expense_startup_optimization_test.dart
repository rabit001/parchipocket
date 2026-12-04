// ignore_for_file: subtype_of_sealed_class

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parchipocket/app_state.dart';
import 'package:parchipocket/features/customer/presentation/customer_screens.dart';
import 'package:parchipocket/services/firestore_service.dart';

class _StartupTestDocSnapshot extends Fake
    implements DocumentSnapshot<Map<String, dynamic>> {
  _StartupTestDocSnapshot(this._id);
  final String _id;

  @override
  String get id => _id;
}

class _StartupTestUser extends Fake implements User {
  _StartupTestUser(this._uid);
  final String _uid;

  @override
  String get uid => _uid;

  @override
  String? get displayName => 'Test User';

  @override
  String? get email => 'test@example.com';

  @override
  String? get phoneNumber => null;
}

class _StartupTestAuth extends Fake implements FirebaseAuth {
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

class _StartupTestFirestoreService extends FirestoreService {
  _StartupTestFirestoreService({
    required this.allExpenses,
    this.simulateOffline = false,
    this.pendingIds = const <String>{},
  });

  final List<HouseholdExpense> allExpenses;
  bool simulateOffline;
  final Set<String> pendingIds;

  int pageCalls = 0;
  int expenseDateRangeCalls = 0;
  int fullMonthCalls = 0;
  Completer<void>? holdExpenseDateQuery;
  Completer<void>? holdFullMonthQuery;

  @override
  bool get hasPendingWrites => pendingIds.isNotEmpty;

  @override
  Future<Map<String, dynamic>?> loadUserProfile() async => <String, dynamic>{
    'name': 'Test User',
    'role': 'customer',
  };

  @override
  Future<List<DemoBill>> loadBills() async => <DemoBill>[];

  @override
  Future<List<DemoExpense>> loadExpenses() async => <DemoExpense>[];

  @override
  Future<Set<String>> loadSavedShops() async => <String>{};

  @override
  Future<List<ClaimedReceipt>> loadClaimedReceipts() async =>
      <ClaimedReceipt>[];

  @override
  Future<HouseholdExpensePage> loadHouseholdExpensesPage({
    DocumentSnapshot<Map<String, dynamic>>? startAfter,
    int limit = 50,
  }) async {
    pageCalls++;
    lastOperationWasOffline = simulateOffline || pendingIds.isNotEmpty;

    final sorted =
        allExpenses.toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    var startIndex = 0;
    if (startAfter != null) {
      final idx = sorted.indexWhere((e) => e.id == startAfter.id);
      if (idx != -1) startIndex = idx + 1;
    }

    if (startIndex >= sorted.length) {
      return const HouseholdExpensePage(
        items: <HouseholdExpense>[],
        hasMore: false,
      );
    }

    final endIndex =
        (startIndex + limit < sorted.length)
            ? startIndex + limit
            : sorted.length;
    final pageItems = sorted.sublist(startIndex, endIndex);
    final hasMore = endIndex < sorted.length;

    return HouseholdExpensePage(
      items: pageItems,
      lastDocument:
          pageItems.isNotEmpty
              ? _StartupTestDocSnapshot(pageItems.last.id)
              : null,
      hasMore: hasMore,
    );
  }

  @override
  Future<List<HouseholdExpense>> loadHouseholdExpensesByExpenseDateRange(
    DateTime startDate,
    DateTime endDate, {
    int batchSize = 500,
    int? limit,
  }) async {
    expenseDateRangeCalls++;
    if (holdExpenseDateQuery != null) {
      await holdExpenseDateQuery!.future;
    }
    lastOperationWasOffline = simulateOffline;
    return allExpenses.where((e) {
        if (e.isVoided || e.expenseDate == null) return false;
        return !e.expenseDate!.isBefore(startDate) &&
            e.expenseDate!.isBefore(endDate);
      }).toList()
      ..sort((a, b) => b.effectiveDate.compareTo(a.effectiveDate));
  }

  @override
  Future<List<HouseholdExpense>> loadHouseholdExpensesForDateRange(
    DateTime startDate,
    DateTime endDate, {
    int batchSize = 500,
    int? limit,
  }) async {
    fullMonthCalls++;
    if (holdFullMonthQuery != null) {
      await holdFullMonthQuery!.future;
    }
    lastOperationWasOffline = simulateOffline;
    return allExpenses.where((e) {
        if (e.isVoided) return false;
        final d = e.effectiveDate;
        return !d.isBefore(startDate) && d.isBefore(endDate);
      }).toList()
      ..sort((a, b) => b.effectiveDate.compareTo(a.effectiveDate));
  }

  @override
  Future<List<HouseholdExpense>> loadHouseholdExpensesForMonth(
    int year,
    int month, {
    int batchSize = 500,
    int? limit,
  }) {
    final start = DateTime(year, month, 1);
    final end = DateTime(year, month + 1, 1);
    return loadHouseholdExpensesForDateRange(
      start,
      end,
      batchSize: batchSize,
      limit: limit,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Finding 4: Three-case shared household-expense loading', () {
    test(
      'Case A (< 50 total docs): 0 extra range queries and exact monthly total',
      () async {
        final now = DateTime.now();
        final startOfMonth = DateTime(now.year, now.month, 1);
        final prevMonth = startOfMonth.subtract(const Duration(days: 5));

        final items = <HouseholdExpense>[
          // Current month active (200)
          HouseholdExpense(
            id: 'cur-1',
            title: 'Groceries',
            category: 'Groceries',
            amount: 200.0,
            createdAt: startOfMonth.add(const Duration(days: 1)),
          ),
          // Created this month, backdated to previous month -> excluded from monthly total
          HouseholdExpense(
            id: 'backdated-out',
            title: 'Backdated out',
            category: 'Other',
            amount: 999.0,
            createdAt: startOfMonth.add(const Duration(days: 2)),
            expenseDate: prevMonth,
          ),
          // Created last month, dated this month -> included in monthly total (350)
          HouseholdExpense(
            id: 'forward-in',
            title: 'Dated in month',
            category: 'Bills',
            amount: 350.0,
            createdAt: prevMonth,
            expenseDate: startOfMonth.add(const Duration(hours: 12)),
          ),
          // Voided this month -> present in Daily Log, excluded from monthly total
          HouseholdExpense(
            id: 'voided-cur',
            title: 'Voided',
            category: 'Other',
            amount: 500.0,
            createdAt: startOfMonth.add(const Duration(days: 3)),
            isVoided: true,
          ),
        ];

        final auth = _StartupTestAuth();
        final service = _StartupTestFirestoreService(allExpenses: items);
        final state = AppState(auth: auth)..firestoreService = service;

        auth.emitUser(_StartupTestUser('user-a'));
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        expect(service.pageCalls, 1);
        expect(service.expenseDateRangeCalls, 0);
        expect(service.fullMonthCalls, 0);
        expect(state.householdExpenses.length, 4);
        expect(state.hasMoreHouseholdExpenses, isFalse);
        expect(state.monthlyHouseholdExpenses.map((e) => e.id).toSet(), {
          'cur-1',
          'forward-in',
        });
        expect(state.spentThisMonth, 550.0);

        // Refresh also uses Case A with 0 range queries
        await state.refreshHouseholdExpenses();
        expect(service.pageCalls, 2);
        expect(service.expenseDateRangeCalls, 0);
        expect(service.fullMonthCalls, 0);
        expect(state.spentThisMonth, 550.0);

        await auth.close();
        state.dispose();
      },
    );

    test(
      'Case B (>= 50 docs, page 1 reaches before month start): only expenseDate range query, no duplicate IDs',
      () async {
        final now = DateTime.now();
        final startOfMonth = DateTime(now.year, now.month, 1);
        final prevMonth = startOfMonth.subtract(const Duration(days: 3));

        final items = <HouseholdExpense>[
          // 10 current-month items (10 * 100 = 1000)
          for (var i = 0; i < 10; i++)
            HouseholdExpense(
              id: 'cur-$i',
              title: 'Current $i',
              category: 'Groceries',
              amount: 100.0,
              createdAt: startOfMonth.add(Duration(hours: i + 1)),
              expenseDate: startOfMonth.add(Duration(hours: i + 1)),
            ),
          // 1 backdated-out item created this month but dated last month
          HouseholdExpense(
            id: 'cur-backdated-out',
            title: 'Backdated out',
            category: 'Other',
            amount: 400.0,
            createdAt: startOfMonth.add(const Duration(hours: 20)),
            expenseDate: prevMonth,
          ),
          // 1 voided current-month item
          HouseholdExpense(
            id: 'cur-voided',
            title: 'Voided',
            category: 'Other',
            amount: 300.0,
            createdAt: startOfMonth.add(const Duration(hours: 15)),
            isVoided: true,
          ),
          // 48 older items created before startOfMonth (total 60 docs -> hasMore == true)
          for (var i = 0; i < 48; i++)
            HouseholdExpense(
              id: 'old-$i',
              title: 'Old $i',
              category: 'Transport',
              amount: 50.0,
              createdAt: prevMonth.subtract(Duration(hours: i + 1)),
              // Make old-47 (outside page 1) have expenseDate in current month!
              expenseDate:
                  i == 47
                      ? startOfMonth.add(const Duration(days: 2))
                      : prevMonth.subtract(Duration(hours: i + 1)),
            ),
        ];

        final auth = _StartupTestAuth();
        final service = _StartupTestFirestoreService(allExpenses: items);
        final state = AppState(auth: auth)..firestoreService = service;

        auth.emitUser(_StartupTestUser('user-b'));
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        expect(service.pageCalls, 1);
        expect(service.expenseDateRangeCalls, 1);
        expect(service.fullMonthCalls, 0);

        expect(state.householdExpenses.length, 50);
        expect(state.hasMoreHouseholdExpenses, isTrue);

        // Monthly aggregate has 10 cur-* + old-47 = 11 items (1000 + 50 = 1050), no duplicates
        final monthlyIds =
            state.monthlyHouseholdExpenses.map((e) => e.id).toList();
        expect(monthlyIds.length, 11);
        expect(monthlyIds.toSet().length, 11);
        expect(monthlyIds.contains('old-47'), isTrue);
        expect(monthlyIds.contains('cur-backdated-out'), isFalse);
        expect(monthlyIds.contains('cur-voided'), isFalse);
        expect(state.spentThisMonth, 1050.0);

        await auth.close();
        state.dispose();
      },
    );

    test(
      'Case C (> 50 current-month docs): page stays 50, monthly total includes all, infinite scroll works without duplicates',
      () async {
        final now = DateTime.now();
        final startOfMonth = DateTime(now.year, now.month, 1);

        final items = List<HouseholdExpense>.generate(
          75,
          (i) => HouseholdExpense(
            id: 'm-$i',
            title: 'Month item $i',
            category: 'Groceries',
            amount: 100.0,
            createdAt: startOfMonth.add(Duration(minutes: i + 1)),
          ),
        );

        final auth = _StartupTestAuth();
        final service = _StartupTestFirestoreService(allExpenses: items);
        final state = AppState(auth: auth)..firestoreService = service;

        auth.emitUser(_StartupTestUser('user-c'));
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        expect(service.pageCalls, 1);
        expect(service.expenseDateRangeCalls, 0);
        expect(service.fullMonthCalls, 1);

        expect(state.householdExpenses.length, 50);
        expect(state.hasMoreHouseholdExpenses, isTrue);
        expect(state.monthlyHouseholdExpenses.length, 75);
        expect(state.spentThisMonth, 7500.0);

        // Infinite scroll page 2 loads remaining 25 without duplicates
        final ok = await state.loadMoreHouseholdExpenses(pageSize: 50);
        expect(ok, isTrue);
        expect(state.householdExpenses.length, 75);
        expect(state.householdExpenses.map((e) => e.id).toSet().length, 75);
        expect(state.hasMoreHouseholdExpenses, isFalse);

        await auth.close();
        state.dispose();
      },
    );

    test('Auth change during Case B load discards stale results', () async {
      final now = DateTime.now();
      final startOfMonth = DateTime(now.year, now.month, 1);
      final prevMonth = startOfMonth.subtract(const Duration(days: 2));

      final itemsA = <HouseholdExpense>[
        for (var i = 0; i < 60; i++)
          HouseholdExpense(
            id: 'a-$i',
            title: 'A $i',
            category: 'Groceries',
            amount: 100.0,
            createdAt: prevMonth.subtract(Duration(hours: i)),
          ),
      ];

      final auth = _StartupTestAuth();
      final hold = Completer<void>();
      final service = _StartupTestFirestoreService(allExpenses: itemsA)
        ..holdExpenseDateQuery = hold;
      final state = AppState(auth: auth)..firestoreService = service;

      auth.emitUser(_StartupTestUser('user-a'));
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(service.expenseDateRangeCalls, 1);

      // Switch to User B while User A's Case B query is still in flight
      service.holdExpenseDateQuery = null;
      final itemsB = <HouseholdExpense>[
        HouseholdExpense(
          id: 'b-1',
          title: 'B 1',
          category: 'Bills',
          amount: 42.0,
          createdAt: startOfMonth.add(const Duration(hours: 1)),
        ),
      ];
      final serviceB = _StartupTestFirestoreService(allExpenses: itemsB);
      state.firestoreService = serviceB;
      auth.emitUser(_StartupTestUser('user-b'));

      // Release User A's stale query
      hold.complete();
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);

      expect(state.householdExpenses.map((e) => e.id).toList(), ['b-1']);
      expect(state.spentThisMonth, 42.0);

      await auth.close();
      state.dispose();
    });

    test(
      'Offline pending writes keep _isOffline true even if range query succeeds',
      () async {
        final now = DateTime.now();
        final startOfMonth = DateTime(now.year, now.month, 1);
        final prevMonth = startOfMonth.subtract(const Duration(days: 2));

        final items = <HouseholdExpense>[
          for (var i = 0; i < 60; i++)
            HouseholdExpense(
              id: 'p-$i',
              title: 'P $i',
              category: 'Groceries',
              amount: 10.0,
              createdAt: prevMonth.subtract(Duration(hours: i)),
            ),
        ];

        final auth = _StartupTestAuth();
        final service = _StartupTestFirestoreService(
          allExpenses: items,
          simulateOffline: false,
          pendingIds: {'p-0'},
        );
        final state = AppState(auth: auth)..firestoreService = service;

        auth.emitUser(_StartupTestUser('user-offline'));
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        // Case B's expenseDateQuery returned online (lastOperationWasOffline = false),
        // but hasPendingWrites is true so AppState.isOffline must stay true.
        expect(state.isOffline, isTrue);

        await auth.close();
        state.dispose();
      },
    );

    testWidgets(
      'HouseholdExpensesScreen header shows exact spentThisMonth and monthly count when Daily Log is paginated to 50',
      (tester) async {
        final now = DateTime.now();
        final startOfMonth = DateTime(now.year, now.month, 1);

        final items = List<HouseholdExpense>.generate(
          75,
          (i) => HouseholdExpense(
            id: 'w-$i',
            title: 'Item $i',
            category: 'Groceries',
            amount: 100.0,
            createdAt: startOfMonth.add(Duration(minutes: i + 1)),
          ),
        );

        final auth = _StartupTestAuth();
        final service = _StartupTestFirestoreService(allExpenses: items);
        late AppState state;

        await tester.runAsync(() async {
          state = AppState(auth: auth)..firestoreService = service;
          auth.emitUser(_StartupTestUser('user-widget'));
          await Future<void>.delayed(Duration.zero);
          await Future<void>.delayed(Duration.zero);
        });

        expect(state.householdExpenses.length, 50);
        expect(state.spentThisMonth, 7500.0);

        await tester.pumpWidget(
          MaterialApp(home: HouseholdExpensesScreen(state: state)),
        );
        await tester.pump();

        expect(find.text('Spent this month'), findsOneWidget);
        expect(find.text('₹7500'), findsOneWidget);
        expect(
          find.textContaining('75 purchase entries this month'),
          findsOneWidget,
        );
        await tester.scrollUntilVisible(
          find.text('Load older purchases'),
          500.0,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Load older purchases'), findsOneWidget);

        await tester.runAsync(() => auth.close());
        state.dispose();
      },
    );
  });
}
