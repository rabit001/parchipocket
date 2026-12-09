import 'package:flutter_test/flutter_test.dart';
import 'package:parchipocket/features/account_deletion/data/account_deletion_service.dart';

void main() {
  group('ARCH-01: AccountDeletionService endpoint selection', () {
    test('selects Android emulator 10.0.2.2 endpoint when useEmulator is true', () {
      final url = AccountDeletionService.resolveEndpointUrl(
        useEmulator: true,
        isAndroid: true,
      );
      expect(
        url,
        'http://10.0.2.2:5001/demo-parchipocket-phase4/us-central1/deleteUserAccount',
      );
    });

    test('selects 127.0.0.1 emulator endpoint on non-Android when useEmulator is true', () {
      final url = AccountDeletionService.resolveEndpointUrl(
        useEmulator: true,
        isAndroid: false,
      );
      expect(
        url,
        'http://127.0.0.1:5001/demo-parchipocket-phase4/us-central1/deleteUserAccount',
      );
    });

    test('selects production endpoint when useEmulator is false and no overrides', () {
      final url = AccountDeletionService.resolveEndpointUrl(
        useEmulator: false,
        isAndroid: true,
      );
      expect(
        url,
        'https://us-central1-parchipocket.cloudfunctions.net/deleteUserAccount',
      );
    });

    test('prefers customFunctionsUrl over envFunctionsUrl in production mode', () {
      final url = AccountDeletionService.resolveEndpointUrl(
        customFunctionsUrl: 'https://custom.example.com/deleteUserAccount',
        envFunctionsUrl: 'https://env.example.com/deleteUserAccount',
        useEmulator: false,
        isAndroid: true,
      );
      expect(url, 'https://custom.example.com/deleteUserAccount');
    });

    test('allows local emulator host overrides when useEmulator is true', () {
      final url = AccountDeletionService.resolveEndpointUrl(
        customFunctionsUrl: 'http://10.0.2.2:5001/custom/deleteUserAccount',
        useEmulator: true,
        isAndroid: true,
      );
      expect(url, 'http://10.0.2.2:5001/custom/deleteUserAccount');
    });

    test('rejects production customFunctionsUrl when useEmulator is true', () {
      expect(
        () => AccountDeletionService.resolveEndpointUrl(
          customFunctionsUrl:
              'https://us-central1-parchipocket.cloudfunctions.net/deleteUserAccount',
          useEmulator: true,
          isAndroid: true,
        ),
        throwsStateError,
      );
    });

    test('rejects production envFunctionsUrl when useEmulator is true', () {
      expect(
        () => AccountDeletionService.resolveEndpointUrl(
          envFunctionsUrl:
              'https://us-central1-parchipocket.cloudfunctions.net/deleteUserAccount',
          useEmulator: true,
          isAndroid: false,
        ),
        throwsStateError,
      );
    });
  });
}
