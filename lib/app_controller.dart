import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'models/device.dart';
import 'models/library_app.dart';
import 'services/device_service.dart';
import 'services/importer.dart';
import 'services/library_store.dart';
import 'services/native_bridge.dart';
import 'services/process_runner.dart';
import 'services/profile_service.dart';
import 'services/signer.dart';
import 'services/xcode_account.dart';

enum AppPhase { idle, working, ok, error }

class AppStatus {
  const AppStatus(this.phase, [this.message = '']);

  final AppPhase phase;
  final String message;
}

/// Everything the UI shows, and the re-sign workflow.
///
/// Work runs one task at a time through [_enqueue], so a USB event, the menu
/// bar and the window can't start overlapping xcodebuild/codesign runs.
class AppController extends ChangeNotifier {
  AppController({
    required this.deviceService,
    required this.profileService,
    required this.signer,
    required this.importer,
    required this.store,
    required this.account,
    required this.native,
    DateTime Function()? clock,
    this.attachDelay = const Duration(seconds: 3),
    this.attachRetries = 10,
    bool Function()? isInstalledApp,
  }) : now = clock ?? DateTime.now,
       isInstalledApp =
           isInstalledApp ??
           (() => Platform.resolvedExecutable.startsWith('/Applications/'));

  final DeviceService deviceService;
  final ProfileService profileService;
  final Signer signer;
  final Importer importer;
  final LibraryStore store;
  final XcodeAccount account;
  final NativeBridge native;
  final DateTime Function() now;
  final Duration attachDelay;
  final int attachRetries;

  /// True when running the copy installed in /Applications (not a dev build).
  final bool Function() isInstalledApp;

  LibraryData data = LibraryData();
  List<Device> allDevices = const [];
  final Map<String, AppStatus> statuses = {};
  final List<String> log = [];
  Team? team;
  SigningIdentity? identity;
  bool launchAtLogin = false;
  bool initialized = false;

  /// What is running right now (null when idle).
  String? activity;
  int _pending = 0;
  Future<void> _queue = Future.value();
  final Set<String> _autoQueued = {};
  StreamSubscription<UsbEvent>? _usbSub;
  Future<void> _logWrite = Future.value();

  List<LibraryApp> get apps => data.apps;
  bool get busy => _pending > 0;
  List<Device> get connectedDevices => [
    for (final d in allDevices)
      if (d.connected) d,
  ];

  /// Why signing can't work at all, or null when Xcode is set up.
  String? get setupProblem {
    if (team == null) {
      return 'Xcode 還沒登入 Apple ID：打開 Xcode → Settings → Accounts 登入';
    }
    if (identity == null) {
      return '找不到 Apple Development 憑證：用 Xcode 把任何 iOS app 裝到手機一次就會建立';
    }
    return null;
  }

  AppStatus statusOf(LibraryApp app) =>
      statuses[app.id] ?? const AppStatus(AppPhase.idle);

  /// Completes once every queued task (including ones queued meanwhile) ran.
  @visibleForTesting
  Future<void> whenIdle() async {
    while (true) {
      final current = _queue;
      final log = _logWrite;
      await current;
      await log;
      if (identical(current, _queue) && identical(log, _logWrite)) return;
    }
  }

  Future<void> init() async {
    data = await store.load();
    await native.writeStubProject(store.stubDir);
    await reloadAccount();
    try {
      launchAtLogin = await native.getLaunchAtLogin();
    } on Exception catch (e) {
      _log('讀不到「登入時啟動」狀態：$e');
    }
    // Staying resident is the point of the app, so the installed copy turns
    // launch-at-login on the first time; later the user's choice sticks.
    if (!data.launchAtLoginInitialized && isInstalledApp()) {
      await setLaunchAtLogin(true);
      data.launchAtLoginInitialized = true;
      await store.save(data);
    }
    native.onResignNow = () => resignAll(notifyResult: true);
    _usbSub = native.usbEvents.listen(_onUsb);
    initialized = true;
    notifyListeners();
    await refreshDevices();
    for (final d in connectedDevices) {
      _scheduleAuto(d);
    }
  }

  @override
  void dispose() {
    _usbSub?.cancel();
    super.dispose();
  }

  Future<void> reloadAccount() async {
    team = await account.readTeam();
    identity = await account.readIdentity();
    notifyListeners();
  }

  Future<void> refreshDevices() async {
    try {
      allDevices = await deviceService.listDevices();
    } on Exception catch (e) {
      _log('讀取裝置失敗：$e');
    }
    notifyListeners();
  }

  // MARK: - Triggers

