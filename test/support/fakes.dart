import 'dart:async';

import 'package:auto_resign/services/native_bridge.dart';
import 'package:auto_resign/services/process_runner.dart';

typedef FakeHandler = FutureOr<ProcResult?> Function(
  String executable,
  List<String> args,
  String? workingDirectory,
);

/// Records every command; [handler] decides the result (default: exit 0, no output).
class FakeProcessRunner extends ProcessRunner {
  FakeProcessRunner([this.handler]);

  FakeHandler? handler;
  final List<List<String>> calls = [];

  @override
  Future<ProcResult> run(
    String executable,
    List<String> args, {
    String? workingDirectory,
  }) async {
    calls.add([executable, ...args]);
    final result = await handler?.call(executable, args, workingDirectory);
    return result ?? const ProcResult(0, '', '');
  }
}

class FakeNativeBridge implements NativeBridge {
  final usb = StreamController<UsbEvent>.broadcast();
  final List<(String, String)> notifications = [];
  void Function()? resignNowCallback;
  bool launchAtLogin = false;
  String? ipaToPick;

  @override
  Stream<UsbEvent> get usbEvents => usb.stream;

  @override
  set onResignNow(void Function() callback) => resignNowCallback = callback;

  @override
  Future<bool> getLaunchAtLogin() async => launchAtLogin;

  @override
  Future<bool> setLaunchAtLogin(bool enabled) async => launchAtLogin = enabled;

  @override
  Future<void> notify(String title, String body) async =>
      notifications.add((title, body));

  @override
  Future<String?> pickIpa() async => ipaToPick;

  @override
  Future<void> setStatus({required bool busy, required String tooltip}) async {}

  @override
  Future<void> writeStubProject(String dir) async {}
}
