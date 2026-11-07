import 'dart:io';

import 'package:auto_resign/services/importer.dart';
import 'package:flutter_test/flutter_test.dart';

const _pbx = '''
buildSettings = {
  PRODUCT_BUNDLE_IDENTIFIER = com.satori.calmIg.RunnerTests;
};
buildSettings = {
  PRODUCT_BUNDLE_IDENTIFIER = com.satori.calmIg;
};
''';

void main() {
  group('parseBundleId', () {
    test('skips test targets', () {
      expect(Importer.parseBundleId(_pbx), 'com.satori.calmIg');
    });
    test('quoted value', () {
      expect(
        Importer.parseBundleId('PRODUCT_BUNDLE_IDENTIFIER = "com.foo.bar";'),
        'com.foo.bar',
      );
    });
    test('none', () {
      expect(Importer.parseBundleId('nothing here'), isNull);
      expect(
        Importer.parseBundleId('PRODUCT_BUNDLE_IDENTIFIER = a.RunnerTests;'),
        isNull,
      );
    });
  });

  group('parseDisplayName', () {
    test('normal value', () {
      expect(
        Importer.parseDisplayName(
          '<key>CFBundleDisplayName</key>\n\t<string>Calm IG</string>',
        ),
        'Calm IG',
      );
    });
    test(r'$(PRODUCT_NAME) gives null', () {
      expect(
        Importer.parseDisplayName(
          r'<key>CFBundleDisplayName</key><string>$(PRODUCT_NAME)</string>',
        ),
        isNull,
      );
    });
    test('missing key gives null', () {
      expect(Importer.parseDisplayName('<plist/>'), isNull);
    });
  });

  group('readProject', () {
    late Directory tmp;
    setUp(() => tmp = Directory.systemTemp.createTempSync('importer_test'));
    tearDown(() => tmp.deleteSync(recursive: true));

    test('reads a Flutter project', () async {
      final proj = '${tmp.path}/calm_ig';
      Directory('$proj/ios/Runner.xcodeproj').createSync(recursive: true);
      Directory('$proj/ios/Runner').createSync(recursive: true);
      File('$proj/ios/Runner.xcodeproj/project.pbxproj')
          .writeAsStringSync(_pbx);
      File('$proj/ios/Runner/Info.plist').writeAsStringSync(
        '<key>CFBundleDisplayName</key>\n<string>Calm IG</string>',
      );
      final info = (await Importer.readProject(proj))!;
      expect(info.name, 'Calm IG');
      expect(info.bundleId, 'com.satori.calmIg');
      expect(info.path, proj);
    });

    test('falls back to folder name without display name', () async {
      final proj = '${tmp.path}/my_app';
      Directory('$proj/ios/Runner.xcodeproj').createSync(recursive: true);
      File('$proj/ios/Runner.xcodeproj/project.pbxproj')
          .writeAsStringSync(_pbx);
      expect((await Importer.readProject(proj))!.name, 'my_app');
    });

    test('null without ios folder', () async {
      Directory('${tmp.path}/plain').createSync();
      expect(await Importer.readProject('${tmp.path}/plain'), isNull);
    });
  });
}
