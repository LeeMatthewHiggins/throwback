/// Project-local runner for registered scenarios and data-only traces.
library;

import 'dart:convert';
import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:path/path.dart' as p;

import 'src/child.dart';
import 'src/command_runner.dart';
import 'src/commands/throwback_command.dart';
import 'src/failure_evidence.dart';
import 'src/files.dart';
import 'throwback.dart';

export 'src/files.dart' show loadTrace, regressionFiles;

/// Generated from the same commands and options used during execution.
final String throwbackUsage = ThrowbackCommandRunner(const {}).usage;

/// Launch the selected project registration for scenario commands only.
Future<int> runProject(List<String> arguments) => _run(arguments, null, null);

/// Run the CLI for the given trusted scenario registrations. Returns an exit
/// code so the caller can finish its own cleanup before exiting.
///
/// By default, check and watch discover all saved traces. Supply
/// [reviewedRegressions] to require exactly those project-relative paths
/// (using forward slashes) and their corresponding [Trace.digest] values.
Future<int> runThrowback(
  List<String> arguments,
  Iterable<Scenario> scenarios, {
  Map<String, String>? reviewedRegressions,
}) => _run(arguments, scenarios, reviewedRegressions);

Future<int> _run(
  List<String> arguments,
  Iterable<Scenario>? scenarios,
  Map<String, String>? reviewedRegressions,
) async {
  // Usage errors can occur before a command has been parsed.
  final machine = arguments.takeWhile((arg) => arg != '--').contains('--json');
  try {
    return await _execute(arguments, scenarios, machine, reviewedRegressions);
  } on Interrupted catch (signal) {
    return signal.exitCode;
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
      {'status': 'inconclusive', 'message': 'Cannot start the Dart runner'},
      machine,
      code: 2,
    );
  }
}

Future<int> _execute(
  List<String> arguments,
  Iterable<Scenario>? scenarios,
  bool machine,
  Map<String, String>? reviewedRegressions,
) async {
  final registry = <String, Scenario>{};
  for (final scenario in scenarios ?? const <Scenario>[]) {
    if (registry.containsKey(scenario.id)) {
      throw const FormatException('Duplicate scenario ID');
    }
    registry[scenario.id] = scenario;
  }
  final runner = ThrowbackCommandRunner(
    registry,
    reviewedRegressions: reviewedRegressions == null
        ? null
        : Map.unmodifiable(reviewedRegressions),
  );
  if (scenarios == null) {
    final path = runner.projectRunner(arguments);
    if (path != null) {
      return await runDartChild([
        projectEntry(path, Platform.script),
        ...arguments,
      ]);
    }
  }
  final report = await runner.run(arguments);
  if (report == null) return 0; // The runner printed help.
  return _emit(report, machine);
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
    final script = Platform.script;
    final json = {
      'schemaVersion': 1,
      'runner': 'dart',
      if (script.scheme == 'file' &&
          script.path.endsWith('.dart') &&
          p.isWithin(Directory.current.path, script.toFilePath()))
        'entryPoint': p.relative(script.toFilePath()),
      ...report,
      'exitCode': exit,
    };
    stdout.writeln(jsonEncode(json));
  } else {
    _writeText(report, exit);
  }
  return exit;
}

String _watchStage(Report row) {
  final stage = row['stage'];
  final noun = switch (stage) {
    'replay' => 'trace',
    'check' => 'regression',
    _ => 'case',
  };
  return [
    stage,
    row['status'],
    if (row['cases'] case final int cases when cases >= 0)
      countLabel(cases, noun)
    else
      'count unavailable',
    if (stage == 'replay') row['path'],
    if (stage == 'explore') ...[
      if (row['checks'] case final int checks) countLabel(checks, 'check'),
      if (row['violations'] case final int count)
        countLabel(count, 'violation'),
    ],
  ].join(' · ');
}

String _textSummary(Report report) {
  final verdict = "Throwback · ${report['status']} · ${report['message']}";
  // Only watch --once returns stages. Continuous watch reports as it runs.
  if (report['stages'] case final List<Report> stages) {
    return [
      for (final stage in stages) _watchStage(stage),
      if (report['status'] == 'passed')
        "Throwback · passed · ${report['scenario']} · ${report['elapsedMs']} ms"
      else
        verdict,
    ].join('\n');
  }
  return verdict;
}

void _writeText(Report report, int exit) {
  final output = exit == 64 ? stderr.writeln : stdout.writeln;
  output(_textSummary(report));
  if (report['failures'] case final List<Report> failures) {
    for (final row in failures) {
      output("  ${failureSummary(row)} · ${row['invariant']} failed");
      if (row['originalConfirmation'] case final String original) {
        output("  Reduction ${row['confirmation']} · original $original");
      }
      output("  Trace: ${row['path']}");
      if (row['command'] case final String command) {
        output('  $command');
      } else {
        output("  Unconfirmed diagnostic · ${row['diagnosticCommand']}");
      }
    }
  }
  if (report['command'] case final String command) {
    output(command);
  } else {
    _writeFiles(report, output);
  }
}

void _writeFiles(Report report, void Function(Object?) output) {
  if (report['path'] case final String path) {
    output(report.containsKey('traceDigest') ? '  Trace: $path' : path);
  }
  if (report['testPath'] case final String test) output('  Test: $test');
  if (report['testSource'] != null) output(report['testSource']);
}
