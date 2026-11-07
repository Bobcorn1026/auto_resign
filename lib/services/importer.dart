import 'dart:io';

import 'process_runner.dart';

/// A Flutter project in `~/Developer/apps` that has an iOS target.
class ProjectInfo {
  const ProjectInfo({
    required this.name,
    required this.path,
    required this.bundleId,
  });

  final String name;
  final String path;
  final String bundleId;
}

/// An `.app` found inside an unpacked `.ipa`.
class UnpackedIpa {
  const UnpackedIpa({
    required this.appPath,
    required this.name,
    required this.bundleId,
  });

  final String appPath;
  final String name;
  final String bundleId;
}

/// Finds the user's projects, builds them, and unpacks `.ipa` files.
class Importer {
  Importer(this.runner, {required this.appsRoot});

  final ProcessRunner runner;

  /// `~/Developer/apps`
  final String appsRoot;

  String? _flutter;

  Future<List<ProjectInfo>> listProjects() async {
    final root = Directory(appsRoot);
    if (!await root.exists()) return const [];
    final out = <ProjectInfo>[];
    await for (final dir in root.list()) {
      if (dir is! Directory) continue;
      final info = await readProject(dir.path);
      if (info != null) out.add(info);
    }
    out.sort((a, b) => a.name.compareTo(b.name));
    return out;
  }

  /// Reads bundle id and display name of a Flutter project's iOS target, or
  /// null when it has none.
  static Future<ProjectInfo?> readProject(String path) async {
    final pbxproj = File('$path/ios/Runner.xcodeproj/project.pbxproj');
    if (!await pbxproj.exists()) return null;
    final bundleId = parseBundleId(await pbxproj.readAsString());
    if (bundleId == null) return null;
    final plist = File('$path/ios/Runner/Info.plist');
    String? display;
    if (await plist.exists()) {
      display = parseDisplayName(await plist.readAsString());
    }
    return ProjectInfo(
      name: display ?? path.split('/').last,
      path: path,
      bundleId: bundleId,
    );
  }

  /// First app bundle id in a project.pbxproj (skips the test targets).
  static String? parseBundleId(String pbxproj) {
    for (final m in RegExp(
      r'PRODUCT_BUNDLE_IDENTIFIER = "?([^";]+)"?;',
    ).allMatches(pbxproj)) {
      final id = m.group(1)!;
      if (!id.endsWith('Tests') && !id.contains(r'$')) return id;
    }
    return null;
  }

  static String? parseDisplayName(String infoPlist) {
    final m = RegExp(
      r'<key>CFBundleDisplayName</key>\s*<string>([^<]*)</string>',
    ).firstMatch(infoPlist);
    final name = m?.group(1);
    if (name == null || name.isEmpty || name.contains(r'$(')) return null;
    return name;
  }

  /// `flutter build ios --release --no-codesign`; returns the built `.app`.
  /// Release because Flutter debug builds won't open from the home screen.
  Future<String> buildProject(String projectPath) async {
    await runner.check(await _flutterPath(), [
      'build',
      'ios',
      '--release',
      '--no-codesign',
    ], workingDirectory: projectPath);
    final app = '$projectPath/build/ios/iphoneos/Runner.app';
    if (!await Directory(app).exists()) {
      throw FormatException('build 完成但找不到 $app');
    }
    return app;
  }

  /// Unzips [ipaPath] into [dest] and returns its app.
  Future<UnpackedIpa> unpackIpa(String ipaPath, String dest) async {
    await runner.check('/usr/bin/ditto', ['-x', '-k', ipaPath, dest]);
    final payload = Directory('$dest/Payload');
    if (!await payload.exists()) {
      throw const FormatException('這個 .ipa 裡沒有 Payload 資料夾');
    }
    final apps = [
      await for (final e in payload.list())
        if (e is Directory && e.path.endsWith('.app')) e.path,
    ];
    if (apps.isEmpty) throw const FormatException('這個 .ipa 裡沒有 .app');
    final app = apps.first;
    Future<String?> read(String key) async {
      final r = await runner.run('/usr/bin/plutil', [
        '-extract',
        key,
        'raw',
        '-o',
        '-',
        '$app/Info.plist',
      ]);
      return r.ok ? r.stdout.trim() : null;
    }

    final bundleId = await read('CFBundleIdentifier');
    if (bundleId == null) throw const FormatException('讀不到 bundle id');
    final name =
        await read('CFBundleDisplayName') ??
        await read('CFBundleName') ??
        app.split('/').last.replaceAll('.app', '');
    return UnpackedIpa(appPath: app, name: name, bundleId: bundleId);
  }

  Future<String> _flutterPath() async {
    if (_flutter != null) return _flutter!;
    final r = await runner.run('/bin/zsh', ['-lc', 'command -v flutter']);
    final found = r.stdout.trim();
    _flutter = r.ok && found.isNotEmpty ? found : '/opt/homebrew/bin/flutter';
    return _flutter!;
  }
}
