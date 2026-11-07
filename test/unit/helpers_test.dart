import 'package:auto_resign/app_controller.dart';
import 'package:auto_resign/services/process_runner.dart';
import 'package:auto_resign/services/profile_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('sideloadBundleId', () {
    test('appends team id', () {
      expect(sideloadBundleId('com.foo.Bar', 'TEAM'), 'com.foo.Bar.TEAM');
    });
    test('is idempotent', () {
      final once = sideloadBundleId('com.foo.Bar', 'TEAM');
      expect(sideloadBundleId(once, 'TEAM'), once);
    });
  });

  test('slug', () {
    expect(slug('com.foo.Bar.TEAM'), 'com_foo_bar_team');
  });

  group('explainError', () {
    test('ProvisioningException uses its message', () {
      expect(explainError(ProvisioningException('壞了', 'details')), '壞了');
    });
    test('developer mode', () {
      final e = CommandException(
        'xcrun devicectl x',
        const ProcResult(1, 'Developer Mode is disabled', ''),
      );
      expect(explainError(e), contains('開發者模式'));
    });
    test('devicectl unknown output', () {
      final e = CommandException(
        'xcrun devicectl device install app',
        const ProcResult(1, 'something odd', ''),
      );
      expect(explainError(e), contains('安裝'));
    });
  });
}
