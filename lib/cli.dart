/// A project registers trusted Dart code here. Traces contain only data.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';
import 'package:path/path.dart' as p;

import 'src/files.dart';
import 'throwback.dart';

export 'src/files.dart' show loadTrace, regressionFiles;

final _parser = ArgParser()
  ..addFlag('help', abbr: 'h', negatable: false, help: 'Show usage.')
  ..addFlag('json', negatable: false, help: 'Print a single JSON report.')
  ..addFlag(
    'strict',
    negatable: false,
    help: 'Require a check in each case and full exploration (explore only).',
  )
  ..addOption(
    'max-cases',
    defaultsTo: '100',
    help: 'Maximum generated cases per exploration.',
  )
  ..addOption(
    'max-shrinks',
    defaultsTo: '100',
    help: 'Maximum reduction attempts per failure category.',
  )
  ..addOption(
    'timeout-ms',
    defaultsTo: '5000',
    help: 'Per-case asynchronous timeout in milliseconds.',
  )
  ..addOption('name', help: 'Filename without extension for save.')
  ..addFlag(
    'apply',
    negatable: false,
    help: 'Write a reviewed regression after previewing it.',
  );

final throwbackUsage = '''Throwback • Repeatable failures for Dart and Flutter

Run from a trusted project with a tool/throwback.dart entry point.

  dart run throwback explore <scenario> [--strict]
  dart run throwback replay <trace.json>
  dart run throwback check
  dart run throwback save <trace.json> --name <case> [--apply]

${_parser.usage}''';

typedef _Json = Map<String, Object?>;

int _int(ArgResults args, String key, {int minimum = 1}) {
  final value = int.tryParse(args.option(key)!);
  if (value == null || value < minimum || value > 1000000) {
    throw FormatException('--$key must be between $minimum and 1000000');
  }
  return value;
}

