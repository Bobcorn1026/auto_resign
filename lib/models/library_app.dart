/// Where an app in the library came from.
enum AppSource { project, ipa }

/// When an app was last signed for one device.
class InstallRecord {
  const InstallRecord({required this.signedAt, required this.expiresAt});

  final DateTime signedAt;
  final DateTime expiresAt;

  Map<String, dynamic> toJson() => {
    'signedAt': signedAt.toIso8601String(),
    'expiresAt': expiresAt.toIso8601String(),
  };

  factory InstallRecord.fromJson(Map<String, dynamic> json) => InstallRecord(
    signedAt: DateTime.parse(json['signedAt'] as String),
    expiresAt: DateTime.parse(json['expiresAt'] as String),
  );
}

/// An app the user wants kept signed. A copy of its `.app` lives in the
/// library folder (`apps/<id>/`).
class LibraryApp {
  LibraryApp({
    required this.id,
    required this.name,
    required this.source,
    required this.originalBundleId,
    required this.bundleId,
    required this.appFolderName,
    this.projectPath,
    this.keepExtensions = false,
    Map<String, InstallRecord>? installs,
  }) : installs = installs ?? {};

  /// Stable id, also the library folder name.
  final String id;
  final String name;
  final AppSource source;

  /// Bundle id inside the original build / .ipa.
  final String originalBundleId;

  /// Bundle id the app is signed and installed with.
  final String bundleId;

  /// Name of the stored `.app` folder (e.g. `Runner.app`).
  final String appFolderName;

  /// For [AppSource.project]: the Flutter project folder.
  final String? projectPath;

  /// For [AppSource.ipa]: keep app extensions (each one costs an App ID).
  final bool keepExtensions;

  /// Per-device signing record, keyed by device UDID.
  final Map<String, InstallRecord> installs;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'source': source.name,
    'originalBundleId': originalBundleId,
    'bundleId': bundleId,
    'appFolderName': appFolderName,
    'projectPath': projectPath,
    'keepExtensions': keepExtensions,
    'installs': installs.map((k, v) => MapEntry(k, v.toJson())),
  };

  factory LibraryApp.fromJson(Map<String, dynamic> json) => LibraryApp(
    id: json['id'] as String,
    name: json['name'] as String,
    source: AppSource.values.byName(json['source'] as String),
    originalBundleId: json['originalBundleId'] as String,
    bundleId: json['bundleId'] as String,
    appFolderName: json['appFolderName'] as String,
    projectPath: json['projectPath'] as String?,
    keepExtensions: json['keepExtensions'] as bool? ?? false,
    installs: ((json['installs'] as Map?) ?? {}).map(
      (k, v) => MapEntry(
        k as String,
        InstallRecord.fromJson((v as Map).cast<String, dynamic>()),
      ),
    ),
  );
}

/// Whether [app] should be re-signed for a device now.
///
/// Re-sign when there is no record for the device (we don't know when the
/// installed copy expires) or it expires within [threshold].
bool needsResign(
  LibraryApp app,
  String udid,
  DateTime now, {
  Duration threshold = const Duration(days: 2),
}) {
  final record = app.installs[udid];
  if (record == null) return true;
  return record.expiresAt.difference(now) < threshold;
}