  Future<void> _onUsb(UsbEvent event) async {
    if (!event.attached) {
      _log('${event.name} 已拔除');
      await refreshDevices();
      return;
    }
    _log('偵測到 ${event.name} 接上');
    // CoreDevice needs a moment (and the user may need to tap "Trust").
    for (var i = 0; i < attachRetries; i++) {
      await Future<void>.delayed(attachDelay);
      await refreshDevices();
      final match = connectedDevices.where(
        (d) => d.usbSerial.toUpperCase() == event.serial.toUpperCase(),
      );
      if (match.isNotEmpty) {
        _scheduleAuto(match.first);
        return;
      }
    }
    _log('${event.name} 接上了但 Xcode 看不到它：請解鎖手機並按「信任這台電腦」');
  }

  void _scheduleAuto(Device device) {
    if (!_autoQueued.add(device.udid)) return;
    _enqueue('檢查 ${device.name}', () async {
      try {
        await _autoResign(device);
      } finally {
        _autoQueued.remove(device.udid);
      }
    });
  }

  /// Re-signs apps installed on [device] whose signature is about to expire.
  Future<void> _autoResign(Device device) async {
    final problem = setupProblem;
    if (problem != null) {
      _log(problem);
      return;
    }
    final installed = await deviceService.installedBundleIds(device.udid);
    final due = [
      for (final app in apps)
        if (installed.contains(app.bundleId) &&
            needsResign(
              app,
              device.udid,
              now(),
              threshold: Duration(days: data.thresholdDays),
            ))
          app,
    ];
    if (due.isEmpty) {
      _log('${device.name}：沒有快到期的 app');
      return;
    }
    await _resignBatch(due, device, notifyResult: true);
  }

  /// Re-signs every library app installed on each connected device, whether
  /// or not it is about to expire.
  Future<void> resignAll({bool notifyResult = false}) {
    return _enqueue('全部續簽', () async {
      final problem = setupProblem;
      if (problem != null) {
        _log(problem);
        if (notifyResult) await native.notify('無法續簽', problem);
        return;
      }
      await refreshDevices();
      if (connectedDevices.isEmpty) {
        _log('沒有接著的裝置');
        if (notifyResult) await native.notify('無法續簽', '沒有接著的 iPhone / iPad');
        return;
      }
      for (final device in connectedDevices) {
        final installed = await deviceService.installedBundleIds(device.udid);
        final targets = [
          for (final app in apps)
            if (installed.contains(app.bundleId)) app,
        ];
        await _resignBatch(targets, device, notifyResult: notifyResult);
      }
    });
  }

  /// Signs and installs [app] on [device] now (also for a first install).
  Future<void> resignOne(LibraryApp app, Device device) =>
      _enqueue('${app.name} → ${device.name}', () => _resignOne(app, device));

  Future<void> _resignBatch(
    List<LibraryApp> targets,
    Device device, {
    required bool notifyResult,
  }) async {
    final done = <String>[];
    final failed = <String>[];
    for (final app in targets) {
      (await _resignOne(app, device) ? done : failed).add(app.name);
    }
    if (!notifyResult || targets.isEmpty) return;
    if (failed.isEmpty) {
      await native.notify(
        '續簽完成',
        '${device.name}：${done.join('、')}（下次到期 ${_nextExpiryText(device)}）',
      );
    } else {
      await native.notify(
        '續簽失敗',
        '${device.name}：${failed.join('、')} 失敗，打開自動續簽看原因',
      );
    }
  }

  // MARK: - The actual work

