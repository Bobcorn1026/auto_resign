import 'dart:io';

/// Result of running an external command.
class ProcResult {
  const ProcResult(this.exitCode, this.stdout, this.stderr);

  final int exitCode;
  final String stdout;
  final String stderr;

  bool get ok => exitCode == 0;

  /// Last [lines] lines of stdout + stderr, for error messages.
  String tail([int lines = 15]) {
    final all = '$stdout\n$stderr'.trim().split('\n');
    return all.skip(all.length > lines ? all.length - lines : 0).join('\n');
  }
}

/// A command that exited non-zero.
class CommandException implements Exception {
  CommandException(this.command, this.result);

  final String command;
  final ProcResult result;

  @override
  String toString() =>
      '指令失敗（exit ${result.exitCode}）：$command\n${result.tail()}';
}

/// Runs external commands. Swapped for a fake in tests.
abstract class ProcessRunner {
  Future<ProcResult> run(
    String executable,
    List<String> args, {
    String? workingDirectory,
  });

  /// Like [run] but throws [CommandException] on a non-zero exit code.
  Future<ProcResult> check(
    String executable,
    List<String> args, {
    String? workingDirectory,
  }) async {
    final result = await run(
      executable,
      args,
      workingDirectory: workingDirectory,
    );
    if (!result.ok) {
      throw CommandException('$executable ${args.join(' ')}', result);
    }
    return result;
  }
}

/// Runs commands for real. Adds Homebrew paths to PATH because an app opened
/// from Finder does not inherit the login shell's PATH (needed for `flutter`).
class SystemProcessRunner extends ProcessRunner {
  SystemProcessRunner({this.onCommand});

  /// Called with each command line before it runs (for the log).
  final void Function(String command)? onCommand;

  static final Map<String, String> _environment = () {
    final path =
        Platform.environment['PATH'] ?? '/usr/bin:/bin:/usr/sbin:/sbin';
    return {'PATH': '/opt/homebrew/bin:/usr/local/bin:$path'};
  }();

  @override
  Future<ProcResult> run(
    String executable,
    List<String> args, {
    String? workingDirectory,
  }) async {
    onCommand?.call('$executable ${args.join(' ')}');
    final result = await Process.run(
      executable,
      args,
      workingDirectory: workingDirectory,
      environment: _environment,
    );
    return ProcResult(
      result.exitCode,
      result.stdout as String,
      result.stderr as String,
    );
  }
}
