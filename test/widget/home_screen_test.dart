import 'package:auto_resign/app_controller.dart';
import 'package:auto_resign/main.dart';
import 'package:auto_resign/services/xcode_account.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/controller_fakes.dart';

void main() {
  late Harness h;

  Future<void> pumpHome(WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(AutoResignApp(controller: h.controller));
  }

  Future<void> setUpController({
    bool withApp = false,
    bool withDevice = false,
    bool signedIn = true,
  }) async {
    h = await Harness.create(
      apps: [
        if (withApp)
          projectApp(
            '清醒IG',
            'com.satori.calmIg',
            expires: Harness.now.add(const Duration(days: 1, hours: 3)),
          ),
      ],
    );
    final c = h.controller;
    c.data = await c.store.load();
    c.allDevices = [if (withDevice) iphone];
    c.team = signedIn
        ? const Team(id: 'TEAM123', name: 'Test', isFree: true)
        : null;
    c.identity = SigningIdentity(sha1: 'A' * 40, name: 'dev');
    c.initialized = true;
  }

  testWidgets('empty state explains what to do', (tester) async {
    await tester.runAsync(() => setUpController());
    await pumpHome(tester);

    expect(find.textContaining('沒有接著的 iPhone'), findsOneWidget);
    expect(find.textContaining('還沒有 app'), findsOneWidget);
    expect(find.text('加入 app'), findsOneWidget);
    await tester.runAsync(h.dispose);
  });

  testWidgets('shows device, app, remaining time, and error status', (
    tester,
  ) async {
    await tester.runAsync(
      () => setUpController(withApp: true, withDevice: true),
    );
    final app = h.controller.apps.first;
    h.controller.statuses[app.id] = const AppStatus(
      AppPhase.error,
      '安裝到裝置失敗（看 log）',
    );
    await pumpHome(tester);

    expect(find.textContaining('Test iPhone'), findsWidgets);
    expect(find.text('清醒IG'), findsOneWidget);
    expect(find.textContaining('剩 1 天'), findsOneWidget);
    expect(find.text('安裝到裝置失敗（看 log）'), findsOneWidget);
    await tester.runAsync(h.dispose);
  });

  testWidgets('warns when Xcode has no Apple ID', (tester) async {
    await tester.runAsync(() => setUpController(signedIn: false));
    await pumpHome(tester);

    expect(find.textContaining('Xcode 還沒登入 Apple ID'), findsOneWidget);
    expect(find.text('重新檢查'), findsOneWidget);
    await tester.runAsync(h.dispose);
  });
}
