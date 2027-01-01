import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../child.dart';
import '../files.dart';
import '../watch_loop.dart';
import 'explore_command.dart';
import 'throwback_command.dart';

final class WatchCommand extends ThrowbackCommand {
  WatchCommand(super.scenarios) {
    ExploreCommand.configure(argParser);
    argParser
      ..addMultiOption(
        'first',
        splitCommas: false,
        help: 'Replay this saved trace first. Repeat to select more.',
      )
      ..addFlag(
        'once',
        negatable: false,
        help: 'Run one cycle and exit. Required with --json.',
      );
  }

  @override
  String get name => 'watch';

  @override
  String get description =>
      'Replay recent failures, check regressions and explore after edits.';

  @override
  String get argumentsUsage => '<scenario> [options]';

  final _previous = <String>{};
  final _required = <String>{};
  final _entry = p.relative(Platform.script.toFilePath());
  late final _strict = optionsFor('strict').flag('strict');
  late final List<String> _explore;

  Set<String> get _priority => {
    ...argResults!.multiOption('first'),
    ..._previous,
  };

  @override
  Future<Report> execute() {
    final once = argResults!.flag('once');
    if (!once && globalResults!.flag('json')) {
      usageException('Choose --once to emit one JSON report.');
    }
    final cases = readInt(optionsFor('max-cases'), 'max-cases');
    final attempts = readInt(
      optionsFor('max-shrinks'),
      'max-shrinks',
      minimum: 0,
    );
    _explore = [
      'explore',
      '--max-cases',
      '$cases',
      '--max-shrinks',
      '$attempts',
      if (_strict) '--strict',
      '--',
      argResults!.rest.single,
    ];
    _required.addAll(regressionFiles());
    final loop = WatchLoop(() => [_entry, ..._priority]);
    return once ? loop.once(_verify) : loop.run(_verify, _remember);
  }

  void _remember(Report result) {
    final stages = result['stages']! as List<Report>;
    final check = stages.firstWhere((row) => row['stage'] == 'check');
    if (check['results'] case final List<Object?> rows) {
      _previous.clear();
      for (final row in rows) {
        if (row case {
          'path': final String path,
          'status': final String status,
        }) {
          _required.add(path);
          if (status == 'violation') _previous.add(path);
        }
      }
    }
    if (stages.last['failures'] case final List<Object?> failures) {
      for (final row in failures.whereType<Report>()) {
        final trace = row['confirmation'] == 'confirmed'
            ? row['reduced']
            : row['original'];
        if (trace is String) _previous.add(trace);
      }
    }
  }

  Future<Report> _verify(
    Stream<ProcessSignal>? cancellation,
    Stopwatch elapsed,
    void Function(String) notify,
  ) async {
    final stages = <Report>[];
    int? firstFailure;
    final commands = [
      for (final path in _priority) ['replay', '--', path],
      ['check'],
      _explore,
    ];
    for (final args in commands) {
      final stage = args.first;
      final step = await _step(args, cancellation);
      final path = stage == 'replay' ? args.last : null;
      stages.add({...step, 'stage': stage, if (path != null) 'path': path});
      if (step['status'] == 'violation') {
        firstFailure ??= elapsed.elapsedMilliseconds;
      }
      final label = path == null ? stage : '$stage $path';
      notify(
        "$label · ${step['status']} · ${elapsed.elapsedMilliseconds} ms · ${step['message']}",
      );
      if (_command(step) case final command?) notify(command);
    }
    final verdict = _verdict(stages);
    return {
      'scenario': argResults!.rest.single,
      'status': verdict['status'],
      if (_command(verdict) case final command?) 'command': command,
      'strict': _strict,
      'stages': stages,
      'elapsedMs': elapsed.elapsedMilliseconds,
      if (firstFailure != null) 'firstFailureMs': firstFailure,
      'message': [
        if (firstFailure != null) 'first violation in $firstFailure ms',
        verdict['message'],
      ].join(' · '),
    };
  }

  Future<Report> _step(
    List<String> args,
    Stream<ProcessSignal>? cancellation,
  ) async {
    try {
      final output = BytesBuilder(copy: false);
      final code = await runDartChild(
        [
          projectRegistration(_entry),
          '--json',
          '--timeout-ms',
          '${timeout.inMilliseconds}',
          ...args,
        ],
        output: output,
        cancellation: cancellation,
      );
      final Object? data = jsonDecode(utf8.decode(output.takeBytes()));
      final result = _checked(code, data);
      if (args.first == 'replay' && result['status'] != 'inconclusive') {
        return _validateReplay(args.last, result);
      }
      return _validateStage(args.first, result);
    } on FormatException {
      return _incomplete('Check the registration and runner output');
    } on FileSystemException {
      return _incomplete('Could not read the registration');
    } on ProcessException {
      return _incomplete('Could not launch the registration');
    }
  }

  Report _validateReplay(String path, Report result) {
    if (result['cases'] != 1 || result['path'] != path) {
      return _incomplete('Replay did not match the requested trace');
    }
    return _validateSaved('replay', result);
  }

  Report _validateStage(String stage, Report result) {
    if (result['status'] == 'inconclusive') return result;
    if (result['cases'] is! int || result['cases'] == 0) {
      return _incomplete('Missing case count');
    }
    if (stage == 'explore') {
      if (result['scenario'] != argResults!.rest.single ||
          result['strict'] != _strict ||
          (result['status'] == 'passed' && result['exhausted'] != true)) {
        return _incomplete('Exploration did not match the request');
      }
      return result;
    }
    return _validateSaved(stage, result);
  }

  Report _validateSaved(String stage, Report result) {
    if (result['status'] == 'sampled') return _incomplete('Incomplete replay');
    if (stage == 'check') {
      if (result['results'] case final List<Object?> rows) {
        final paths = rows
            .whereType<Report>()
            .map((row) => row['path'])
            .toSet();
        if (paths.length != result['cases'] || !paths.containsAll(_required)) {
          return _incomplete(
            'Regression deleted. Restore it or restart watch.',
          );
        }
      } else {
        return _incomplete('Missing regression results');
      }
    }
    return result;
  }

  Report _verdict(List<Report> stages) {
    for (final status in ['violation', 'inconclusive']) {
      for (final stage in stages) {
        if (stage['status'] == status) return stage;
      }
    }
    return stages.last;
  }
}

String? _command(Report report) {
  if (report['command'] case final String command) return command;
  if (report['failures'] case [{'command': final String command}, ...]) {
    return command;
  }
  return null;
}

Report _incomplete(String message) => {
  'status': 'inconclusive',
  'message': message,
};

Report _checked(int code, Object? data) {
  if (data is Report &&
      data['schemaVersion'] == 1 &&
      data['exitCode'] == code &&
      data['message'] is String) {
    switch ((data['status'], code)) {
      case ('violation', 1):
      case ('inconclusive', 2 || 64):
      case ('passed', 0):
      case ('sampled', 0 || 2):
        return data;
    }
  }
  return _incomplete('Unexpected runner output');
}
