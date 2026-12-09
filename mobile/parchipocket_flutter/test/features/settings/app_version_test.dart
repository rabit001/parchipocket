import 'package:flutter_test/flutter_test.dart';
import 'package:parchipocket/features/settings/presentation/common_screens.dart';

void main() {
  test('kAppVersion uses APP_VERSION dart-define or defaults to 0.1.6+6', () {
    const expected = String.fromEnvironment(
      'APP_VERSION',
      defaultValue: '0.1.6+6',
    );
    expect(kAppVersion, expected);
    expect(kAppVersion, isNotEmpty);
  });
}
