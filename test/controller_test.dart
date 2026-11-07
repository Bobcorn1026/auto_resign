import 'package:auto_resign/app_controller.dart';
import 'package:auto_resign/services/native_bridge.dart';
import 'package:auto_resign/services/profile_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/controller_fakes.dart';

void main() {
  late Harness h;

  tearDown(() => h.dispose());

  test(
    'on start, re-signs only installed apps that are about to expire',
    () async {
      h = await Harness.create(
        apps: [
          projectApp(
            '清醒IG',
            'com.satori.calmIg',
            expires: Harness.now.add(const Duration(days: 1)),
          ),
          projectApp(
            '勇者日課',
            'com.satori.habitQuest',
            expires: Harness.now.add(const Duration(days: 6)),
          ),
          projectApp('沒裝的', 'com.satori.notInstalled'),
        ],
      );
      h.devices.devices = [iphone];
      h.devices.installed[iphone.udid] = {
        'com.satori.calmIg',
        'com.satori.habitQuest',
      };

      await h.controller.init();
      await h.controller.whenIdle();

      expect(h.profiles.renewed, ['com.satori.calmIg']);
      expect(h.devices.installs.single.$1, iphone.udid);
      final calm = h.controller.apps.first;
      expect(
        calm.installs[iphone.udid]!.expiresAt,
        Harness.now.add(const Duration(days: 7)),
      );
      expect(h.controller.statusOf(calm).phase, AppPhase.ok);
      expect(h.native.notifications.single.$1, '續簽完成');

      // Saved to disk.
      final reloaded = await h.controller.store.load();
      expect(
        reloaded.apps.first.installs[iphone.udid]!.expiresAt,
        Harness.now.add(const Duration(days: 7)),
      );
    },
  );

  test('USB attach triggers the automatic check', () async {
    h = await Harness.create(apps: [projectApp('清醒IG', 'com.satori.calmIg')]);
    await h.controller.init();
    await h.controller.whenIdle();
    expect(h.profiles.renewed, isEmpty);

    h.devices.devices = [iphone];
    h.devices.installed[iphone.udid] = {'com.satori.calmIg'};
    h.native.usb.add(
      UsbEvent(attached: true, name: 'iPhone', serial: iphone.usbSerial),
    );
    // Let the event handler retry devicectl and queue the work.
    for (var i = 0; i < 10 && h.profiles.renewed.isEmpty; i++) {
      await Future<void>.delayed(Duration.zero);
      await h.controller.whenIdle();
    }

    expect(h.profiles.renewed, ['com.satori.calmIg']);
    expect(h.devices.installs, hasLength(1));
  });

  test('a provisioning failure is shown on the app and notified', () async {
    h = await Harness.create(apps: [projectApp('清醒IG', 'com.satori.calmIg')]);
    h.devices.devices = [iphone];
    h.devices.installed[iphone.udid] = {'com.satori.calmIg'};
    h.profiles.error = ProvisioningException('Xcode 的 Apple ID 登入失效');

    await h.controller.init();
    await h.controller.whenIdle();

    final status = h.controller.statusOf(h.controller.apps.first);
    expect(status.phase, AppPhase.error);
    expect(status.message, contains('登入失效'));
    expect(h.devices.installs, isEmpty);
    expect(h.native.notifications.single.$1, '續簽失敗');
  });

  test('without an Xcode account nothing is signed', () async {
    h = await Harness.create(
      apps: [projectApp('清醒IG', 'com.satori.calmIg')],
      signedIn: false,
    );
    h.devices.devices = [iphone];
    h.devices.installed[iphone.udid] = {'com.satori.calmIg'};

    await h.controller.init();
    await h.controller.whenIdle();

    expect(h.controller.setupProblem, contains('Accounts'));
    expect(h.profiles.renewed, isEmpty);
    expect(h.controller.log.last, contains('Accounts'));
  });

  test('resignAll re-signs installed apps even when not due', () async {
    h = await Harness.create(
      apps: [
        projectApp(
          '清醒IG',
          'com.satori.calmIg',
          expires: Harness.now.add(const Duration(days: 6)),
        ),
      ],
    );
    h.devices.devices = [iphone];
    h.devices.installed[iphone.udid] = {'com.satori.calmIg'};
    await h.controller.init();
    await h.controller.whenIdle();
    expect(h.profiles.renewed, isEmpty);

    await h.controller.resignAll();

    expect(h.profiles.renewed, ['com.satori.calmIg']);
  });

  test(
    'first run from /Applications turns on launch at login, only once',
    () async {
      h = await Harness.create(installedInApplications: true);
      await h.controller.init();
      await h.controller.whenIdle();
      expect(h.native.launchAtLogin, isTrue);
      expect(h.controller.launchAtLogin, isTrue);

      // The user turns it off; a later start must respect that.
      await h.controller.setLaunchAtLogin(false);
      final again = await Harness.create(
        installedInApplications: true,
        root: h.root,
      );
      await again.controller.init();
      await again.controller.whenIdle();
      expect(again.native.launchAtLogin, isFalse);
      again.controller.dispose();
    },
  );

  test(
    'a debug build outside /Applications leaves login items alone',
    () async {
      h = await Harness.create();
      await h.controller.init();
      await h.controller.whenIdle();
      expect(h.native.launchAtLogin, isFalse);
    },
  );

  test('menu bar "re-sign now" calls resignAll and notifies', () async {
    h = await Harness.create(
      apps: [
        projectApp(
          '清醒IG',
          'com.satori.calmIg',
          expires: Harness.now.add(const Duration(days: 6)),
        ),
      ],
    );
    h.devices.devices = [iphone];
    h.devices.installed[iphone.udid] = {'com.satori.calmIg'};
    await h.controller.init();
    await h.controller.whenIdle();

    h.native.resignNowCallback!();
    await h.controller.whenIdle();

    expect(h.profiles.renewed, ['com.satori.calmIg']);
    expect(h.native.notifications.single.$1, '續簽完成');
  });
}
