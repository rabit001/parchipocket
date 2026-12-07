import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:parchipocket/core/state/app_state.dart';
import 'package:parchipocket/features/customer/presentation/customer_screens.dart';

class _FakeScannerAppState extends AppState {
  final List<String> claimedCodes = <String>[];
  Completer<ClaimedReceipt>? pendingClaim;
  Object? nextError;
  ClaimedReceipt? nextReceipt;

  @override
  bool get isDemoMode => false;

  @override
  bool get isAuthenticated => true;

  @override
  Future<ClaimedReceipt> claimReceipt(String code) async {
    claimedCodes.add(code);
    if (pendingClaim != null) {
      return pendingClaim!.future;
    }
    if (nextError != null) throw nextError!;
    return nextReceipt!;
  }

  @override
  void openClaimedReceipt(ClaimedReceipt receipt) {}
}

ClaimedReceipt _sampleReceipt(AppState state, String id) => ClaimedReceipt(
  ownerUid: 'u1',
  sourceBillId: id,
  claimedAt: DateTime.utc(2026, 12, 7),
  bill: state.bills.first,
);

void main() {
  group('UX-03: Scanner failure recovery', () {
    late _FakeScannerAppState state;

    setUp(() {
      state = _FakeScannerAppState();
    });

    tearDown(() {
      state.dispose();
    });

    testWidgets(
      'failed claim resets _scanHandled so subsequent valid scan succeeds',
      (tester) async {
        await tester.pumpWidget(MaterialApp(home: ScanBillScreen(state: state)));
        final scanner = tester.widget<MobileScanner>(find.byType(MobileScanner));

        state.nextError = Exception('Invalid code');
        scanner.onDetect?.call(
          const BarcodeCapture(barcodes: <Barcode>[Barcode(rawValue: 'BAD-1')]),
        );
        await tester.pumpAndSettle();

        expect(state.claimedCodes, <String>['bad-1']);

        state.nextError = null;
        state.nextReceipt = _sampleReceipt(state, 'r-2');
        scanner.onDetect?.call(
          const BarcodeCapture(barcodes: <Barcode>[Barcode(rawValue: 'GOOD-2')]),
        );
        await tester.pumpAndSettle();

        expect(state.claimedCodes, <String>['bad-1', 'good-2']);
      },
    );

    testWidgets(
      'null barcode capture does not lock scanner for subsequent valid scan',
      (tester) async {
        await tester.pumpWidget(MaterialApp(home: ScanBillScreen(state: state)));
        final scanner = tester.widget<MobileScanner>(find.byType(MobileScanner));

        scanner.onDetect?.call(
          const BarcodeCapture(barcodes: <Barcode>[Barcode(rawValue: null)]),
        );
        await tester.pump();
        expect(state.claimedCodes, isEmpty);

        state.nextReceipt = _sampleReceipt(state, 'r-3');
        scanner.onDetect?.call(
          const BarcodeCapture(barcodes: <Barcode>[Barcode(rawValue: 'VALID-3')]),
        );
        await tester.pumpAndSettle();

        expect(state.claimedCodes, <String>['valid-3']);
      },
    );

    testWidgets(
      'duplicate onDetect while claim is in-flight is ignored',
      (tester) async {
        await tester.pumpWidget(MaterialApp(home: ScanBillScreen(state: state)));
        final scanner = tester.widget<MobileScanner>(find.byType(MobileScanner));

        final completer = Completer<ClaimedReceipt>();
        state.pendingClaim = completer;

        scanner.onDetect?.call(
          const BarcodeCapture(barcodes: <Barcode>[Barcode(rawValue: 'FIRST')]),
        );
        scanner.onDetect?.call(
          const BarcodeCapture(barcodes: <Barcode>[Barcode(rawValue: 'SECOND')]),
        );
        await tester.pump();

        expect(state.claimedCodes, <String>['first']);

        completer.complete(_sampleReceipt(state, 'r-4'));
        await tester.pumpAndSettle();
      },
    );
  });
}
