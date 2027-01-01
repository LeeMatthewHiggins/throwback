import 'dart:io';

import 'package:throwback/cli.dart';
import 'package:throwback/src/command_runner.dart';

/// Only scenario commands load the current project's trusted entry point.
Future<void> main(List<String> args) async {
  if (!ThrowbackCommandRunner(const {}).needsProject(args)) {
    exitCode = await runThrowback(args, const []);
    return;
  }
  const runner = 'tool/throwback.dart';
  if (!File(runner).existsSync()) {
    stderr.writeln(
      'Register your scenarios in $runner and run from the project root.',
    );
    exitCode = 64;
    return;
  }
  final process = await Process.start('dart', [
    runner,
    ...args,
  ], mode: ProcessStartMode.inheritStdio);
  exitCode = await process.exitCode;
}
