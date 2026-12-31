/// Project-local runner for registered scenarios and data-only traces.
library;

import 'dart:convert';
import 'dart:io';

import 'package:args/command_runner.dart';

import 'src/command_runner.dart';
import 'src/commands/throwback_command.dart';
import 'throwback.dart';

export 'src/files.dart' show loadTrace, regressionFiles;

/// Generated from the same commands and options used during execution.
final String throwbackUsage = ThrowbackCommandRunner(const {}).usage;

/// Run the CLI for the given trusted scenario registrations. Returns an exit
/// code so the caller can finish its own cleanup before exiting.
Future<int> runThrowback(
  List<String> arguments,
  Iterable<Scenario> scenarios,
) async {
  // Usage errors can occur before a command has been parsed.
  final machine = arguments.takeWhile((arg) => arg != '--').contains('--json');
  try {
    final registry = <String, Scenario>{};
    for (final scenario in scenarios) {
      if (registry.containsKey(scenario.id)) {
        throw const FormatException('Duplicate scenario ID');
      }
      registry[scenario.id] = scenario;
    }
    final runner = ThrowbackCommandRunner(registry);
    final report = await runner.run(arguments);
    if (report == null) return 0; // The runner printed help.
    return _emit(report, machine);
  } on UsageException catch (error) {
    // The parser may quote untrusted command-line input.
    return _emit(
      {
        'status': 'inconclusive',
        'message': machine
            ? 'Invalid arguments. See dart run throwback --help.'
            : '${error.message}\n\n${error.usage}',
      },
      machine,
      code: 64,
    );
  } on FormatException catch (e) {
    // Parser errors may contain input fragments. Keep trace data out of logs.
    return _emit(
      {
        'status': 'inconclusive',
        'message': e.source == null ? e.message : 'Malformed trace JSON',
      },
      machine,
      code: 64,
    );
  } on FileSystemException {
    return _emit(
      {
        'status': 'inconclusive',
        'message': 'Could not read or write a local file',
      },
      machine,
      code: 2,
    );
  } on ProcessException {
    return _emit(
      {'status': 'inconclusive', 'message': 'Cannot start a replay worker'},
      machine,
      code: 2,
    );
  }
}

int _emit(Report report, bool machine, {int? code}) {
  final exit =
      code ??
      switch (report['status']) {
        'violation' => 1,
        'inconclusive' => 2,
        'sampled' when report['strict'] == true => 2,
        _ => 0,
      };
  if (machine) {
    final json = {'schemaVersion': 1, ...report, 'exitCode': exit};
    stdout.writeln(jsonEncode(json));
  } else {
    _writeText(report, exit);
  }
  return exit;
}

void _writeText(Report report, int exit) {
  final output = exit == 64 ? stderr.writeln : stdout.writeln;
  output("Throwback · ${report['status']} · ${report['message']}");
  if (report['failures'] case final List<Report> failures) {
    for (final row in failures) {
      output(
        "  ${row['category']} · step ${row['step']} · ${row['confirmation']}",
      );
      output("  ${row['command']}");
    }
  }
  if (report['command'] != null) output(report['command']);
  if (report['path'] != null) output(report['path']);
}
