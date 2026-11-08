import 'dart:io';

import 'process_runner.dart';

/// The parts of a `.mobileprovision` the app needs.
class ProvisioningProfile {
  const ProvisioningProfile({
    required this.path,
    required this.name,
    required this.appId,
    required this.teamId,
    required this.createdAt,
    required this.expiresAt,
    required this.devices,
  });

  final String path;
  final String name;

  /// `TEAMID.bundle.id`
  final String appId;
  final String teamId;
  final DateTime createdAt;
  final DateTime expiresAt;
  final List<String> devices;

  String get bundleId => appId.substring(appId.indexOf('.') + 1);

  /// Parses the XML plist printed by `security cms -D -i <profile>`.
  static ProvisioningProfile parse(String path, String xml) {
    String? string(String key) =>
        RegExp('<key>${RegExp.escape(key)}</key>\\s*<string>([^<]*)</string>')
            .firstMatch(xml)
            ?.group(1);
    DateTime? date(String key) {
      final raw = RegExp('<key>$key</key>\\s*<date>([^<]*)</date>')
          .firstMatch(xml)
          ?.group(1);
      return raw == null ? null : DateTime.parse(raw);
    }

    List<String> stringArray(String key) {
      final body = RegExp(
        '<key>$key</key>\\s*<array>(.*?)</array>',
        dotAll: true,
      ).firstMatch(xml)?.group(1);
      if (body == null) return const [];
      return [
        for (final m in RegExp(r'<string>([^<]*)</string>').allMatches(body))
          m.group(1)!,
      ];
    }

    final appId = string('application-identifier');
    final created = date('CreationDate');
    final expires = date('ExpirationDate');
    final teams = stringArray('TeamIdentifier');
    if (appId == null || created == null || expires == null || teams.isEmpty) {
      throw FormatException('看不懂這個描述檔：$path');
    }
    return ProvisioningProfile(
      path: path,
      name: string('Name') ?? '',
      appId: appId,
      teamId: teams.first,
      createdAt: created,
      expiresAt: expires,
      devices: stringArray('ProvisionedDevices'),
    );
  }
}

/// Getting a profile failed; [message] is meant for the user.
class ProvisioningException implements Exception {
  ProvisioningException(this.message, [this.details = '']);

  final String message;
  final String details;

  @override
  String toString() => details.isEmpty ? message : '$message\n$details';
}

/// Gets fresh 7-day provisioning profiles by letting Xcode (signed in with the
/// user's Apple ID) build a tiny stub project with the wanted bundle id.
class ProfileService {
  ProfileService(
    this.runner, {
    required this.profilesDir,
    required this.stubProjectDir,
    required this.workDir,
  });

  final ProcessRunner runner;

  /// `~/Library/Developer/Xcode/UserData/Provisioning Profiles`
  final String profilesDir;

  /// Folder containing `Stub.xcodeproj`.
  final String stubProjectDir;

  /// Scratch folder for derived data and profile backups.
  final String workDir;

  static String defaultProfilesDir(String home) =>
      '$home/Library/Developer/Xcode/UserData/Provisioning Profiles';

  Future<ProvisioningProfile> read(String path) async {
    final result = await runner.check('/usr/bin/security', [
      'cms',
      '-D',
      '-i',
      path,
    ]);
    return ProvisioningProfile.parse(path, result.stdout);
  }

  /// Local profiles for `TEAMID.bundleId`.
  Future<List<ProvisioningProfile>> listFor(String appId) async {
    final dir = Directory(profilesDir);
    if (!await dir.exists()) return const [];
    final out = <ProvisioningProfile>[];
    await for (final f in dir.list()) {
      if (f is! File || !f.path.endsWith('.mobileprovision')) continue;
      try {
        final p = await read(f.path);
        if (p.appId == appId) out.add(p);
      } on Exception {
        // Unreadable profile: not ours to worry about.
      }
    }
    return out;
  }