/// Run the CLI for the given trusted scenario registrations. Returns an exit
/// code so the caller can finish its own cleanup before exiting.
Future<int> runThrowback(
  List<String> arguments,
  Iterable<Scenario> scenarios,
) async {
  final machine = arguments.contains('--json');
  try {
    final args = _parser.parse(arguments);
    if (args.flag('help') || arguments.isEmpty) {
      stdout.writeln(throwbackUsage);
      return 0;
    }
    final registry = <String, Scenario>{};
    for (final scenario in scenarios) {
      if (registry.containsKey(scenario.id)) {
        throw const FormatException('Duplicate scenario ID');
      }
      registry[scenario.id] = scenario;
    }
    final runner = _Runner(args, registry);
    final report = machine
        ? await runZoned(
            runner.execute,
            zoneSpecification: ZoneSpecification(
              print: (self, parent, zone, line) => stderr.writeln(line),
            ),
          )
        : await runner.execute();
    return _emit(report, machine);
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

String _count(int count, String noun) => '$count $noun${count == 1 ? "" : "s"}';

int _emit(_Json report, bool machine, {int? code}) {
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

void _writeText(_Json report, int exit) {
  final output = exit == 64 ? stderr.writeln : stdout.writeln;
  output("Throwback · ${report['status']} · ${report['message']}");
  if (report['failures'] case final List<_Json> failures) {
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

final class _Runner {
  _Runner(this.args, this.scenarios)
    : timeout = Duration(milliseconds: _int(args, 'timeout-ms'));
  final ArgResults args;
  final Duration timeout;
  final Map<String, Scenario> scenarios;

  Scenario lookup(String id) {
    final scenario = scenarios[id];
    if (scenario == null)
      throw const FormatException(
        'Unknown scenario. Check the project registration.',
      );
    return scenario;
  }

  void _validateOptions() {
    final command = args.rest.firstOrNull;
    if (command != 'save' && (args.wasParsed('name') || args.flag('apply'))) {
      throw const FormatException('--name and --apply only work with save');
    }
    if (command != 'explore' && args.flag('strict')) {
      throw const FormatException('--strict only works with explore');
    }
    if (command != 'explore' &&
        (args.wasParsed('max-cases') || args.wasParsed('max-shrinks'))) {
      throw const FormatException('Exploration budgets only work with explore');
    }
  }

  Future<_Json> execute() async {
    _validateOptions();
    return switch (args.rest) {
      ['explore', final id] => _explore(lookup(id)),
      ['replay', final file] => _replayFile(file),
      ['check'] => _check(),
      ['save', final file] => _save(file),
      _ => throw const FormatException(
        'Invalid arguments. See dart run throwback --help.',
      ),
    };
  }

  Future<_Json> _replayFile(String path) async {
    final trace = loadTrace(path);
    final result = await replay(
      lookup(trace.scenario),
      trace,
      timeout: timeout,
    );
    return {
      ...result.toJson(),
      'cases': 1,
      'message':
          '${trace.scenario} · ${result.category ?? result.message}'
          '${result.step == null ? "" : " at step ${result.step}"}',
      if (result.status == Status.violation)
        'command': _replayCommand(path, timeout),
    };
  }

  Future<_Json> _check() async {
    final files = regressionFiles();
    if (files.isEmpty)
      return {
        'status': 'inconclusive',
        'cases': 0,
        'message': 'No regression traces in test/regressions/',
      };
    final rows = <_Json>[];
    for (final path in files) {
      final row = await _replayFile(path);
      rows.add({...row, 'path': path});
    }
    final first =
        rows.where((r) => r['status'] == 'violation').firstOrNull ??
        rows.where((r) => r['status'] == 'inconclusive').firstOrNull;
    return {
      'status': first?['status'] ?? 'passed',
      'cases': rows.length,
      'results': rows,
      'message': first == null
          ? '${_count(rows.length, 'regression')} passed'
          : '${first['path']} · ${first['message']}',
      if (first?['command'] != null) 'command': first!['command'],
    };
  }

  Future<_Json> _save(String source) async {
    final trace = loadTrace(source);
    final scenario = lookup(trace.scenario);
    if (scenario.version != trace.scenarioVersion ||
        scenario.invariant != trace.invariant) {
      throw const FormatException('Incompatible trace');
    }
    final apply = args.flag('apply');
    final name = args.option('name');
    if (name == null)
      throw const FormatException('Specify --name for the regression');
    final result = await replay(scenario, trace, timeout: timeout);
    if (result.status == Status.inconclusive) {
      return {
        'status': 'inconclusive',
        'message': 'Cannot save an incomplete replay: ${result.message}',
      };
    }
    if (result.status == Status.violation &&
        (result.step ?? 0) < trace.steps.length) {
      return {
        'status': 'inconclusive',
        'message':
            'Cannot save unconsumed steps after a violation. Replay the failing prefix first.',
      };
    }
    final path = saveRegression(name, trace, apply: apply);
    return {
      'status': apply ? 'saved' : 'preview',
      'replayStatus': result.status.name,
      'path': path,
      'message':
          '${trace.scenario} · ${trace.steps.length} steps · '
          '${apply ? "saved" : "review the source first, then repeat with --apply"}',
    };
  }

  Future<_Json> _explore(Scenario scenario) async {
    final limit = _int(args, 'max-cases');
    final attempts = _int(args, 'max-shrinks', minimum: 0);
    final strict = args.flag('strict');
    final campaign = await explore(
      scenario,
      maxCases: limit,
      timeout: timeout,
      requireCheck: strict,
    );
    final reason = strict && campaign.outcome == Outcome.sampled
        ? 'Strict exploration requires all cases to run'
        : campaign.reason;
    final seen = <String>{};
    final failures = <_Json>[];
    for (final violation in campaign.violations) {
      if (!seen.add(violation.category!)) continue;
      failures.add(await _reduce(scenario, violation, attempts, campaign));
    }
    final count = campaign.results.length;
    final broken = campaign.violations.length;
    return {
      'status': campaign.outcome.name,
      'strict': strict,
      'scenario': scenario.id,
      'invariant': scenario.invariant,
      'cases': count,
      'maxCases': campaign.maxCases,
      if (campaign.seed != null) 'seed': campaign.seed,
      'maxShrinks': attempts,
      'timeoutMs': timeout.inMilliseconds,
      'exhausted': campaign.exhausted,
      'checks': campaign.checks,
      'coverage': campaign.coverage.toList()..sort(),
      'missingCoverage': campaign.missingCoverage.toList()..sort(),
      'violations': broken,
      'failures': failures,
      'message':
          '${scenario.id} · ${_count(count, 'case')} · ${_count(campaign.checks, 'check')} · ${_count(broken, 'violation')}'
          '${reason == null ? "" : " · $reason"}',
      if (reason != null) 'reason': reason,
    };
  }

  Future<_Json> _reduce(
    Scenario scenario,
    ReplayResult failure,
    int attempts,
    Campaign campaign,
  ) async {
    final dir = artifactDirectory();
    final original = writeTrace(dir, 'original.json', failure.trace);
    final reduction = await shrink(
      scenario,
      failure,
      maxAttempts: attempts,
      timeout: timeout,
    );
    final result = reduction.best;
    final reduced = writeTrace(dir, 'reduced.json', result.trace);
    final confirmation = await _confirm(reduced, result, timeout);
    final recommended = confirmation == 'confirmed' ? reduced : original;
    final report = {
      ...result.toJson(),
      'schemaVersion': 1,
      'dart': Platform.version.split(' ').first,
      'original': original.path,
      'reduced': reduced.path,
      'originalSteps': failure.trace.steps.length,
      if (campaign.seed != null) ...{
        'seed': campaign.seed,
        'maxCases': campaign.maxCases,
      },
      'originalStep': failure.step,
      'timeoutMs': timeout.inMilliseconds,
      'attempts': reduction.attempts,
      'stopped': reduction.reason,
      'confirmation': confirmation,
      'command': _replayCommand(recommended.path, timeout),
    };
    writeReport(dir, report);
    return report;
  }
}

String _entry() => p.relative(Platform.script.toFilePath());

String _shellWord(String value) => RegExp(r'^[A-Za-z0-9_./-]+$').hasMatch(value)
    ? value
    : "'${value.replaceAll("'", "'\\''")}'";

String _replayCommand(String path, Duration timeout) =>
    'dart run ${_shellWord(_entry())} replay ${_shellWord(path)}'
    '${timeout == defaultTimeout ? "" : " --timeout-ms ${timeout.inMilliseconds}"}';

/// Restart the registered Dart entry point without inheriting in-memory state.
Future<String> _confirm(
  File trace,
  ReplayResult expected,
  Duration timeout,
) async {
  final child = await Process.start(Platform.resolvedExecutable, [
    _entry(),
    'replay',
    trace.path,
    '--json',
    '--timeout-ms',
    '${timeout.inMilliseconds}',
  ]);
  final stream = child.stdout.transform(utf8.decoder).join();
  final errors = child.stderr.drain<void>();
  final code = await child.exitCode.timeout(
    timeout + const Duration(seconds: 10),
    onTimeout: () {
      child.kill(ProcessSignal.sigkill);
      return -1;
    },
  );
  await errors;
  final output = await stream;
  if (code == 0) return 'did not reproduce';
  if (code != 1) return 'inconclusive';
  try {
    final Object? row = jsonDecode(output);
    if (row is! _Json || row['status'] != 'violation') return 'inconclusive';
    return row['scenario'] == expected.trace.scenario &&
            row['scenarioVersion'] == expected.trace.scenarioVersion &&
            row['invariant'] == expected.trace.invariant &&
            row['category'] == expected.category
        ? 'confirmed'
        : 'different failure';
  } on FormatException {
    return 'inconclusive';
  }
}
