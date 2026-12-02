import 'package:flutter_test/flutter_test.dart';
import 'package:parchipocket/main.dart';

void main() {
  group('Firebase Emulator Configuration Isolation', () {
    test(
      'enables emulator only when both debugMode and flagEnabled are true',
      () {
        expect(
          shouldUseFirebaseEmulator(debugMode: true, flagEnabled: true),
          isTrue,
        );
        expect(
          shouldUseFirebaseEmulator(debugMode: true, flagEnabled: false),
          isFalse,
        );
        expect(
          shouldUseFirebaseEmulator(debugMode: false, flagEnabled: true),
          isFalse,
        );
        expect(
          shouldUseFirebaseEmulator(debugMode: false, flagEnabled: false),
          isFalse,
        );
      },
    );
  });
}
