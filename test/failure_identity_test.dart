import 'dart:async';
import 'dart:convert';

import 'package:test/test.dart';
import 'package:throwback/src/failure_evidence.dart';
import 'package:throwback/src/replay_worker.dart';
import 'package:throwback/throwback.dart';

const _identity = (
  scenario: 'search',
  scenarioVersion: 1,
  invariant: 'latest-wins',
  category: 'stale-error',
);

Scenario _scenario(
  FutureOr<void> Function(Replay) run, {
  bool recordSyntheticState = false,
}) => Scenario(
  id: _identity.scenario,
  invariant: _identity.invariant,
  recordSyntheticState: recordSyntheticState,
  run: run,
);

Future<ReplayResult> _run(Scenario scenario) => replay(
  scenario,
  scenario.trace([]),
  timeout: const Duration(milliseconds: 20),
);

Map<String, Object?> _worker(ReplayResult result, int code) => {
  'schemaVersion': 1,
  ...result.toJson(),
  'path': 'case.json',
  'traceDigest': result.trace.digest,
  'cases': 1,
  'exitCode': code,
};

void main() {
  test('identity survives a new source line, step and payload', () async {
    final locations = <String>[];
    final scenario = _scenario((run) {
      for (final step in run.steps) {
        if (step['op'] != 'finish') continue;
        if (step['value'] == 'short') {
          locations.add(StackTrace.current.toString().split('\n').first);
          run.violate('stale-error', actual: step['value']);
        }
        locations.add(StackTrace.current.toString().split('\n').first);
        run.check(false, 'stale-error', actual: step['value']);
      }
    });
    final original = await replay(
      scenario,
      scenario.trace([
        {'op': 'padding'},
        {'op': 'finish', 'value': 'long synthetic value'},
      ]),
    );
    final reduced = await replay(
      scenario,
      scenario.trace([
        {'op': 'finish', 'value': 'short'},
      ]),
    );

    expect(locations.first, isNot(locations.last));
    expect(original.step, 2);
    expect(reduced.step, 1);
    expect(original.actual, isNot(reduced.actual));
    expect(original.failureIdentity, _identity);
    expect(reduced.sameFailure(original), isTrue);
    final other = await _run(_scenario((run) => run.violate('stale-success')));
    expect(other.sameFailure(original), isFalse);
  });

  test('only property violations have an identity', () async {
    final failure = await _run(_scenario((run) => run.violate('stale-error')));
    final passed = await _run(
      _scenario((run) => run.check(true, 'stale-error')),
    );
    expect(passed.status, Status.passed);
    expect(passed.failureIdentity, isNull);
    expect(passed.sameFailure(passed), isFalse);
    expect(failure.sameFailure(passed), isFalse);
    for (final scenario in [
      _scenario((run) => run.invalid('unknown action')),
      _scenario((_) => throw StateError('private setup text')),
      _scenario((_) => Completer<void>().future),
      _scenario((run) {
        try {
          run.violate('stale-error');
        } finally {
          throw StateError('private cleanup text');
        }
      }),
    ]) {
      final result = await _run(scenario);
      expect(result.status, Status.inconclusive);
      expect(result.failureIdentity, isNull);
      expect(result.sameFailure(result), isFalse);
      expect(result.sameFailure(failure), isFalse);
      expect(result.toJson(), isNot(contains('failureIdentity')));
      expect(jsonEncode(result), isNot(contains('private')));
    }
  });

  test('unsafe state stays redacted even for an opted-in scenario', () async {
    for (final value in <Object>[
      {'token': 'private'},
      Object(),
      double.nan,
      'x' * 257,
    ]) {
      final scenario = _scenario(
        (run) => run.violate('stale-error', expected: 'private', actual: value),
        recordSyntheticState: true,
      );
      final result = await _run(scenario);
      expect(observation(scenario, result), {'step': null, 'redacted': true});
    }
  });

  test('a fresh worker must report a consistent matching violation', () async {
    final failure = await _run(_scenario((run) => run.violate('stale-error')));
    String classify(int code, String output, FailureIdentity? identity) =>
        classifyReplay(
          code,
          output,
          identity,
          path: 'case.json',
          digest: failure.trace.digest,
        );
    final row = _worker(failure, 1);
    final output = jsonEncode(row);
    expect(classify(1, output, _identity), 'confirmed');
    final other = await _run(_scenario((run) => run.violate('stale-success')));
    expect(
      classify(1, jsonEncode(_worker(other, 1)), _identity),
      'different failure',
    );
    final passed = await _run(_scenario((_) {}));
    expect(
      classify(0, jsonEncode(_worker(passed, 0)), _identity),
      'did not reproduce',
    );

    expect(classify(1, output, null), 'inconclusive');
    for (final code in [-9, 0, 2, 255]) {
      expect(classify(code, output, _identity), 'inconclusive');
    }
    for (final invalid in [
      '',
      output.substring(0, output.length - 1),
      'crashed\n$output',
      for (final change in [
        {'schemaVersion': 1.0},
        {'exitCode': 2},
        {'status': 'inconclusive'},
        {'scenarioVersion': 2},
        {'failureIdentity': null},
        {'category': 'stale-success'},
        {'cases': 0},
        {'path': 'other.json'},
        {'traceDigest': null},
        {'traceDigest': 'other'},
      ])
        jsonEncode({...row, ...change}),
    ]) {
      expect(classify(1, invalid, _identity), 'inconclusive');
    }
  });
}
