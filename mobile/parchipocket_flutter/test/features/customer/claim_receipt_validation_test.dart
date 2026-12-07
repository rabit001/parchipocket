import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parchipocket/core/state/app_state.dart';
import 'package:parchipocket/features/customer/presentation/customer_screens.dart';

class _FakeClaimErrorAppState extends AppState {
  Object? nextError;

  @override
  bool get isDemoMode => false;

  @override
  bool get isAuthenticated => true;

  @override
  Future<ClaimedReceipt> claimReceipt(String code) async {
    throw nextError!;
  }
}

void main() {
  group('UX-05: ClaimReceiptScreen validation & error copy', () {
    late AppState state;

    setUp(() {
      state = AppState();
    });

    tearDown(() {
      state.dispose();
    });

    Widget buildApp() => MaterialApp(
      home: ScanBillScreen(state: state),
    );

    testWidgets('empty claim code shows actionable SnackBar', (tester) async {
      await tester.pumpWidget(buildApp());
      await tester.tap(find.text('Claim Receipt'));
      await tester.pump();

      expect(
        find.text('Please enter a claim code or scan a QR code.'),
        findsOneWidget,
      );
    });

    testWidgets('whitespace-only claim code shows actionable SnackBar',
        (tester) async {
      await tester.pumpWidget(buildApp());
      await tester.enterText(find.byType(TextField), '   \t  ');
      await tester.tap(find.text('Claim Receipt'));
      await tester.pump();

      expect(
        find.text('Please enter a claim code or scan a QR code.'),
        findsOneWidget,
      );
    });

    testWidgets('valid demo claim code opens matching bill without error',
        (tester) async {
      await tester.pumpWidget(buildApp());
      final sampleBill = state.bills.first;
      await tester.enterText(find.byType(TextField), sampleBill.displayNumber);
      await tester.tap(find.text('Claim Receipt'));
      await tester.pump();

      expect(
        find.text('Please enter a claim code or scan a QR code.'),
        findsNothing,
      );
      expect(state.selectedBill?.id, sampleBill.id);
    });

    testWidgets(
        'technical exception prefixes are stripped from error SnackBar',
        (tester) async {
      final errorState = _FakeClaimErrorAppState();
      addTearDown(errorState.dispose);

      for (final err in <Object>[
        Exception('Receipt already claimed'),
        StateError('Session expired'),
        const FormatException('Malformed code'),
      ]) {
        errorState.nextError = err;
        await tester.pumpWidget(
          MaterialApp(home: ScanBillScreen(state: errorState)),
        );
        await tester.enterText(find.byType(TextField), 'abc123');
        await tester.ensureVisible(find.text('Claim Receipt'));
        await tester.tap(find.text('Claim Receipt'));
        await tester.pumpAndSettle();

        expect(find.textContaining('Exception:'), findsNothing);
        expect(find.textContaining('StateError:'), findsNothing);
        expect(find.textContaining('FormatException:'), findsNothing);
        expect(find.textContaining('Could not claim receipt:'), findsOneWidget);
        ScaffoldMessenger.of(
          tester.element(find.byType(ScanBillScreen)),
        ).clearSnackBars();
        await tester.pumpAndSettle();
      }
    });
  });
}
