import 'package:test/test.dart';
import 'package:throwback/differential.dart';
import 'package:throwback/throwback.dart';

import '../examples/differential.dart' show lowerBoundScenario;

Future<ReplayResult> _compare(void Function(Replay) body) {
  final scenario = Scenario(
    id: 'compare',
    invariant: 'same-result',
    requireCheck: true,
    run: body,
  );
  return replay(scenario, scenario.trace([]));
}

void main() {
  test('a generated mismatch shrinks and replays with a new seed', () async {
    final scenario = lowerBoundScenario(seed: 42, fixed: false);
    final report = await explore(scenario, maxCases: 2);
    expect(report.outcome, Outcome.violation);
    expect(report.results.first.status, Status.passed);
    expect(report.results.first.trace.steps.single['values'], isEmpty);
    final failure = report.violations.single;
    expect(failure.trace.steps.single['values'], hasLength(32));
    expect(failure.category, 'wrong-insertion-index');
    expect(failure.expected, 0);
    expect(failure.actual, 32);

    final reduced = (await shrink(scenario, failure)).best;
    expect(reduced.sameFailure(failure), isTrue);
    expect(reduced.expected, 0);
    expect(reduced.actual, 1);
    expect(reduced.toJson(), isNot(contains('actual')));
    final trace = Trace.decode(reduced.trace.encode());
    expect(trace.steps, [
      {
        'op': 'find',
        'values': [9],
        'target': 9,
      },
    ]);
    final reproduced = await replay(
      lowerBoundScenario(seed: 17, fixed: false),
      trace,
    );
    expect(reproduced.sameFailure(failure), isTrue);
    final fixed = lowerBoundScenario(seed: 17, fixed: true);
    expect((await replay(fixed, trace)).status, Status.passed);
    final sample = await explore(fixed, maxCases: 64);
    expect(sample.outcome, Outcome.sampled);
    expect(sample.exhausted, isFalse);
    expect(sample.checks, 64);
  });

  test('unsorted and out-of-model inputs are inconclusive', () async {
    final scenario = lowerBoundScenario(seed: 0, fixed: true);
    for (final (values, message) in [
      ([3, 1], 'Expected sorted integers'),
      (List.filled(33, 1), 'Input outside the reference domain'),
    ]) {
      final result = await replay(
        scenario,
        scenario.trace([
          {'op': 'find', 'values': values, 'target': 1},
        ]),
      );
      expect(result.status, Status.inconclusive);
      expect(result.message, message);
      expect(result.checks, 0);
    }
  });

  test('an unavailable reference skips the implementation', () async {
    var called = false;
    final result = await _compare((run) {
      run.compare<int, int>(
        3,
        category: 'mismatch',
        reference: (_) => null,
        implementation: (input) {
          called = true;
          return input;
        },
      );
    });
    expect(called, isFalse);
    expect(result.status, Status.inconclusive);
    expect(result.category, isNull);
  });

  test('a comparator can supply domain-specific equality', () async {
    final result = await _compare((run) {
      run.compare(
        0.1,
        category: 'rounding',
        reference: (_) => 0.3,
        implementation: (input) => input + 0.2,
        equals: (expected, actual) => (expected - actual).abs() < 1e-12,
      );
    });
    expect(result.status, Status.passed);
    expect(result.checks, 1);
  });

  test('exceptions on either side cannot become a discrepancy', () async {
    int broken(int input) => throw StateError('sensitive');
    int echo(int input) => input;
    for (final (reference, implementation) in [
      (broken, echo),
      (echo, broken),
    ]) {
      final result = await _compare((run) {
        run.compare(
          1,
          category: 'mismatch',
          reference: reference,
          implementation: implementation,
        );
      });
      expect(result.status, Status.inconclusive);
      expect(result.checks, 0);
      expect(result.category, isNull);
      expect(result.message, isNot(contains('sensitive')));
    }
  });
}