  /// Gets a brand-new profile for [bundleId] that includes device [udid].
  ///
  /// Xcode reuses a still-valid local profile, so existing ones for this App
  /// ID are moved aside first (and put back if Xcode fails).
  Future<ProvisioningProfile> renew({
    required String bundleId,
    required String teamId,
    required String udid,
  }) async {
    final appId = '$teamId.$bundleId';
    final backup = Directory(
      '$workDir/profile_backup/${DateTime.now().millisecondsSinceEpoch}',
    );
    await backup.create(recursive: true);
    final moved = <String, String>{};
    for (final p in await listFor(appId)) {
      final dest = '${backup.path}/${p.path.split('/').last}';
      await File(p.path).rename(dest);
      moved[dest] = p.path;
    }

    Future<void> restore() async {
      for (final e in moved.entries) {
        if (await File(e.key).exists()) await File(e.key).rename(e.value);
      }
    }

    final result = await runner.run('/usr/bin/xcrun', [
      'xcodebuild',
      '-project',
      '$stubProjectDir/Stub.xcodeproj',
      '-scheme',
      'Stub',
      '-configuration',
      'Release',
      '-destination',
      'id=$udid',
      '-derivedDataPath',
      '$workDir/stub_derived_data',
      '-allowProvisioningUpdates',
      '-allowProvisioningDeviceRegistration',
      'PRODUCT_BUNDLE_IDENTIFIER=$bundleId',
      'DEVELOPMENT_TEAM=$teamId',
      'build',
    ]);
    if (!result.ok) {
      await restore();
      await backup.delete(recursive: true);
      throw ProvisioningException(
        explainXcodeFailure(result.tail(40)),
        result.tail(),
      );
    }

    final fresh = await listFor(appId);
    if (fresh.isEmpty) {
      await restore();
      await backup.delete(recursive: true);
      throw ProvisioningException('Xcode 沒有產生 $bundleId 的描述檔');
    }
    await backup.delete(recursive: true);
    fresh.sort((a, b) => b.expiresAt.compareTo(a.expiresAt));
    return fresh.first;
  }
}

/// Turns xcodebuild's provisioning errors into something actionable.
String explainXcodeFailure(String output) {
  final o = output.toLowerCase();
  if (o.contains('no account')) {
    // Seen when Xcode's keychain credentials are gone ("missing
    // Xcode-Username" in the system log): a running Xcode keeps working from
    // memory and still looks signed in, but every new xcodebuild finds no
    // account until the Apple ID is added again.
    return 'Xcode 命令列讀不到 Apple ID（就算 Xcode 視窗看起來已登入、手動安裝成功也一樣）：'
        '用 ⌘Q 完全結束 Xcode 再打開，到 Settings → Accounts 重新登入；'
        '如果帳號看起來正常，就按「−」移除後再按「+」重新登入，然後按「立即續簽」';
  }
  if (o.contains('session has expired') ||
      o.contains('sign in') ||
      o.contains('unable to log in')) {
    return 'Xcode 的 Apple ID 登入失效：請打開 Xcode → Settings → Accounts 重新登入';
  }
  if (o.contains('maximum app id') || o.contains('app id limit')) {
    return '免費帳號 7 天內最多只能建立 10 個 App ID，請過幾天再加新的 app';
  }
  if (o.contains('maximum number of apps') || o.contains('too many apps')) {
    return '免費帳號每台裝置最多 3 個自簽 app，請先在裝置上刪掉一個';
  }
  if (o.contains('developer mode')) {
    return '裝置還沒開啟開發者模式：設定 → 隱私權與安全性 → 開發者模式';
  }
  if (o.contains('unable to find a destination') ||
      o.contains('is not available') ||
      o.contains('locked')) {
    return '找不到裝置或裝置上鎖：請解鎖裝置並確認有信任這台 Mac';
  }
  return 'Xcode 無法取得描述檔';
}
