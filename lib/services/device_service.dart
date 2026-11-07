import 'dart:convert';
import 'dart:io';

import '../models/device.dart';
import 'process_runner.dart';

/// Talks to iPhones/iPads through `xcrun devicectl`.
class DeviceService {
  DeviceService(this.runner);

  final ProcessRunner runner;

  /// All physical devices CoreDevice knows (connected or not).
  Future<List<Device>> listDevices() async {
    final json = await _jsonCommand(['list', 'devices']);
    return Device.listFromDevicectlJson(json);
  }

  /// Bundle ids of developer-installed apps on [udid].
  Future<Set<String>> installedBundleIds(String udid) async {
    final json = await _jsonCommand([
      'device',
      'info',
      'apps',
      '--device',
      udid,
    ]);
    return parseInstalledBundleIds(json);
  }

  Future<void> install(String udid, String appPath) async {
    await runner.check('/usr/bin/xcrun', [
      'devicectl',
      'device',
      'install',
      'app',
      '--device',
      udid,
      appPath,
    ]);
  }

  static Set<String> parseInstalledBundleIds(Map<String, dynamic> json) {
    final apps = (json['result']?['apps'] as List?) ?? const [];
    return {
      for (final app in apps.cast<Map<String, dynamic>>())
        if (app['bundleIdentifier'] is String)
          app['bundleIdentifier'] as String,
    };
  }

  Future<Map<String, dynamic>> _jsonCommand(List<String> args) async {
    final dir = await Directory.systemTemp.createTemp('auto_resign_devicectl');
    try {
      final out = '${dir.path}/out.json';
      await runner.check('/usr/bin/xcrun', [
        'devicectl',
        ...args,
        '--json-output',
        out,
      ]);
      return jsonDecode(await File(out).readAsString()) as Map<String, dynamic>;
    } finally {
      await dir.delete(recursive: true);
    }
  }
}
