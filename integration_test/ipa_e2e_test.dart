// Manual end-to-end check against the real iPhone and Xcode account.
// Run: flutter test integration_test/ipa_e2e_test.dart --dart-define=IPA=<path> --dart-define=UDID=<udid>
// Not under test/ so flutter_check.sh never runs it (it uses the real phone).
import 'dart:io';

import 'package:auto_resign/app_controller.dart';
import 'package:auto_resign/services/device_service.dart';
import 'package:auto_resign/services/importer.dart';
import 'package:auto_resign/services/library_store.dart';
import 'package:auto_resign/services/process_runner.dart';
import 'package:auto_resign/services/profile_service.dart';
import 'package:auto_resign/services/signer.dart';
import 'package:auto_resign/services/xcode_account.dart';
import 'package:flutter_test/flutter_test.dart';

import '../test/support/fakes.dart';

void main() {
  test('import an .ipa, sign it, install it on the device', () async {
    const ipa = String.fromEnvironment('IPA');
    const udid = String.fromEnvironment('UDID');
    final home = Platform.environment['HOME']!;
    final runner = SystemProcessRunner();
    final root = await Directory.systemTemp.createTemp('auto_resign_e2e');
    final store = LibraryStore(root.path, runner);
    await runner.check('/usr/bin/ditto', ['assets/stub', store.stubDir]);
    final native = FakeNativeBridge();
    final c = AppController(
      deviceService: DeviceService(runner),
      profileService: ProfileService(
        runner,
        profilesDir: ProfileService.defaultProfilesDir(home),
        stubProjectDir: store.stubDir,
        workDir: store.workDir,
      ),
      signer: Signer(runner),
      importer: Importer(runner, appsRoot: root.path),
      store: store,
      account: XcodeAccount(runner),
      native: native,
    );
    await c.init();
    await c.whenIdle();
    await c.addIpa(ipa);
    await c.whenIdle();
    // ignore: avoid_print
    print(c.log.join("\n"));
    final app = c.apps.single;
    expect(app.bundleId, endsWith('.${c.team!.id}'));
    expect(c.statusOf(app).phase, AppPhase.ok);
    final installed = await DeviceService(runner).installedBundleIds(udid);
    expect(installed, contains(app.bundleId));
    await root.delete(recursive: true);
  }, timeout: const Timeout(Duration(minutes: 5)));
}
