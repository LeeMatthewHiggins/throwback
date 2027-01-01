import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:throwback/cli.dart' show regressionFiles;
import 'package:throwback/test_events.dart';
import 'package:throwback/throwback.dart';

typedef _Json = Map<String, Object?>;

const _done = {'type': 'done', 'success': true};

_Json _start(int id, int suite) => {
  'type': 'testStart',
  'test': {'id': id, 'name': 'same name', 'suiteID': suite},
};

_Json _end(int id) => {
  'type': 'testDone',
  'testID': id,
  'result': 'success',
  'skipped': false,
  'hidden': false,
};

Future<_Json> _marker(int id, {bool broken = false, String? demo}) async {
  final scenario = Scenario(
    id: 'counter',
    invariant: 'positive',
    run: (run) => run.check(!broken, 'zero', actual: 'private'),
  );
  final result = await replay(scenario, scenario.trace([]));
  late String message;
  runZoned(
    () => recordReplay(result, path: '$id.json', expectedCategory: demo),
    zoneSpecification: ZoneSpecification(
      print: (_, _, _, text) => message = text,
    ),
  );
  return {
    'testID': id,
    'type': 'print',
    'messageType': 'print',
    'message': message,
  };
}

_Json _changed(_Json event, String key, Object value) {
  final message = event['message'] as String;
  final marker = jsonDecode(message.substring('throwback:'.length)) as _Json;
  marker[key] = value;
  return {...event, 'message': 'throwback:${jsonEncode(marker)}'};
}

_Json _report(
  List<Object?> events, {
  int exit = 0,
  int suites = 1,
  TestRunner runner = TestRunner.flutter,
  Map<String, ReplayIdentity> identities = const {},
}) => testReport(
  [
    '{"type":"start","protocolVersion":"0.1.1"}',
    '{"type":"allSuites","count":$suites}',
    for (var i = 0; i < suites; i++) '{"type":"suite","suite":{"id":$i}}',
    for (final event in events) event is String ? event : jsonEncode(event),
  ],
  runner: runner,
  runnerExitCode: exit,
  requiredPaths: ['3.json'],
  requiredIdentities: identities,
);