  Future<bool> _resignOne(LibraryApp app, Device device) async {
    final problem = setupProblem;
    if (problem != null) {
      _setStatus(app, AppPhase.error, problem);
      return false;
    }
    final workDir = '${store.workDir}/sign/${app.id}';
    try {
      final source = store.storedAppPath(app);
      final keepExtensions =
          app.source == AppSource.project || app.keepExtensions;
      _setStatus(app, AppPhase.working, '向 Apple 取得新的描述檔…');
      final ids = await signer.bundleIdsToProvision(
        sourceApp: source,
        bundleId: app.bundleId,
        keepExtensions: keepExtensions,
      );
      final profiles = {
        for (final id in ids)
          id: await profileService.renew(
            bundleId: id,
            teamId: team!.id,
            udid: device.udid,
          ),
      };
      _setStatus(app, AppPhase.working, '簽名中…');
      final signed = await signer.sign(
        sourceApp: source,
        outDir: workDir,
        identitySha1: identity!.sha1,
        bundleId: app.bundleId,
        profiles: profiles,
        keepExtensions: keepExtensions,
      );
      _setStatus(app, AppPhase.working, '安裝到 ${device.name}…');
      await deviceService.install(device.udid, signed);
      final expires = profiles.values
          .map((p) => p.expiresAt)
          .reduce((a, b) => a.isBefore(b) ? a : b);
      app.installs[device.udid] = InstallRecord(
        signedAt: now(),
        expiresAt: expires,
      );
      await store.save(data);
      _setStatus(app, AppPhase.ok, '已續簽，${formatDate(expires)} 到期');
      _log('✓ ${app.name} → ${device.name}，${formatDate(expires)} 到期');
      return true;
    } catch (e) {
      final message = explainError(e);
      _setStatus(app, AppPhase.error, message);
      _log('✗ ${app.name} → ${device.name}：$message');
      if (e is CommandException) _log(e.result.tail());
      if (e is ProvisioningException && e.details.isNotEmpty) _log(e.details);
      return false;
    } finally {
      final dir = Directory(workDir);
      if (await dir.exists()) await dir.delete(recursive: true);
    }
  }

  // MARK: - Library

  Future<List<ProjectInfo>> listProjects() => importer.listProjects();

  /// Builds the project from source, adds it, and installs it on connected
  /// devices.
  Future<void> addProject(ProjectInfo project) =>
      _enqueue('加入 ${project.name}', () async {
        if (apps.any((a) => a.bundleId == project.bundleId)) {
          _log('${project.name} 已經在清單裡');
          return;
        }
        activity = '建置 ${project.name}（flutter build ios，約 1–3 分鐘）';
        notifyListeners();
        final built = await importer.buildProject(project.path);
        final app = LibraryApp(
          id: slug(project.bundleId),
          name: project.name,
          source: AppSource.project,
          originalBundleId: project.bundleId,
          bundleId: project.bundleId,
          appFolderName: built.split('/').last,
          projectPath: project.path,
        );
        await store.storeApp(app.id, built);
        data.apps.add(app);
        await store.save(data);
        _log('已加入 ${app.name}');
        notifyListeners();
        for (final device in connectedDevices) {
          await _resignOne(app, device);
        }
      });

  /// Adds an `.ipa` under a new bundle id (`<original>.<TEAMID>`) and
  /// installs it on connected devices.
  Future<void> addIpa(String ipaPath, {bool keepExtensions = false}) =>
      _enqueue('加入 ${ipaPath.split('/').last}', () async {
        final problem = setupProblem;
        if (problem != null) {
          _log(problem);
          return;
        }
        final tmp = '${store.workDir}/ipa_${now().millisecondsSinceEpoch}';
        try {
          final unpacked = await importer.unpackIpa(ipaPath, tmp);
          if (await signer.isEncrypted(unpacked.appPath)) {
            _log('${unpacked.name} 是 App Store 加密版，無法重新簽名（需要解密過的 .ipa）');
            return;
          }
          final bundleId = sideloadBundleId(unpacked.bundleId, team!.id);
          if (apps.any((a) => a.bundleId == bundleId)) {
            _log('${unpacked.name} 已經在清單裡');
            return;
          }
          final app = LibraryApp(
            id: slug(bundleId),
            name: unpacked.name,
            source: AppSource.ipa,
            originalBundleId: unpacked.bundleId,
            bundleId: bundleId,
            appFolderName: unpacked.appPath.split('/').last,
            keepExtensions: keepExtensions,
          );
          await store.storeApp(app.id, unpacked.appPath);
          data.apps.add(app);
          await store.save(data);
          _log('已加入 ${app.name}（$bundleId）');
          notifyListeners();
          for (final device in connectedDevices) {
            await _resignOne(app, device);
          }
        } finally {
          final dir = Directory(tmp);
          if (await dir.exists()) await dir.delete(recursive: true);
        }
      });

  /// Rebuilds a project app from its current source and reinstalls it.
  Future<void> rebuild(LibraryApp app) => _enqueue('更新 ${app.name}', () async {
    final path = app.projectPath;
    if (path == null) return;
    activity = '建置 ${app.name}（flutter build ios，約 1–3 分鐘）';
    _setStatus(app, AppPhase.working, '從原始碼建置中…');
    try {
      final built = await importer.buildProject(path);
      await store.storeApp(app.id, built);
    } catch (e) {
      _setStatus(app, AppPhase.error, '建置失敗：${explainError(e)}');
      if (e is CommandException) _log(e.result.tail());
      return;
    }
    _log('已重新建置 ${app.name}');
    for (final device in connectedDevices) {
      await _resignOne(app, device);
    }
  });

