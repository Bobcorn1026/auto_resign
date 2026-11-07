import 'dart:convert';
import 'dart:io';

import '../models/library_app.dart';
import 'process_runner.dart';

/// Saved state: the app list and settings.
class LibraryData {
  LibraryData({
    List<LibraryApp>? apps,
    this.thresholdDays = 2,
    this.launchAtLoginInitialized = false,
  }) : apps = apps ?? [];

  final List<LibraryApp> apps;

  /// Re-sign when a signature expires within this many days.
  int thresholdDays;

  /// Launch-at-login was switched on automatically once (first run from
  /// /Applications); after that it is the user's choice.
  bool launchAtLoginInitialized;

  Map<String, dynamic> toJson() => {
    'version': 1,
    'thresholdDays': thresholdDays,
    'launchAtLoginInitialized': launchAtLoginInitialized,
    'apps': [for (final a in apps) a.toJson()],
  };

  factory LibraryData.fromJson(Map<String, dynamic> json) => LibraryData(
    thresholdDays: json['thresholdDays'] as int? ?? 2,
    launchAtLoginInitialized:
        json['launchAtLoginInitialized'] as bool? ?? false,
    apps: [
      for (final a in (json['apps'] as List? ?? const []))
        LibraryApp.fromJson((a as Map).cast<String, dynamic>()),
    ],
  );
}

/// Files under `~/Library/Application Support/auto_resign/`.
class LibraryStore {
  LibraryStore(this.root, this.runner);

  final String root;
  final ProcessRunner runner;

  static String defaultRoot(String home) =>
      '$home/Library/Application Support/auto_resign';

  File get _file => File('$root/library.json');
  String get workDir => '$root/work';
  String get stubDir => '$root/stub';
  String appDir(String id) => '$root/apps/$id';
  String storedAppPath(LibraryApp app) =>
      '${appDir(app.id)}/${app.appFolderName}';

  Future<LibraryData> load() async {
    if (!await _file.exists()) return LibraryData();
    return LibraryData.fromJson(
      jsonDecode(await _file.readAsString()) as Map<String, dynamic>,
    );
  }

  Future<void> save(LibraryData data) async {
    await Directory(root).create(recursive: true);
    final tmp = File('${_file.path}.tmp');
    await tmp.writeAsString(
      const JsonEncoder.withIndent('  ').convert(data.toJson()),
    );
    await tmp.rename(_file.path);
  }

  /// Copies [sourceApp] into the library as the stored copy for [id].
  Future<void> storeApp(String id, String sourceApp) async {
    final dir = Directory(appDir(id));
    if (await dir.exists()) await dir.delete(recursive: true);
    await dir.create(recursive: true);
    await runner.check('/usr/bin/ditto', [
      sourceApp,
      '${dir.path}/${sourceApp.split('/').last}',
    ]);
  }

  Future<void> removeApp(String id) async {
    final dir = Directory(appDir(id));
    if (await dir.exists()) await dir.delete(recursive: true);
  }
}