void main() {
  const counter = (
    scenario: 'counter',
    scenarioVersion: 1,
    invariant: 'positive',
  );
  for (final runner in TestRunner.values) {
    test('$runner checks each required marker field independently', () async {
      final marker = await _marker(3);
      _Json report(_Json event, {bool pathOnly = false}) => _report(
        [_start(3, 0), event, _end(3), _done],
        runner: runner,
        identities: pathOnly ? const {} : const {'3.json': counter},
      );
      expect(report(marker)['exitCode'], 0);
      for (final change in [
        _changed(marker, 'scenario', 'timer'),
        _changed(marker, 'scenarioVersion', 2),
        _changed(marker, 'invariant', 'nonnegative'),
      ]) {
        expect(report(change, pathOnly: true)['exitCode'], 0);
        final result = report(change);
        expect(result['status'], 'inconclusive');
        expect(result['exitCode'], 2);
      }
      final broken = await _marker(3, broken: true);
      expect(report(broken)['exitCode'], 1);
      expect(report(_changed(broken, 'scenario', 'timer'))['exitCode'], 2);
    });

    test('$runner requires a regular replay for each declared rule', () async {
      final regular = [_start(3, 0), await _marker(3), _end(3)];
      _Json report([_Json? extra]) => _report(
        [
          ...regular,
          if (extra != null) ...[_start(4, 0), extra, _end(4)],
          _done,
        ],
        runner: runner,
        identities: const {'4.json': counter},
      );
      expect(report()['exitCode'], 2);
      expect(
        report(await _marker(4, broken: true, demo: 'zero'))['exitCode'],
        2,
      );
      expect(report(await _marker(4))['exitCode'], 0);
    });

    test('$runner honors skip notifications even after success', () async {
      final marker = await _marker(3);
      final skip = {
        'type': 'print',
        'testID': 3,
        'messageType': 'skip',
        'message': 'skipped by test',
      };
      for (final skipped in [true, false]) {
        final report = _report([
          _start(3, 0),
          marker,
          skip,
          {..._end(3), 'skipped': skipped},
          _done,
        ], runner: runner);
        expect(report['status'], 'inconclusive');
        expect(report['exitCode'], 2);
        expect(report['results'], isEmpty);
      }
      final control = _report([
        _start(3, 0),
        marker,
        _end(3),
        _done,
      ], runner: runner);
      expect(control['status'], 'passed');
      expect(control['exitCode'], 0);
    });

    test('$runner keeps a violation from a different test', () async {
      final report = _report([
        _start(3, 0),
        _start(4, 0),
        {'type': 'print', 'testID': 4, 'messageType': 'skip', 'message': ''},
        await _marker(3, broken: true),
        _end(4),
        _end(3),
        _done,
      ], runner: runner);
      expect(report['status'], 'violation');
      expect(report['exitCode'], 1);
    });
  }

  test('Dart test links all saved regressions in one JSON report', () async {
    final run = await Process.run(Platform.resolvedExecutable, [
      'tool/test_report.dart',
      'dart',
    ]);
    expect(run.exitCode, 0, reason: '${run.stderr}\n${run.stdout}');
    final report = jsonDecode(run.stdout as String) as _Json;
    expect(report['runner'], 'dart test');
    expect(report['status'], 'passed');
    expect(report['exitCode'], 0);
    final rows = (report['results'] as List<Object?>).cast<_Json>();
    expect(rows.map((r) => r['path']), unorderedEquals(regressionFiles()));
    expect(rows.map((r) => r['suiteID']), everyElement(isA<int>()));
    expect(rows.map((r) => r['testID']), everyElement(isA<int>()));
  });

  test('interleaved suites and duplicate names use opaque IDs', () async {
    final report = _report([
      '',
      '[{"event":"test.startedProcess","params":{"vmServiceUri":null}}]',
      _start(3, 0),
      _start(4, 1),
      await _marker(4, broken: true, demo: 'zero'),
      await _marker(3),
      _end(3),
      _end(4),
      _done,
    ], suites: 2);
    expect(report['status'], 'passed');
    expect(report['cases'], 1);
    expect(report['runner'], 'flutter test');
    final replay = (report['results'] as List<Object?>).single as _Json;
    final demo = (report['demonstrations'] as List<Object?>).single as _Json;
    expect(
      [replay['suiteID'], replay['testID'], replay['path']],
      [0, 3, '3.json'],
    );
    expect([demo['suiteID'], demo['testID'], demo['path']], [1, 4, '4.json']);
    expect((demo['failureIdentity'] as _Json)['category'], 'zero');
    expect(jsonEncode(report), isNot(contains('private')));
  });

  test('a genuine violation survives a failing test assertion', () async {
    final report = _report([
      _start(3, 0),
      await _marker(3, broken: true),
      {'type': 'error', 'testID': 3, 'isFailure': true, 'error': 'private'},
      {..._end(3), 'result': 'failure'},
      {..._done, 'success': false},
    ], exit: 1);
    expect(report['status'], 'violation');
    expect(report['exitCode'], 1);
    expect(jsonEncode(report), isNot(contains('private')));
  });

  test(
    'an expected failure must match and cannot replace a required test',
    () async {
      final regular = [_start(3, 0), await _marker(3), _end(3)];
      _Json withDemo(_Json marker) =>
          _report([...regular, _start(4, 0), marker, _end(4), _done]);
      final wrongBug = await _marker(4, broken: true, demo: 'other');
      expect(withDemo(wrongBug)['exitCode'], 1);
      expect(withDemo(await _marker(4, demo: 'zero'))['exitCode'], 2);
      expect(
        _report([_start(4, 0), await _marker(4), _end(4), _done])['exitCode'],
        2,
      );
    },
  );

  test(
    'truncation, duplicate IDs, skips and worker errors cannot pass',
    () async {
      final start = _start(3, 0);
      final marker = await _marker(3);
      final end = _end(3);
      const error = {'type': 'error', 'testID': 3, 'error': 'private'};
      for (final events in <List<Object?>>[
        [start, marker, end],
        for (final (key, value) in [
          ('schemaVersion', '1.0'),
          ('scenarioVersion', '0'),
        ])
          [
            start,
            {
              ...marker,
              'message': (marker['message'] as String).replaceFirst(
                '"$key":1',
                '"$key":$value',
              ),
            },
            end,
            _done,
          ],
        [start, marker, _done],
        [start, marker, end, '{"type":"do'],
        [start, marker, end, _done, 'console prose'],
        [start, start, marker, end, _done],
        [start, marker, marker, end, _done],
        [start, marker, end, error, _done],
        [
          start,
          marker,
          {...end, 'skipped': true},
          _done,
        ],
        [
          start,
          marker,
          {...end, 'retried': true},
          _done,
        ],
        [
          start,
          marker,
          {...end, 'result': 'error'},
          _done,
        ],
        [
          start,
          marker,
          end,
          {..._done, 'success': false},
        ],
        [
          start,
          {...marker, 'message': 'throwback:{"schemaVersion":2}'},
          end,
          _done,
        ],
      ]) {
        final report = _report(events);
        expect(report['status'], 'inconclusive', reason: events.toString());
        expect(report['exitCode'], 2);
      }
      for (final result in [marker, await _marker(3, broken: true)]) {
        final crash = _report([start, result, end, _done], exit: -9);
        expect(crash['status'], 'inconclusive');
        expect(crash['exitCode'], 2);
      }
    },
  );
}
