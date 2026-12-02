import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:parchipocket/core/state/app_state.dart';
import 'package:parchipocket/features/app_update/data/update_policy_repository.dart';
import 'package:parchipocket/features/app_update/domain/update_release.dart';
import 'package:parchipocket/shared/widgets/ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakePolicySource implements UpdatePolicySource {
  _FakePolicySource(this._handler);

  final Future<Map<String, Object?>?> Function() _handler;

  @override
  Future<Map<String, Object?>?> fetchPolicyMap() => _handler();
}

void main() {
  group('Pass 8: UpdatePolicy & Semver Validation', () {
    test('compareSemver handles major, minor, patch, and invalid versions', () {
      expect(compareSemver('0.1.5', '0.1.5'), 0);
      expect(compareSemver('0.1.5', '0.1.6'), lessThan(0));
      expect(compareSemver('0.2.0', '0.1.9'), greaterThan(0));
      expect(compareSemver('1.0.0', '0.9.9'), greaterThan(0));
      expect(() => compareSemver('0.1', '0.1.5'), throwsFormatException);
    });

    test(
      'UpdatePolicy.fromMap validates fields, semver order, and HTTPS URL',
      () {
        final valid = UpdatePolicy.fromMap(<String, Object?>{
          'latestVersion': '0.2.0',
          'minimumSupportedVersion': '0.1.5',
          'forceUpdate': false,
          'releaseNotes': 'Bug fixes',
          'releasePageUrl': 'https://github.com/rabit001/parchipocket/releases',
        });
        expect(valid.latestVersion, '0.2.0');
        expect(valid.minimumSupportedVersion, '0.1.5');
        expect(valid.forceUpdate, isFalse);

        expect(
          () => UpdatePolicy.fromMap(<String, Object?>{
            'latestVersion': '0.1.5',
            'minimumSupportedVersion': '0.2.0',
            'forceUpdate': true,
            'releaseNotes': 'Invalid order',
          }),
          throwsFormatException,
        );

        expect(
          () => UpdatePolicy.fromMap(<String, Object?>{
            'latestVersion': '0.2.0',
            'minimumSupportedVersion': '0.1.5',
            'forceUpdate': false,
            'releaseNotes': 'Insecure URL',
            'releasePageUrl': 'http://example.com/update.apk',
          }),
          throwsFormatException,
        );
      },
    );

    test('evaluates optional vs mandatory update correctly', () {
      const optionalPolicy = UpdatePolicy(
        latestVersion: '0.2.0',
        minimumSupportedVersion: '0.1.5',
        forceUpdate: false,
        releaseNotes: 'Optional',
      );
      expect(optionalPolicy.isUpdateAvailableFor('0.1.5'), isTrue);
      expect(optionalPolicy.isMandatoryFor('0.1.5'), isFalse);
      expect(optionalPolicy.isMandatoryFor('0.1.4'), isTrue);
      expect(optionalPolicy.isUpdateAvailableFor('0.2.0'), isFalse);

      const forcedPolicy = UpdatePolicy(
        latestVersion: '0.2.0',
        minimumSupportedVersion: '0.1.5',
        forceUpdate: true,
        releaseNotes: 'Forced',
      );
      expect(forcedPolicy.isMandatoryFor('0.1.5'), isTrue);
      expect(forcedPolicy.isMandatoryFor('0.2.0'), isFalse);
    });

    test(
      'UpdatePolicyRepository caches valid policy and falls back when offline',
      () async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final prefs = await SharedPreferences.getInstance();

        final onlineRepo = UpdatePolicyRepository(
          source: _FakePolicySource(
            () async => <String, Object?>{
              'latestVersion': '0.2.0',
              'minimumSupportedVersion': '0.1.5',
              'forceUpdate': false,
              'releaseNotes': 'Cached notes',
            },
          ),
          preferencesProvider: () async => prefs,
        );
        final fetched = await onlineRepo.fetchPolicy();
        expect(fetched?.latestVersion, '0.2.0');

        final offlineRepo = UpdatePolicyRepository(
          source: _FakePolicySource(
            () async => throw const SocketException('offline'),
          ),
          preferencesProvider: () async => prefs,
        );
        final cached = await offlineRepo.fetchPolicy();
        expect(cached?.latestVersion, '0.2.0');
        expect(cached?.releaseNotes, 'Cached notes');

        await prefs.clear();
        final coldOffline = await offlineRepo.fetchPolicy();
        expect(coldOffline, isNull);
      },
    );

    testWidgets(
      'AppBackNavigationHandler blocks system Back when blockBack is true and allows it when false',
      (tester) async {
        final state = AppState();
        addTearDown(state.dispose);
        state.go('settings');
        state.go('appUpdates');
        expect(state.canPopPage, isTrue);

        await tester.pumpWidget(
          MaterialApp(
            home: AppBackNavigationHandler(
              state: state,
              blockBack: true,
              child: const Scaffold(body: Text('Mandatory Update')),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final popScope = tester.widget<PopScope<Object?>>(
          find.byType(PopScope<Object?>),
        );
        expect(popScope.canPop, isFalse);
        popScope.onPopInvokedWithResult?.call(false, null);
        expect(state.page, 'appUpdates');

        await tester.pumpWidget(
          MaterialApp(
            home: AppBackNavigationHandler(
              state: state,
              blockBack: false,
              child: const Scaffold(body: Text('Optional Update')),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final optionalPopScope = tester.widget<PopScope<Object?>>(
          find.byType(PopScope<Object?>),
        );
        optionalPopScope.onPopInvokedWithResult?.call(false, null);
        expect(state.page, 'settings');
      },
    );
  });
}
