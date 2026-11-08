import 'dart:io';

import 'package:auto_resign/app_controller.dart';
import 'package:auto_resign/models/device.dart';
import 'package:auto_resign/models/library_app.dart';
import 'package:auto_resign/services/device_service.dart';
import 'package:auto_resign/services/importer.dart';
import 'package:auto_resign/services/library_store.dart';
import 'package:auto_resign/services/profile_service.dart';
import 'package:auto_resign/services/signer.dart';
import 'package:auto_resign/services/xcode_account.dart';

import 'fakes.dart';

class FakeDeviceService extends DeviceService {
  FakeDeviceService() : super(FakeProcessRunner());

  List<Device> devices = [];
  Map<String, Set<String>> installed = {};
  final List<(String, String)> installs = [];

  @override
  Future<List<Device>> listDevices() async => devices;

  @override
  Future<Set<String>> installedBundleIds(String udid) async =>
      installed[udid] ?? {};

  @override
  Future<void> install(String udid, String appPath) async =>
      installs.add((udid, appPath));
}

class FakeProfileService extends ProfileService {
  FakeProfileService(this.expires)
    : super(
        FakeProcessRunner(),
        profilesDir: '',
        stubProjectDir: '',
        workDir: '',
      );

  DateTime expires;
  Exception? error;
  final List<String> renewed = [];

  @override
  Future<ProvisioningProfile> renew({
    required String bundleId,
    required String teamId,
    required String udid,
  }) async {
    if (error != null) throw error!;
    renewed.add(bundleId);
    return ProvisioningProfile(
      path: '/tmp/fake.mobileprovision',
      name: 'fake',
      appId: '$teamId.$bundleId',
      teamId: teamId,
      createdAt: expires.subtract(const Duration(days: 7)),
      expiresAt: expires,
      devices: [udid],
    );
  }
}

class FakeSigner extends Signer {
  FakeSigner() : super(FakeProcessRunner());

  @override
  Future<List<String>> bundleIdsToProvision({
    required String sourceApp,
    required String bundleId,
    required bool keepExtensions,
  }) async => [bundleId];

  @override
  Future<String> sign({
    required String sourceApp,
    required String outDir,
    required String identitySha1,
    required String bundleId,
    required Map<String, ProvisioningProfile> profiles,
    bool keepExtensions = true,
  }) async => '$outDir/Runner.app';
}

class FakeAccount extends XcodeAccount {
  FakeAccount({this.signedIn = true}) : super(FakeProcessRunner());

  bool signedIn;

  @override
  Future<Team?> readTeam() async => signedIn
      ? const Team(id: 'TEAM123', name: 'Test (Personal Team)', isFree: true)
      : null;

  @override
  Future<SigningIdentity?> readIdentity() async => const SigningIdentity(
    sha1: 'ABCDEF0123456789ABCDEF0123456789ABCDEF01',
    name: 'Apple Development: test',
  );
}

const iphone = Device(
  udid: '00008101-000A1B2C3D4E5F60',
  name: 'Test iPhone',
  model: 'iPhone 12 Pro',
  connected: true,
  transport: 'wired',
  developerModeEnabled: true,
);

LibraryApp projectApp(String name, String bundleId, {DateTime? expires}) =>
    LibraryApp(
      id: slug(bundleId),
      name: name,
      source: AppSource.project,
      originalBundleId: bundleId,
      bundleId: bundleId,
      appFolderName: 'Runner.app',
      projectPath: '/tmp/$name',
      installs: {
        if (expires != null)
          iphone.udid: InstallRecord(
            signedAt: expires.subtract(const Duration(days: 7)),
            expiresAt: expires,
          ),
      },
    );

/// An [AppController] wired to fakes and a temp library folder.
class Harness {
  Harness._(this.controller, this.root);

  final AppController controller;
  final Directory root;
  late final FakeDeviceService devices =
      controller.deviceService as FakeDeviceService;
  late final FakeProfileService profiles =
      controller.profileService as FakeProfileService;
  late final FakeNativeBridge native = controller.native as FakeNativeBridge;

  static final now = DateTime(2026, 11, 8, 12);

  static Future<Harness> create({
    List<LibraryApp> apps = const [],
    bool signedIn = true,
    bool installedInApplications = false,
    Directory? root,
  }) async {
    final runner = FakeProcessRunner();
    final reuse = root != null;
    root ??= await Directory.systemTemp.createTemp('auto_resign_test');
    final store = LibraryStore(root.path, runner);
    if (!reuse) await store.save(LibraryData(apps: [...apps]));
    final controller = AppController(
      deviceService: FakeDeviceService(),
      profileService: FakeProfileService(now.add(const Duration(days: 7))),
      signer: FakeSigner(),
      importer: Importer(runner, appsRoot: root.path),
      store: store,
      account: FakeAccount(signedIn: signedIn),
      native: FakeNativeBridge(),
      clock: () => now,
      attachDelay: Duration.zero,
      attachRetries: 3,
      isInstalledApp: () => installedInApplications,
    );
    return Harness._(controller, root);
  }

  Future<void> dispose() async {
    // Let queued work and log appends finish before deleting their folder.
    await controller.whenIdle();
    controller.dispose();
    await root.delete(recursive: true);
  }
}
