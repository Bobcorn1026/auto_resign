import 'dart:convert';
import 'dart:io';

import 'package:auto_resign/models/device.dart';
import 'package:auto_resign/services/device_service.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _load(String name) =>
    jsonDecode(File('test/fixtures/$name').readAsStringSync())
        as Map<String, dynamic>;

void main() {
  group('Device.listFromDevicectlJson', () {
    final devices = Device.listFromDevicectlJson(
      _load('devicectl_devices.json'),
    );

    test('returns only physical devices', () {
      expect(devices, hasLength(2));
      expect(
        devices.map((d) => d.name),
        containsAll(['Test iPad', 'Test iPhone']),
      );
    });

    test('parses the connected iPhone', () {
      final phone = devices.firstWhere((d) => d.name == 'Test iPhone');
      expect(phone.udid, '00008101-000A1B2C3D4E5F60');
      expect(phone.connected, isTrue);
      expect(phone.transport, 'wired');
      expect(phone.developerModeEnabled, isTrue);
      expect(phone.model, 'iPhone 12 Pro');
    });

    test('parses the unavailable iPad', () {
      final pad = devices.firstWhere((d) => d.name == 'Test iPad');
      expect(pad.connected, isFalse);
      expect(pad.developerModeEnabled, isFalse);
    });

    // Xcode 27 opens the CoreDevice tunnel only when a command needs it, so a
    // plugged-in iPhone is listed as `disconnected` until then (2026-12-09).
    test('a plugged-in iPhone without a tunnel yet counts as connected', () {
      Map<String, dynamic> raw(Map<String, dynamic> connection) => {
        'result': {
          'devices': [
            {
              'properties': {
                'hardware': {
                  'reality': 'physical',
                  'udid': '00008101-000A1B2C3D4E5F60',
                },
                'state': {'name': 'Test iPhone'},
                'connection': connection,
              },
            },
          ],
        },
      };
      final wired = Device.listFromDevicectlJson(
        raw({
          'pairingState': 'paired',
          'state': 'disconnected',
          'transportType': 'wired',
        }),
      ).single;
      expect(wired.connected, isTrue);
      final unplugged = Device.listFromDevicectlJson(
        raw({'pairingState': 'paired', 'state': 'unavailable'}),
      ).single;
      expect(unplugged.connected, isFalse);
    });

    test('usbSerial strips dashes', () {
      final phone = devices.firstWhere((d) => d.name == 'Test iPhone');
      expect(phone.usbSerial, isNot(contains('-')));
      expect(phone.usbSerial, '00008101000A1B2C3D4E5F60');
    });

    test('empty json gives no devices', () {
      expect(Device.listFromDevicectlJson({}), isEmpty);
    });
  });

  test('DeviceService.parseInstalledBundleIds finds calmIg', () {
    final ids = DeviceService.parseInstalledBundleIds(
      _load('devicectl_apps.json'),
    );
    expect(ids, contains('com.satori.calmIg'));
  });
}
