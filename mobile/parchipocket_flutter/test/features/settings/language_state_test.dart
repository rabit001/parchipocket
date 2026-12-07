import 'package:flutter_test/flutter_test.dart';
import 'package:parchipocket/core/state/app_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('UX-01: Language state consistency', () {
    test('initial language defaults to English when no preference is stored',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final state = AppState(prefs: prefs);

      expect(state.localeCode, 'en');
      expect(state.language, 'English');
      expect(state.hasSelectedLanguage, isFalse);

      state.dispose();
    });

    test('setLocale updates both localeCode and language label', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final state = AppState(prefs: prefs);

      var notifications = 0;
      state.addListener(() => notifications++);

      state.setLocale('hi');
      expect(state.localeCode, 'hi');
      expect(state.language, 'Hindi');
      expect(state.hasSelectedLanguage, isTrue);
      expect(notifications, 1);

      state.setLocale('en');
      expect(state.localeCode, 'en');
      expect(state.language, 'English');
      expect(notifications, 2);

      state.dispose();
    });

    test('persisted Hindi locale restores both localeCode and language label',
        () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'app_locale_code': 'hi',
        'app_locale_selected': true,
      });
      final prefs = await SharedPreferences.getInstance();
      final state = AppState(prefs: prefs);

      expect(state.localeCode, 'hi');
      expect(state.language, 'Hindi');
      expect(state.hasSelectedLanguage, isTrue);

      state.dispose();
    });

    test('invalid stored locale falls back to English', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'app_locale_code': 'fr',
      });
      final prefs = await SharedPreferences.getInstance();
      final state = AppState(prefs: prefs);

      expect(state.localeCode, 'en');
      expect(state.language, 'English');

      state.dispose();
    });
  });
}
