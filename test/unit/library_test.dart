import 'dart:convert';
import 'dart:io';

import 'package:auto_resign/models/library_app.dart';
import 'package:auto_resign/services/library_store.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fakes.dart';

LibraryApp _app({Map<String, InstallRecord>? installs}) => LibraryApp(
  id: 'com_foo_app',
  name: 'Foo',
  source: AppSource.ipa,
  originalBundleId: 'com.foo.app',
  bundleId: 'com.foo.app.TEAM',
  appFolderName: 'Foo.app',
  keepExtensions: true,
  installs: installs,
);

void main() {
  final now = DateTime.utc(2026, 11, 8, 12);

  test('LibraryData JSON round trip', () {
    final signed = DateTime.utc(2026, 11, 7, 10, 30);
    final expires = DateTime.utc(2026, 11, 14, 10, 30);
    final data = LibraryData(
      thresholdDays: 4,
      apps: [
        _app(
          installs: {
            'UDID1': InstallRecord(signedAt: signed, expiresAt: expires),
          },
        ),
      ],
    );
    final decoded = LibraryData.fromJson(
      jsonDecode(jsonEncode(data.toJson())) as Map<String, dynamic>,
    );
    expect(decoded.thresholdDays, 4);
    expect(decoded.apps, hasLength(1));
    final a = decoded.apps.single;
    expect(a.id, 'com_foo_app');
    expect(a.name, 'Foo');
    expect(a.source, AppSource.ipa);
    expect(a.originalBundleId, 'com.foo.app');
    expect(a.bundleId, 'com.foo.app.TEAM');
    expect(a.appFolderName, 'Foo.app');
    expect(a.keepExtensions, isTrue);
    expect(a.projectPath, isNull);
    expect(a.installs['UDID1']!.signedAt, signed);
    expect(a.installs['UDID1']!.expiresAt, expires);
  });

  group('needsResign', () {
    LibraryApp withExpiry(Duration left) => _app(
      installs: {'U': InstallRecord(signedAt: now, expiresAt: now.add(left))},
    );

    test('no record', () {
      expect(needsResign(_app(), 'U', now), isTrue);
    });
    test('record for another device only', () {
      expect(
        needsResign(withExpiry(const Duration(days: 5)), 'X', now),
        isTrue,
      );
    });
    test('5 days left, default threshold', () {
      expect(
        needsResign(withExpiry(const Duration(days: 5)), 'U', now),
        isFalse,
      );
    });
    test('1 day left', () {
      expect(
        needsResign(withExpiry(const Duration(days: 1)), 'U', now),
        isTrue,
      );
    });
    test('already expired', () {
      expect(
        needsResign(withExpiry(const Duration(days: -1)), 'U', now),
        isTrue,
      );
    });
    test('custom threshold 7 days with 5 left', () {
      expect(
        needsResign(
          withExpiry(const Duration(days: 5)),
          'U',
          now,
          threshold: const Duration(days: 7),
        ),
        isTrue,
      );
    });
  });

  group('LibraryStore', () {
    late Directory tmp;
    setUp(() => tmp = Directory.systemTemp.createTempSync('lib_store_test'));
    tearDown(() => tmp.deleteSync(recursive: true));

    test('load on empty dir gives empty data', () async {
      final store = LibraryStore('${tmp.path}/root', FakeProcessRunner());
      final data = await store.load();
      expect(data.apps, isEmpty);
      expect(data.thresholdDays, 2);
    });

    test('save then load round-trips', () async {
      final store = LibraryStore('${tmp.path}/root', FakeProcessRunner());
      final data = LibraryData(thresholdDays: 3, apps: [_app()]);
      await store.save(data);
      final loaded = await store.load();
      expect(loaded.thresholdDays, 3);
      expect(loaded.apps.single.bundleId, 'com.foo.app.TEAM');
      expect(loaded.apps.single.source, AppSource.ipa);
    });
  });
}