  /// Removes [app] from the library (it stays on the devices until it expires).
  Future<void> remove(LibraryApp app) => _enqueue('移除 ${app.name}', () async {
    data.apps.removeWhere((a) => a.id == app.id);
    statuses.remove(app.id);
    await store.removeApp(app.id);
    await store.save(data);
    _log('已從清單移除 ${app.name}');
  });

  Future<void> setThresholdDays(int days) async {
    data.thresholdDays = days;
    await store.save(data);
    notifyListeners();
  }

  Future<void> setLaunchAtLogin(bool enabled) async {
    try {
      launchAtLogin = await native.setLaunchAtLogin(enabled);
      if (enabled && !launchAtLogin) {
        _log('請到 系統設定 → 一般 → 登入項目，允許「自動續簽」在背景執行');
      } else {
        _log(launchAtLogin ? '已開啟「登入 Mac 時自動啟動」' : '已關閉「登入 Mac 時自動啟動」');
      }
    } on Exception catch (e) {
      _log('設定「登入時啟動」失敗：$e');
    }
    notifyListeners();
  }

  Future<String?> pickIpa() => native.pickIpa();

  // MARK: - Helpers

  Future<void> _enqueue(String label, Future<void> Function() task) {
    _pending++;
    _updateStatusItem();
    final next = _queue.then((_) async {
      activity = label;
      notifyListeners();
      try {
        await task();
      } catch (e) {
        _log('$label 失敗：${explainError(e)}');
        if (e is CommandException) _log(e.result.tail());
      } finally {
        _pending--;
        activity = null;
        _updateStatusItem();
        notifyListeners();
      }
    });
    _queue = next;
    return next;
  }

  void _updateStatusItem() {
    final tooltip = busy
        ? '自動續簽：${activity ?? '處理中…'}'
        : '自動續簽：${apps.length} 個 app';
    native.setStatus(busy: busy, tooltip: tooltip).catchError((_) {});
  }

  void _setStatus(LibraryApp app, AppPhase phase, String message) {
    statuses[app.id] = AppStatus(phase, message);
    notifyListeners();
  }

  void _log(String message) {
    final t = now();
    String two(int n) => n.toString().padLeft(2, '0');
    final line = '${two(t.hour)}:${two(t.minute)}:${two(t.second)}  $message';
    log.add(line);
    if (log.length > 500) log.removeRange(0, log.length - 500);
    notifyListeners();
    final file = File('${store.root}/log.txt');
    _logWrite = _logWrite.then((_) async {
      try {
        await file.parent.create(recursive: true);
        await file.writeAsString(
          '${t.toIso8601String()} $message\n',
          mode: FileMode.append,
        );
      } on FileSystemException {
        // The log file is a debugging aid; never fail work because of it.
      }
    });
  }

  String _nextExpiryText(Device device) {
    final dates = [
      for (final a in apps)
        if (a.installs[device.udid] case final r?) r.expiresAt,
    ]..sort();
    return dates.isEmpty ? '—' : formatDate(dates.first);
  }
}

/// `com.foo.Bar` + `TEAM` → `com.foo.Bar.TEAM` (unique per team, like AltStore).
String sideloadBundleId(String original, String teamId) =>
    original.endsWith('.$teamId') ? original : '$original.$teamId';

String slug(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_');

String formatDate(DateTime d) {
  final l = d.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${l.month}/${l.day} ${two(l.hour)}:${two(l.minute)}';
}

/// A short, actionable message for the UI.
String explainError(Object e) {
  if (e is ProvisioningException) return e.message;
  if (e is SignException) return e.message;
  if (e is CommandException) {
    final out = e.result.tail(40).toLowerCase();
    if (out.contains('developer mode')) {
      return '裝置還沒開啟開發者模式：設定 → 隱私權與安全性 → 開發者模式';
    }
    if (out.contains('locked') || out.contains('passcode')) {
      return '裝置上鎖了：請解鎖後再試';
    }
    if (out.contains('maximum number of installed apps') ||
        out.contains('0xe8008021')) {
      return '免費帳號每台裝置最多 3 個自簽 app，請先在裝置上刪掉一個';
    }
    if (e.command.contains('flutter')) return 'flutter build 失敗（看 log）';
    if (e.command.contains('devicectl')) return '安裝到裝置失敗（看 log）';
    if (e.command.contains('codesign')) return '簽名失敗（看 log）';
    return '指令失敗（看 log）';
  }
  if (e is FormatException) return e.message;
  return e.toString();
}
