import 'dart:io';

import 'package:auto_resign/services/process_runner.dart';
import 'package:auto_resign/services/profile_service.dart';
import 'package:auto_resign/services/signer.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fakes.dart';

Future<void> _copyDir(Directory src, Directory dest) async {
  await dest.create(recursive: true);
  await for (final e in src.list(recursive: false)) {
    final name = e.path.split('/').last;
    if (e is Directory) {
      await _copyDir(e, Directory('${dest.path}/$name'));
    } else if (e is File) {
      await e.copy('${dest.path}/$name');
    }
  }
}

void main() {
  group('extensionBundleId', () {
    test('prefixed by main id', () {
      expect(
        Signer.extensionBundleId(
          originalMain: 'com.foo.app',
          originalExtension: 'com.foo.app.widget',
          newMain: 'com.foo.app.TEAM',
        ),
        'com.foo.app.TEAM.widget',
      );
    });
    test('not prefixed by main id', () {
      expect(
        Signer.extensionBundleId(
          originalMain: 'com.foo.app',
          originalExtension: 'com.other.share',
          newMain: 'com.foo.app.TEAM',
        ),
        'com.foo.app.TEAM.share',
      );
    });
  });

  group('with a fake app', () {
    const mainId = 'com.foo.app';
    const newMain = 'com.foo.app.TEAM';
    const extId = 'com.foo.app.TEAM.widget';
    late Directory tmp;
    late String src;
    late String out;
    late FakeProcessRunner runner;
    late String otoolOutput;
    late Map<String, ProvisioningProfile> profiles;

    ProvisioningProfile profile(String appId) {
      final f = File('${tmp.path}/$appId.mobileprovision')
        ..writeAsStringSync('profile $appId');
      return ProvisioningProfile(
        path: f.path,
        name: appId,
        appId: 'TEAM.$appId',
        teamId: 'TEAM',
        createdAt: DateTime.utc(2026, 11, 1),
        expiresAt: DateTime.utc(2026, 11, 8),
        devices: const [],
      );
    }

    setUp(() {
      tmp = Directory.systemTemp.createTempSync('signer_test');
      src = '${tmp.path}/Src/My.app';
      out = '${tmp.path}/Out';
      File('$src/Info.plist').createSync(recursive: true);
      File('$src/My').writeAsStringSync('binary');
      Directory('$src/Frameworks/A.framework').createSync(recursive: true);
      File('$src/Frameworks/libB.dylib').writeAsStringSync('dylib');
      Directory('$src/_CodeSignature').createSync();
      File('$src/PlugIns/W.appex/Info.plist').createSync(recursive: true);
      otoolOutput = 'cryptid 0';
      profiles = {newMain: profile(newMain), extId: profile(extId)};
      runner = FakeProcessRunner((exe, args, cwd) async {
        if (exe == '/usr/bin/ditto') {
          await _copyDir(Directory(args[0]), Directory(args[1]));
        } else if (exe == '/usr/bin/plutil' && args.first == '-extract') {
          final key = args[1];
          final path = args.last;
          if (key == 'CFBundleExecutable') {
            return const ProcResult(0, 'My\n', '');
          }
          if (key == 'CFBundleIdentifier') {
            return ProcResult(
              0,
              path.contains('.appex') ? '$mainId.widget\n' : '$mainId\n',
              '',
            );
          }
        } else if (exe == '/usr/bin/otool') {
          return ProcResult(0, otoolOutput, '');
        }
        return null;
      });
    });
    tearDown(() => tmp.deleteSync(recursive: true));

    test('sign with extensions', () async {
      final app = await Signer(runner).sign(
        sourceApp: src,
        outDir: out,
        identitySha1: 'SHA',
        bundleId: newMain,
        profiles: profiles,
      );
      expect(app, endsWith('My.app'));
      expect(Directory('$app/_CodeSignature').existsSync(), isFalse);
      expect(File('$app/embedded.mobileprovision').existsSync(), isTrue);
      expect(
        File('$app/PlugIns/W.appex/embedded.mobileprovision').existsSync(),
        isTrue,
      );

      final replaces = runner.calls
          .where((c) => c[0] == '/usr/bin/plutil' && c[1] == '-replace')
          .map((c) => c[4])
          .toList();
      expect(replaces, containsAll([newMain, extId]));

      final signs = runner.calls
          .where((c) => c[0] == '/usr/bin/codesign')
          .toList();
      int idx(bool Function(List<String>) test) => signs.indexWhere(test);
      final fwIdx = idx((c) => c.last.endsWith('A.framework'));
      final dylibIdx = idx((c) => c.last.endsWith('libB.dylib'));
      final appexIdx = idx(
        (c) => c.last.endsWith('W.appex') && c.contains('--entitlements'),
      );
      final appIdx = idx((c) => c.last == app && c.contains('--entitlements'));
      expect(fwIdx, isNonNegative);
      expect(dylibIdx, isNonNegative);
      expect(signs[fwIdx], isNot(contains('--entitlements')));
      expect(signs[dylibIdx], isNot(contains('--entitlements')));
      expect(fwIdx, lessThan(appexIdx));
      expect(dylibIdx, lessThan(appexIdx));
      expect(appexIdx, lessThan(appIdx));
      expect(signs.last, [
        '/usr/bin/codesign',
        '--verify',
        '--deep',
        '--strict',
        app,
      ]);
    });

    test(
      'keepExtensions false drops PlugIns and needs only main profile',
      () async {
        final app = await Signer(runner).sign(
          sourceApp: src,
          outDir: out,
          identitySha1: 'SHA',
          bundleId: newMain,
          profiles: {newMain: profiles[newMain]!},
          keepExtensions: false,
        );
        expect(Directory('$app/PlugIns').existsSync(), isFalse);
        expect(File('$app/embedded.mobileprovision').existsSync(), isTrue);
      },
    );

    test('encrypted binary throws SignException', () async {
      otoolOutput = 'cryptid 1';
      await expectLater(
        Signer(runner).sign(
          sourceApp: src,
          outDir: out,
          identitySha1: 'SHA',
          bundleId: newMain,
          profiles: profiles,
        ),
        throwsA(isA<SignException>()),
      );
    });

    test('missing extension profile throws SignException', () async {
      await expectLater(
        Signer(runner).sign(
          sourceApp: src,
          outDir: out,
          identitySha1: 'SHA',
          bundleId: newMain,
          profiles: {newMain: profiles[newMain]!},
        ),
        throwsA(isA<SignException>()),
      );
    });

    test('bundleIdsToProvision', () async {
      final signer = Signer(runner);
      expect(
        await signer.bundleIdsToProvision(
          sourceApp: src,
          bundleId: newMain,
          keepExtensions: true,
        ),
        [newMain, extId],
      );
      expect(
        await signer.bundleIdsToProvision(
          sourceApp: src,
          bundleId: newMain,
          keepExtensions: false,
        ),
        [newMain],
      );
    });
  });
}
