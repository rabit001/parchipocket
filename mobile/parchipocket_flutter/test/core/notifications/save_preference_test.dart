import 'package:flutter_test/flutter_test.dart';
import 'package:parchipocket/core/notifications/notification_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('ARCH-03: NotificationService.savePreference error propagation', () {
    late NotificationService service;

    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      service = NotificationService();
    });

    tearDown(() async {
      await service.dispose();
    });

    test('saves locally and to cloud on success', () async {
      var cloudWritten = false;
      service.writePreferenceOverrideForTest = (uid, cat, enabled) async {
        cloudWritten = true;
      };

      await service.savePreference(
        NotificationCategory.paymentReminders,
        false,
        uid: 'user-a',
      );

      final prefs = await service.loadPreferences();
      expect(cloudWritten, isTrue);
      expect(prefs.paymentReminders, isFalse);
    });

    test('rethrows cloud failure without updating SharedPreferences', () async {
      service.writePreferenceOverrideForTest = (_, __, ___) async {
        throw Exception('permission-denied');
      };

      await expectLater(
        service.savePreference(
          NotificationCategory.paymentReminders,
          false,
          uid: 'user-a',
        ),
        throwsException,
      );

      final prefs = await service.loadPreferences();
      expect(prefs.paymentReminders, isTrue);
    });

    test('saves locally when uid is null (demo/signed-out)', () async {
      await service.savePreference(
        NotificationCategory.budgetAlerts,
        false,
      );

      final prefs = await service.loadPreferences();
      expect(prefs.budgetAlerts, isFalse);
    });
  });
}
