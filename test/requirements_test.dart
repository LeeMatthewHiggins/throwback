import 'dart:convert';

import 'package:test/test.dart';
import 'package:throwback/throwback.dart';

const _early = <Step>[
  {'op': 'early'},
];
const _late = <Step>[
  {'op': 'late'},
];

Scenario _scenario(
  void Function(Replay) run, {
  bool requireCheck = false,
  Set<String> coverage = const {},
}) => Scenario(
  id: 'requests',
  invariant: 'latest-wins',
  requireCheck: requireCheck,
  requiredCoverage: coverage,
  cases: () => [_early, _late],
  run: run,
);

void main() {
  test(
    'a completed trace alone can only pass without a check requirement',
    () async {
      void consume(Replay run) => run.steps.toList();
      final legacy = _scenario(consume);
      final checked = _scenario(consume, requireCheck: true);
      final trace = legacy.trace(_early);
      expect((await replay(legacy, trace)).status, Status.passed);
      for (final result in [
        await replay(legacy, trace, requireCheck: true),
        await replay(checked, trace, requireCheck: false),
      ]) {
        expect(result.status, Status.inconclusive);
        expect(result.checks, 0);
        expect(result.message, contains('No invariant check'));
      }
    },
  );

  test(
    'each case needs its own check even if it covers the required event',
    () async {
      final scenario = _scenario((run) {
        final op = run.steps.single['op'];
        if (op == 'early') run.check(true, 'wrong-view');
        if (op == 'late') run.cover('late-reply');
      }, coverage: {'late-reply'});
      final report = await explore(scenario, requireCheck: true);
      expect(report.outcome, Outcome.inconclusive);
      expect(report.results.last.status, Status.inconclusive);
      expect(report.checks, 1);
      expect(report.missingCoverage, isEmpty);
    },
  );

  test('a failed check counts and preserves the violation identity', () async {
    final scenario = _scenario(
      (run) {
        run.steps.single;
        run.check(true, 'wrong-order');
        run.check(false, 'stale', expected: 'new', actual: 'old');
      },
      requireCheck: true,
      coverage: {'unreached'},
    );
    final report = await explore(scenario, maxCases: 1);
    expect(report.outcome, Outcome.violation);
    expect(report.missingCoverage, {'unreached'});
    final result = report.violations.single;
    expect(result.checks, 2);
    expect(result.step, 1);
    expect(result.expected, 'new');
    expect(result.actual, 'old');
    final direct = _scenario((run) {
      run.steps.single;
      run.violate('stale');
    }, requireCheck: true);
    final other = await replay(direct, result.trace);
    expect(result.sameFailure(other), isTrue);
    expect(result.toJson(), isNot(contains('actual')));
  });

  test('coverage spans cases and does not change standalone replay', () async {
    final scenario = _scenario((run) {
      final op = run.steps.single['op']! as String;
      run.cover(op);
      run.cover(op);
      run.check(op.isNotEmpty, 'empty');
    }, coverage: {'early', 'late'});
    final result = await replay(scenario, scenario.trace(_early));
    expect(result.status, Status.passed);
    expect(result.coverage, {'early'});

    final sample = await explore(scenario, maxCases: 1);
    expect(sample.outcome, Outcome.inconclusive);
    expect(sample.exhausted, isFalse);
    expect(sample.missingCoverage, {'late'});
    expect(sample.reason, 'Missing required coverage: late');

    final complete = await explore(scenario);
    expect(complete.outcome, Outcome.passed);
    expect(complete.checks, 2);
    expect(complete.coverage, {'early', 'late'});
    expect(complete.missingCoverage, isEmpty);
    expect(complete.results.last.coverage, {'late'});
    expect(() => complete.coverage.clear(), throwsUnsupportedError);
    expect(() => sample.missingCoverage.clear(), throwsUnsupportedError);
  });

  test('exhausting a list does not excuse a missing event', () async {
    final scenario = _scenario((run) {
      run.check(run.steps.isNotEmpty, 'empty');
    }, coverage: {'late-reply'});
    final report = await explore(scenario);
    expect(report.exhausted, isTrue);
    expect(report.outcome, Outcome.inconclusive);
    expect(report.missingCoverage, {'late-reply'});
  });

  test('a sample with all required events is still a sample', () async {
    final scenario = _scenario((run) {
      run.check(run.steps.isNotEmpty, 'empty');
      run.cover('z');
      run.cover('a');
    }, coverage: {'a', 'z'});
    final report = await explore(scenario, maxCases: 1);
    expect(report.outcome, Outcome.sampled);
    final result = report.results.single;
    expect(result.toJson()['coverage'], ['a', 'z']);
    expect(result.toJson()['checks'], 1);
    expect(result.trace.toJson(), isNot(contains('coverage')));
    expect(result.trace.toJson(), isNot(contains('checks')));
    expect(() => result.coverage.clear(), throwsUnsupportedError);
  });

  test(
    'undeclared labels and malformed declarations stay out of reports',
    () async {
      const secret = 'private input';
      for (final scenario in [
        _scenario((run) => run.cover(secret)),
        _scenario((_) => fail('invalid declaration'), coverage: {secret}),
        _scenario((run) => run.check(true, ' ')),
      ]) {
        final result = await replay(scenario, scenario.trace(_early));
        expect(result.status, Status.inconclusive);
        expect(jsonEncode(result.toJson()), isNot(contains(secret)));
        final report = await explore(scenario);
        expect(report.outcome, Outcome.inconclusive);
        expect(report.reason, isNot(contains(secret)));
        expect(report.missingCoverage, isEmpty);
      }
    },
  );
}
