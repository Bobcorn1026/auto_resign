import 'dart:io';

import 'process_runner.dart';
import 'profile_service.dart';

/// Signing failed in a way the user can act on.
class SignException implements Exception {
  SignException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Re-signs a copy of an iOS `.app` with fresh profiles.
class Signer {
  Signer(this.runner);

  final ProcessRunner runner;

  static const _alwaysRemoved = [
    '_CodeSignature',
    'Watch',
    'SC_Info',
    'com.apple.WatchPlaceholder',
  ];
  static const _extensionFolders = ['PlugIns', 'Extensions'];

  /// New bundle id for an app extension when the main app's id changes:
  /// `com.foo.app.widget` → `<newMain>.widget`.
  static String extensionBundleId({
    required String originalMain,
    required String originalExtension,
    required String newMain,
  }) {
    final suffix = originalExtension.startsWith('$originalMain.')
        ? originalExtension.substring(originalMain.length + 1)
        : originalExtension.split('.').last;
    return '$newMain.$suffix';
  }

  /// Extension bundles (`.appex`) inside [appPath].
  Future<List<String>> extensionPaths(String appPath) async {
    final out = <String>[];
    for (final folder in _extensionFolders) {
      final dir = Directory('$appPath/$folder');
      if (!await dir.exists()) continue;
      await for (final e in dir.list()) {
        if (e is Directory && e.path.endsWith('.appex')) out.add(e.path);
      }
    }
    out.sort();
    return out;
  }

  Future<String> readPlistString(String plistPath, String key) async {
    final r = await runner.check('/usr/bin/plutil', [
      '-extract',
      key,
      'raw',
      '-o',
      '-',
      plistPath,
    ]);
    return r.stdout.trim();
  }

  /// Every bundle id [sign] will need a profile for: the main app's
  /// [bundleId] plus, when kept, each extension's (renamed) id.
  Future<List<String>> bundleIdsToProvision({
    required String sourceApp,
    required String bundleId,
    required bool keepExtensions,
  }) async {
    final ids = [bundleId];
    if (!keepExtensions) return ids;
    final originalMain = await readPlistString(
      '$sourceApp/Info.plist',
      'CFBundleIdentifier',
    );
    for (final ext in await extensionPaths(sourceApp)) {
      final original = await readPlistString(
        '$ext/Info.plist',
        'CFBundleIdentifier',
      );
      ids.add(
        originalMain == bundleId
            ? original
            : extensionBundleId(
                originalMain: originalMain,
                originalExtension: original,
                newMain: bundleId,
              ),
      );
    }
    return ids;
  }

  /// True when the main binary is FairPlay-encrypted (App Store download).
  Future<bool> isEncrypted(String appPath) async {
    final exe = await readPlistString(
      '$appPath/Info.plist',
      'CFBundleExecutable',
    );
    final r = await runner.run('/usr/bin/otool', ['-l', '$appPath/$exe']);
    return RegExp(r'cryptid\s+1\b').hasMatch(r.stdout);
  }

  /// Copies [sourceApp] into [outDir] and signs it.
  ///
  /// [profiles] maps bundle id (after renaming) → profile; it must contain the
  /// main app's id and, when extensions are kept, every extension's id.
  /// Returns the path of the signed `.app`.
  Future<String> sign({
    required String sourceApp,
    required String outDir,
    required String identitySha1,
    required String bundleId,
    required Map<String, ProvisioningProfile> profiles,
    bool keepExtensions = true,
  }) async {
    final out = Directory(outDir);
    if (await out.exists()) await out.delete(recursive: true);
    await out.create(recursive: true);
    final app = '$outDir/${sourceApp.split('/').last}';
    await runner.check('/usr/bin/ditto', [sourceApp, app]);

    for (final name in [
      ..._alwaysRemoved,
      if (!keepExtensions) ..._extensionFolders,
    ]) {
      final entity = Directory('$app/$name');
      if (await entity.exists()) await entity.delete(recursive: true);
    }

    if (await isEncrypted(app)) {
      throw SignException('這是 App Store 加密過的 app，無法重新簽名（需要解密過的 .ipa）');
    }

    // Rename bundle ids (no-op for the user's own apps).
    final originalMain = await readPlistString(
      '$app/Info.plist',
      'CFBundleIdentifier',
    );
    final extensions = await extensionPaths(app);
    final bundles = <String, String>{}; // bundle path -> new bundle id
    for (final ext in extensions) {
      final original = await readPlistString(
        '$ext/Info.plist',
        'CFBundleIdentifier',
      );
      bundles[ext] = originalMain == bundleId
          ? original
          : extensionBundleId(
              originalMain: originalMain,
              originalExtension: original,
              newMain: bundleId,
            );
    }
    bundles[app] = bundleId;

    for (final entry in bundles.entries) {
      final profile = profiles[entry.value];
      if (profile == null) {
        throw SignException('缺少 ${entry.value} 的描述檔');
      }
      await runner.check('/usr/bin/plutil', [
        '-replace',
        'CFBundleIdentifier',
        '-string',
        entry.value,
        '${entry.key}/Info.plist',
      ]);
      await File(profile.path).copy('${entry.key}/embedded.mobileprovision');
    }

    // Sign inside-out: frameworks, then extensions, then the app.
    for (final bundle in [...extensions, app]) {
      for (final fw in await _frameworks(bundle)) {
        await runner.check('/usr/bin/codesign', ['-f', '-s', identitySha1, fw]);
      }
    }
    for (final bundle in [...extensions, app]) {
      final ent = '$outDir/${bundles[bundle]}.entitlements.plist';
      await _writeEntitlements(profiles[bundles[bundle]]!, ent);
      await runner.check('/usr/bin/codesign', [
        '-f',
        '-s',
        identitySha1,
        '--entitlements',
        ent,
        bundle,
      ]);
    }
    await runner.check('/usr/bin/codesign', [
      '--verify',
      '--deep',
      '--strict',
      app,
    ]);
    return app;
  }

  Future<List<String>> _frameworks(String bundle) async {
    final dir = Directory('$bundle/Frameworks');
    if (!await dir.exists()) return const [];
    final out = <String>[];
    await for (final e in dir.list()) {
      if (e.path.endsWith('.framework') || e.path.endsWith('.dylib')) {
        out.add(e.path);
      }
    }
    out.sort();
    return out;
  }

  /// Writes the profile's Entitlements dictionary as a plist file. Using the
  /// profile's entitlements drops anything a free account can't have
  /// (push, iCloud, app groups, ...).
  Future<void> _writeEntitlements(
    ProvisioningProfile profile,
    String dest,
  ) async {
    final decoded = '$dest.profile.plist';
    await runner.check('/usr/bin/security', [
      'cms',
      '-D',
      '-i',
      profile.path,
      '-o',
      decoded,
    ]);
    await runner.check('/usr/bin/plutil', [
      '-extract',
      'Entitlements',
      'xml1',
      '-o',
      dest,
      decoded,
    ]);
  }
}
