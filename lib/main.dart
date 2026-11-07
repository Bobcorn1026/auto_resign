import 'dart:io';

import 'package:flutter/material.dart';

import 'app_controller.dart';
import 'screens/home_screen.dart';
import 'services/device_service.dart';
import 'services/importer.dart';
import 'services/library_store.dart';
import 'services/native_bridge.dart';
import 'services/process_runner.dart';
import 'services/profile_service.dart';
import 'services/signer.dart';
import 'services/xcode_account.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final home = Platform.environment['HOME']!;
  final runner = SystemProcessRunner();
  final store = LibraryStore(LibraryStore.defaultRoot(home), runner);
  final controller = AppController(
    deviceService: DeviceService(runner),
    profileService: ProfileService(
      runner,
      profilesDir: ProfileService.defaultProfilesDir(home),
      stubProjectDir: store.stubDir,
      workDir: store.workDir,
    ),
    signer: Signer(runner),
    importer: Importer(runner, appsRoot: '$home/Developer/apps'),
    store: store,
    account: XcodeAccount(runner),
    native: ChannelNativeBridge(),
  );
  runApp(AutoResignApp(controller: controller));
  controller.init();
}

class AutoResignApp extends StatelessWidget {
  const AutoResignApp({super.key, required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    ThemeData theme(Brightness b) => ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal, brightness: b),
      visualDensity: VisualDensity.compact,
    );
    return MaterialApp(
      title: '自動續簽',
      debugShowCheckedModeBanner: false,
      theme: theme(Brightness.light),
      darkTheme: theme(Brightness.dark),
      home: HomeScreen(controller: controller),
    );
  }
}
