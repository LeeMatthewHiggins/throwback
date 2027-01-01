import 'dart:async';
import 'dart:convert';

import 'package:test/test.dart';
import 'package:throwback/throwback.dart';

const _tick = <String, Object?>{'op': 'tick'};

Scenario _scenario(
  FutureOr<void> Function(Replay) run, {
  Iterable<List<Step>> Function()? cases,
  Iterable<Step> Function(Step)? simplify,
}) => Scenario(
  id: 'counter',
  invariant: 'nonnegative',
  run: run,
  cases: cases,
  simplify: simplify,
);

void _consume(Replay run) {
  run.steps.toList();
}

void main() {
  group('trace', () {
    final trace = _scenario(_consume).trace([_tick]);

    test('copies nested inputs and preserves them through JSON', () {
      final values = <Object?>[1, true, null, 'λ'];
      final original = trace.withSteps([
        {'op': 'load', 'values': values},
      ]);
      final encoded = original.encode();
      values.clear();

      final restored = Trace.decode(encoded);
      expect(restored.toJson(), original.toJson());
      expect(restored.steps.single['values'], [1, true, null, 'λ']);
      expect(() => restored.steps.clear(), throwsUnsupportedError);
      expect(() => restored.steps.single.clear(), throwsUnsupportedError);
      final frozen = restored.steps.single['values']! as List<Object?>;
      expect(() => frozen.clear(), throwsUnsupportedError);
    });

    test('rejects malformed, unsupported and ambiguous traces', () {
      for (final data in [
        {'schemaVersion': 2},
        {'schemaVersion': 1.0},
        {'scenarioVersion': 0},
        {'scenario': '  '},
        {'invariant': ''},
        {
          'steps': [null],
        },
        {
          'steps': [
            {'op': ''},
          ],
        },
        {'unknown': true},
      ]) {
        final json = jsonEncode({...trace.toJson(), ...data});
        expect(() => Trace.decode(json), throwsFormatException, reason: json);
      }
      expect(() => Trace.decode('{'), throwsFormatException);
    });

    test('limits step count, nesting and UTF-8 bytes', () {
      final excessive = List<Step>.filled(maxTraceSteps + 1, _tick);
      expect(() => trace.withSteps(excessive), throwsFormatException);
      Object? nested;
      for (var i = 0; i < 32; i++) {
        nested = [nested];
      }
      for (final argument in [nested, 'λ' * (maxTraceBytes ~/ 2)]) {
        final steps = [
          {'op': 'load', 'value': argument},
        ];
        expect(() => trace.withSteps(steps), throwsFormatException);
        final data = jsonEncode({...trace.toJson(), 'steps': steps});
        expect(() => Trace.decode(data), throwsFormatException);
      }
    });

    test('accepts only finite JSON values from a producer', () {
      for (final input in [double.nan, double.infinity, Object()]) {
        expect(
          () => trace.withSteps([
            {'op': 'load', 'value': input},
          ]),
          throwsFormatException,
        );
      }
    });
  });

  group('replay', () {
    test('rejects mismatched registrations before running any code', () async {
      var called = false;
      final scenario = _scenario((_) {
        called = true;
      });
      final valid = scenario.trace([_tick]).toJson();
      for (final mismatch in [
        {'scenario': 'other'},
        {'scenarioVersion': 2},
        {'invariant': 'other'},
      ]) {
        final trace = Trace.decode(jsonEncode({...valid, ...mismatch}));
        expect((await replay(scenario, trace)).status, Status.inconclusive);
      }
      expect(called, isFalse);
    });

    test('requires one complete pass over the steps', () async {
      for (final scenario in [
        _scenario((_) {}),
        _scenario((run) {
          run.steps.first;
        }),
        _scenario((run) {
          _consume(run);
          _consume(run);
        }),
      ]) {
        final result = await replay(scenario, scenario.trace([_tick, _tick]));
        expect(result.status, Status.inconclusive);
      }
    });

    test(
      'exact replay rejects unread input, exploration keeps the failing prefix',
      () async {
        final scenario = _scenario(
          (run) {
            run.steps.first;
            run.violate('underflow');
          },
          cases: () => [
            [_tick, _tick],
          ],
        );
        final result = await replay(scenario, scenario.trace([_tick, _tick]));
        expect(result.status, Status.inconclusive);
        expect(result.step, 2);
        expect(result.message, contains('Unconsumed'));
        final failure = (await explore(scenario)).violations.single;
        expect(failure.trace.steps, [_tick]);
        expect(
          (await replay(scenario, failure.trace)).sameFailure(failure),
          isTrue,
        );
      },
    );

    test('a cleanup violation preserves the first invalid step', () async {
      for (final category in ['second', '']) {
        final scenario = _scenario((run) {
          run.steps.first;
          try {
            run.invalid('Initial problem');
          } finally {
            run.violate(category);
          }
        });
        for (final steps in [
          [_tick],
          [_tick, _tick],
        ]) {
          final result = await replay(scenario, scenario.trace(steps));
          expect(result.status, Status.inconclusive);
          expect(result.message, 'Initial problem');
          expect(result.step, 1);
        }
      }
    });

    test('keeps violation evidence out of the replay trace', () async {
      final scenario = _scenario((run) async {
        for (final step in run.steps) {
          if (step['op'] == 'fail') {
            run.violate('underflow', expected: 0, actual: -7);
          }
        }
      });
      final trace = scenario.trace([
        _tick,
        {'op': 'fail'},
      ]);
      final result = await replay(scenario, trace);
      expect(result.status, Status.violation);
      expect(result.step, 2);
      expect(result.category, 'underflow');
      expect(result.expected, 0);
      expect(result.actual, -7);
      expect(result.trace.encode(), isNot(contains('underflow')));
      expect((await replay(_scenario(_consume), trace)).status, Status.passed);
    });

    test('invalid histories and exceptions are inconclusive', () async {
      for (final scenario in [
        _scenario((run) => run.invalid('unknown step')),
        _scenario((run) => run.violate(' ')),
        _scenario((_) => throw StateError('sensitive input')),
        _scenario((_) async => throw ArgumentError('sensitive input')),
      ]) {
        final result = await replay(scenario, scenario.trace([_tick]));
        expect(result.status, Status.inconclusive);
        expect(result.category, isNull);
        expect(jsonEncode(result.toJson()), isNot(contains('sensitive input')));
      }
    });

    test('an unresolved future is inconclusive after the timeout', () async {
      final scenario = _scenario((_) => Completer<void>().future);
      final result = await replay(
        scenario,
        scenario.trace([]),
        timeout: const Duration(milliseconds: 5),
      );
      expect(result.status, Status.inconclusive);
      expect(result.message, contains('timed out'));
    });
  });

  group('exploration', () {
    test('an absent or empty generator cannot produce a pass', () async {
      for (final scenario in [
        _scenario(_consume),
        _scenario(_consume, cases: () => []),
      ]) {
        final report = await explore(scenario);
        expect(report.outcome, Outcome.inconclusive);
        expect(report.results, isEmpty);
      }
    });

    test('distinguishes a sample from the full suite', () async {
      final scenario = _scenario(
        _consume,
        cases: () => [
          [_tick],
          [_tick, _tick],
        ],
      );
      final sample = await explore(scenario, maxCases: 1);
      expect(sample.outcome, Outcome.sampled);
      expect(sample.exhausted, isFalse);
      expect(sample.results, hasLength(1));

      final all = await explore(scenario, maxCases: 2);
      expect(all.outcome, Outcome.passed);
      expect(all.exhausted, isTrue);
      expect(all.results, hasLength(2));
    });

    test('rejects invalid budgets before generating any cases', () async {
      final scenario = _scenario(_consume, cases: () => []);
      await expectLater(explore(scenario, maxCases: 0), throwsArgumentError);
      await expectLater(
        explore(scenario, timeout: const Duration(microseconds: -1)),
        throwsArgumentError,
      );
    });

    test('collects independent failures and stops at an invalid run', () async {
      final scenario = _scenario(
        (run) {
          final action = run.steps.single['op'];
          if (action == 'bad') run.invalid('unknown action');
          run.violate(action! as String);
        },
        cases: () sync* {
          for (final op in ['a', 'b', 'bad', 'unreachable']) {
            yield [
              {'op': op},
            ];
          }
        },
      );
      final report = await explore(scenario);
      expect(report.outcome, Outcome.violation);
      expect(report.violations.map((r) => r.category), ['a', 'b']);
      expect(report.exhausted, isFalse);
      expect(report.results.last.status, Status.inconclusive);
    });

    test('an invalid generated case retains earlier results', () async {
      final scenario = _scenario(
        _consume,
        cases: () sync* {
          yield [_tick];
          yield [
            {'op': ''},
          ];
        },
      );
      final report = await explore(scenario);
      expect(report.results.single.status, Status.passed);
      expect(report.exhausted, isFalse);
      expect(report.outcome, Outcome.inconclusive);
    });
  });

  group('shrinking', () {
    test('a deletion can move underflow to a shorter prefix', () async {
      const inc = {'op': 'inc'};
      const dec = {'op': 'dec'};
      const original = [inc, dec, dec];
      final scenario = _scenario((run) {
        var count = 0;
        for (final step in run.steps) {
          count += step['op'] == 'inc' ? 1 : -1;
          run.check(count >= 0, 'underflow');
        }
      }, cases: () => [original]);
      final failure = (await explore(scenario)).violations.single;
      final reduction = await shrink(scenario, failure);
      expect(reduction.original.trace.steps, original);
      expect(reduction.best.trace.steps, [dec]);
      expect(reduction.best.step, 1);
      final exact = await replay(scenario, reduction.best.trace);
      expect(exact.sameFailure(failure), isTrue);
      final unread = await replay(scenario, scenario.trace([dec, dec]));
      expect(unread.status, Status.inconclusive);
    });

    test(
      'a throwing simplifier keeps the best case without leaking input',
      () async {
        final scenario = _scenario(
          (run) {
            for (final step in run.steps) {
              if (step['op'] == 'fail') run.violate('underflow');
            }
          },
          simplify: (_) sync* {
            throw StateError('sensitive value');
          },
        );
        final failure = await replay(
          scenario,
          scenario.trace([
            _tick,
            {'op': 'fail'},
          ]),
        );
        final result = await shrink(scenario, failure);
        expect(result.best.trace.steps, hasLength(1));
        expect(result.best.sameFailure(failure), isTrue);
        expect(result.reason, contains('StateError'));
        expect(result.reason, isNot(contains('sensitive value')));
      },
    );
    test('preserves the category across step and input reductions', () async {
      final scenario = _scenario(
        (run) {
          var failRequest = false;
          for (final step in run.steps) {
            if (step['op'] == 'fail') failRequest = true;
            if (step['op'] == 'complete') {
              run.violate(
                failRequest ? 'stale-error' : 'stale-success',
                actual: step['value'],
              );
            }
          }
        },
        simplify: (step) sync* {
          if (step['op'] == 'complete') yield {...step, 'value': 'a'};
        },
      );
      final trace = scenario.trace([
        _tick,
        {'op': 'fail'},
        {'op': 'complete', 'value': 'large payload'},
      ]);
      final failure = await replay(scenario, trace);
      final reduction = await shrink(scenario, failure);
      expect(reduction.original.trace.steps, hasLength(3));
      expect(reduction.best.trace.steps, [
        {'op': 'fail'},
        {'op': 'complete', 'value': 'a'},
      ]);
      expect(reduction.best.category, 'stale-error');
      expect(reduction.best.step, 2);
      expect(reduction.best.sameFailure(failure), isTrue);
    });

    test('a simpler input can make another step removable', () async {
      final scenario = _scenario(
        (run) {
          final steps = run.steps.toList();
          if (steps.length == 2 || steps.firstOrNull?['op'] == 'x') {
            run.violate('underflow');
          }
        },
        simplify: (step) sync* {
          if (step['op'] == 'tick') yield {'op': 'x'};
        },
      );
      final failure = await replay(scenario, scenario.trace([_tick, _tick]));
      final result = await shrink(scenario, failure);
      expect(result.reason, 'completed');
      expect(result.best.sameFailure(failure), isTrue);
      expect(result.best.trace.steps, [
        {'op': 'x'},
      ]);
    });

    test('malformed replacements cannot displace a valid failure', () async {
      final scenario = _scenario(
        (run) {
          if (run.steps.isNotEmpty) run.violate('underflow');
        },
        simplify: (_) sync* {
          yield {};
          yield {'op': 'x', 'data': double.nan};
        },
      );
      final failure = await replay(scenario, scenario.trace([_tick]));
      final reduction = await shrink(scenario, failure);
      expect(reduction.attempts, 3);
      expect(reduction.reason, 'completed');
      expect(reduction.best.trace.steps, [_tick]);
      expect(reduction.best.sameFailure(failure), isTrue);
    });

    test('an unrelated scenario cannot claim the same failure', () async {
      void fail(Replay run) => run.violate('underflow');
      final source = _scenario(fail);
      final failure = await replay(source, source.trace([]));
      for (final target in [
        Scenario(id: 'another', invariant: source.invariant, run: fail),
        Scenario(
          id: source.id,
          version: 2,
          invariant: source.invariant,
          run: fail,
        ),
        Scenario(id: source.id, invariant: 'different', run: fail),
      ]) {
        final other = await replay(target, target.trace([]));
        expect(failure.sameFailure(other), isFalse);
        await expectLater(shrink(target, failure), throwsArgumentError);
      }
    });

    test('attempt and time limits keep the last confirmed result', () async {
      final scenario = _scenario((run) {
        if (run.steps.toList().isNotEmpty) run.violate('underflow');
      });
      final failure = await replay(scenario, scenario.trace([_tick, _tick]));
      final limited = await shrink(scenario, failure, maxAttempts: 2);
      expect(limited.reason, 'attempt limit');
      expect(limited.attempts, 2);
      expect(limited.best.trace.steps, [_tick]);
      final stopped = await shrink(scenario, failure, budget: Duration.zero);
      expect(stopped.reason, 'time limit');
      expect(stopped.attempts, 0);
      expect(stopped.best, same(failure));
      await expectLater(
        shrink(scenario, failure, maxAttempts: -1),
        throwsArgumentError,
      );
    });
  });
}
