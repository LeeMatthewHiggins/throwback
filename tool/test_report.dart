import 'dart:convert';
import 'dart:io';

import 'package:throwback/cli.dart' show regressionFiles;
import 'package:throwback/test_events.dart';

/// Run one of this checkout's dedicated suites. Keep process diagnostics and
/// unrelated prints out of the report.
Future<void> main(List<String> args) async {
  final runner = TestRunner.values
      .where((r) => r.name == args.singleOrNull)
      .firstOrNull;
  if (runner == null) {
    stderr.writeln('Usage: dart run tool/test_report.dart dart|flutter');
    exitCode = 64;
    return;
  }
  final flutter = runner == TestRunner.flutter;
  final paths = flutter
      ? [
          '../../examples/stale-search.json',
          '../../examples/stale-success.json',
        ]
      : regressionFiles();
  ProcessResult? process;
  try {
    process = await Process.run(
      flutter ? 'flutter' : Platform.resolvedExecutable,
      flutter
          ? ['test', '--no-pub', '--machine', 'test/stale_search_test.dart']
          : ['test', '--reporter', 'json', 'test/regression_test.dart'],
      workingDirectory: flutter ? 'example/flutter' : null,
      environment: {'THROWBACK_EVENTS': '1'},
    );
  } on FormatException {
    // Truncated bytes from a crashed worker.
  } on ProcessException {
    // Missing runner. A missing stream must never count as a pass.
  }
  final report = testReport(
    const LineSplitter().convert(process?.stdout as String? ?? ''),
    runner: runner,
    runnerExitCode: process?.exitCode ?? -1,
    requiredPaths: paths,
  );
  stdout.writeln(jsonEncode(report));
  exitCode = report['exitCode'] as int;
}
