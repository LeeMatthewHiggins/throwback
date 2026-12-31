import 'dart:io';

import 'package:throwback/cli.dart';

/// Always load the current project's trusted entry point, never a path from
/// the trace. The entry point can also run directly via dart run.
Future<void> main(List<String> args) async {
  final options = args.takeWhile((arg) => arg != '--');
  if (args.isEmpty ||
      args.first == 'help' ||
      options.contains('--help') ||
      options.contains('-h')) {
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
