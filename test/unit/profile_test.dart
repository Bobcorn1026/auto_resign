import 'dart:io';

import 'package:auto_resign/services/process_runner.dart';
import 'package:auto_resign/services/profile_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fakes.dart';

final _fixture = File('test/fixtures/profile_decoded.plist').readAsStringSync();

/// Fixture-like profile XML for [appId] with the given dates.
String _profileXml(
  String appId, {
  String created = '2026-11-07T19:55:25Z',
  String expires = '2026-11-14T19:55:25Z',
}) => _fixture
    .replaceAll('ABCDE12345.com.satori.calmIg', appId)
    .replaceAll('2026-11-07T19:55:25Z', created)
    .replaceAll('2026-11-14T19:55:25Z', expires);

void main() {
  group('ProvisioningProfile.parse', () {
    test('parses fixture', () {
      final p = ProvisioningProfile.parse('x', _fixture);
      expect(p.path, 'x');
      expect(p.appId, 'ABCDE12345.com.satori.calmIg');
      expect(p.bundleId, 'com.satori.calmIg');
      expect(p.teamId, 'ABCDE12345');
      expect(p.expiresAt, DateTime.utc(2026, 11, 14, 19, 55, 25));
      expect(p.createdAt, DateTime.utc(2026, 11, 7, 19, 55, 25));
      expect(p.expiresAt.difference(p.createdAt), const Duration(days: 7));
      expect(p.devices, contains('00008101-000A1B2C3D4E5F60'));
    });

    test('garbage throws FormatException', () {
      expect(
        () => ProvisioningProfile.parse('x', '<plist>nothing</plist>'),
        throwsFormatException,
      );
    });
  });

  group('ProfileService.renew', () {
    const team = 'ABCDE12345';
    const bundle = 'com.satori.calmIg';
    const udid = '00008101-000A1B2C3D4E5F60';
    late Directory tmp;
    late Directory profiles;
    late File oldProfile;
    late File otherProfile;

    setUp(() {
      tmp = Directory.systemTemp.createTempSync('profile_test');
      profiles = Directory('${tmp.path}/profiles')..createSync();
      oldProfile = File('${profiles.path}/old.mobileprovision')
        ..writeAsStringSync(
          _profileXml(
            '$team.$bundle',
            created: '2026-11-01T00:00:00Z',
            expires: '2026-11-08T00:00:00Z',
          ),
        );
      otherProfile = File('${profiles.path}/other.mobileprovision')
        ..writeAsStringSync(_profileXml('$team.com.other.app'));
    });
    tearDown(() => tmp.deleteSync(recursive: true));

    ProfileService service(FakeProcessRunner runner) => ProfileService(
      runner,
      profilesDir: profiles.path,
      stubProjectDir: '${tmp.path}/stub',
      workDir: '${tmp.path}/work',
    );

    Future<ProcResult?> cms(String exe, List<String> args) async {
      if (exe == '/usr/bin/security' && args.first == 'cms') {
        return ProcResult(0, await File(args.last).readAsString(), '');
      }
      return null;
    }

    test('success replaces the old profile', () async {
      var oldWasMovedAside = false;
      final runner = FakeProcessRunner();
      runner.handler = (exe, args, cwd) async {
        final r = await cms(exe, args);
        if (r != null) return r;
        if (exe == '/usr/bin/xcrun' && args.first == 'xcodebuild') {
          oldWasMovedAside = !oldProfile.existsSync();
          File('${profiles.path}/new.mobileprovision').writeAsStringSync(
            _profileXml(
              '$team.$bundle',
              created: '2026-11-08T00:00:00Z',
              expires: '2026-11-15T00:00:00Z',
            ),
          );
        }
        return null;
      };

      final fresh = await service(runner)
          .renew(bundleId: bundle, teamId: team, udid: udid);

      expect(oldWasMovedAside, isTrue);
      expect(fresh.path, '${profiles.path}/new.mobileprovision');
      expect(fresh.expiresAt, DateTime.utc(2026, 11, 15));
      expect(oldProfile.existsSync(), isFalse);
      expect(otherProfile.existsSync(), isTrue);

      final build = runner.calls.firstWhere(
        (c) => c.length > 1 && c[1] == 'xcodebuild',
      );
      expect(
        build,
        containsAll([
          'PRODUCT_BUNDLE_IDENTIFIER=$bundle',
          'DEVELOPMENT_TEAM=$team',
          '-allowProvisioningUpdates',
          'id=$udid',
        ]),
      );
    });

    test('failure restores the old profile and explains', () async {
      final runner = FakeProcessRunner();
      runner.handler = (exe, args, cwd) async {
        final r = await cms(exe, args);
        if (r != null) return r;
        if (exe == '/usr/bin/xcrun' && args.first == 'xcodebuild') {
          return const ProcResult(
            65,
            'error: No Accounts: Add a new account in Accounts settings.',
            '',
          );
        }
        return null;
      };

      await expectLater(
        service(runner).renew(bundleId: bundle, teamId: team, udid: udid),
        throwsA(
          isA<ProvisioningException>().having(
            (e) => e.message,
            'message',
            allOf(contains('Xcode'), contains('Accounts')),
          ),
        ),
      );
      expect(oldProfile.existsSync(), isTrue);
      expect(otherProfile.existsSync(), isTrue);
    });
  });

  group('explainXcodeFailure', () {
    test('account problems', () {
      // Xcode's window can still look signed in while xcodebuild finds no
      // account (its keychain credentials are gone), so say how to fix that.
      final noAccounts = explainXcodeFailure(
        'error: No Accounts: Add a new account in Accounts settings.',
      );
      expect(noAccounts, contains('⌘Q'));
      expect(noAccounts, contains('重新登入'));
      expect(noAccounts, contains('看起來已登入'));
      expect(
        explainXcodeFailure('Your session has expired'),
        contains('Accounts'),
      );
    });
    test('app id limit', () {
      expect(
        explainXcodeFailure('Your maximum App ID limit has been reached'),
        contains('10 個 App ID'),
      );
    });
    test('unknown', () {
      expect(explainXcodeFailure('???'), contains('Xcode 無法取得描述檔'));
    });
  });
}
