import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

/// An iPhone/iPad was plugged in or unplugged.
class UsbEvent {
  const UsbEvent({
    required this.attached,
    required this.name,
    required this.serial,
  });

  final bool attached;
  final String name;

  /// UDID without dashes.
  final String serial;
}

/// macOS services implemented in `macos/Runner/*.swift`.
abstract class NativeBridge {
  Stream<UsbEvent> get usbEvents;

  /// Called when the user picks "立即續簽全部" in the menu bar.
  set onResignNow(void Function() callback);

  Future<bool> getLaunchAtLogin();
  Future<bool> setLaunchAtLogin(bool enabled);
  Future<void> notify(String title, String body);
  Future<String?> pickIpa();
  Future<void> setStatus({required bool busy, required String tooltip});

  /// Writes the stub Xcode project from the app's assets into [dir].
  Future<void> writeStubProject(String dir);
}

class ChannelNativeBridge implements NativeBridge {
  ChannelNativeBridge() {
    _system.setMethodCallHandler((call) async {
      if (call.method == 'resignNow') _onResignNow?.call();
    });
  }

  static const _system = MethodChannel('auto_resign/system');
  static const _usb = EventChannel('auto_resign/usb');

  void Function()? _onResignNow;

  @override
  late final Stream<UsbEvent> usbEvents = _usb.receiveBroadcastStream().map((
    e,
  ) {
    final m = (e as Map).cast<String, dynamic>();
    return UsbEvent(
      attached: m['event'] == 'attached',
      name: m['name'] as String? ?? '',
      serial: m['serial'] as String? ?? '',
    );
  });

  @override
  set onResignNow(void Function() callback) => _onResignNow = callback;

  @override
  Future<bool> getLaunchAtLogin() async =>
      await _system.invokeMethod<bool>('getLaunchAtLogin') ?? false;

  @override
  Future<bool> setLaunchAtLogin(bool enabled) async =>
      await _system.invokeMethod<bool>('setLaunchAtLogin', enabled) ?? false;

  @override
  Future<void> notify(String title, String body) =>
      _system.invokeMethod('notify', {'title': title, 'body': body});

  @override
  Future<String?> pickIpa() => _system.invokeMethod<String>('pickIpa');

  @override
  Future<void> setStatus({required bool busy, required String tooltip}) =>
      _system.invokeMethod('setStatus', {'busy': busy, 'tooltip': tooltip});

  @override
  Future<void> writeStubProject(String dir) async {
    const files = {
      'Stub.xcodeproj/project.pbxproj':
          'assets/stub/Stub.xcodeproj/project.pbxproj',
      'Stub/main.swift': 'assets/stub/Stub/main.swift',
    };
    for (final e in files.entries) {
      final f = File('$dir/${e.key}');
      await f.parent.create(recursive: true);
      await f.writeAsString(await rootBundle.loadString(e.value));
    }
  }
}
