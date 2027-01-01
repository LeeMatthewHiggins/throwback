import 'dart:io';

import 'package:test/test.dart';
import 'package:throwback/throwback.dart';

import '../examples/stale_search.dart' show controlledSearch, searchScenario;

Trace _load(String name) =>
    Trace.decode(File('examples/$name.json').readAsStringSync());

void main() {
  final lateError = _load('stale-search');
  final lateSuccess = _load('stale-success');

  test(
    'a reused registration isolates both fixtures in either order',
    () async {
      final inputs = [lateSuccess, lateError];
      final originals = inputs.map((trace) => trace.encode()).toList();
      for (final guard in [false, true]) {
        final scenario = searchScenario(guard: guard);
        for (final trace in [...inputs, ...inputs.reversed]) {
          final result = await replay(scenario, trace);
          expect(result.status, guard ? Status.passed : Status.violation);
          expect(
            result.category,
            guard ? isNull : 'stale-${trace.steps.last['outcome']}',
          );
          expect(result.checks, 2);
        }
      }
      expect(inputs.map((trace) => trace.encode()), originals);
    },
  );

  test('unexpected file and socket calls cannot pass or leak data', () async {
    for (final attempt in <Future<void> Function()>[
      () async => File('private').readAsString(),
      () async => Socket.connect('127.0.0.1', 1),
    ]) {
      final scenario = Scenario(
        id: lateError.scenario,
        invariant: lateError.invariant,
        run: (run) => controlledSearch(run, attempt),
      );
      final result = await replay(scenario, lateError);
      expect(result.status, Status.inconclusive);
      expect(result.message, 'Unexpected I/O in controlled search');
    }
  });

  test(
    'exploration covers both orders and both outcomes exactly once',
    () async {
      for (final guard in [false, true]) {
        final report = await explore(searchScenario(guard: guard));
        expect(report.exhausted, isTrue);
        expect(report.outcome, guard ? Outcome.passed : Outcome.violation);
        expect(
          report.results.map((r) => r.trace.steps),
          unorderedEquals([
            for (final trace in [lateError, lateSuccess]) ...[
              trace.steps,
              [...trace.steps.take(2), trace.steps.last, trace.steps[2]],
            ],
          ]),
        );
        expect(
          report.violations.map((r) => r.category),
          guard ? isEmpty : unorderedEquals(['stale-error', 'stale-success']),
        );
      }
    },
  );

  for (final (outcome, late, staleView) in [
    ('error', lateError, 'error'),
    ('success', lateSuccess, 'dar'),
  ]) {
    final early = late.withSteps([
      ...late.steps.take(2),
      late.steps.last,
      late.steps[2],
    ]);
    for (final guard in [true, false]) {
      final controller = guard ? 'guarded' : 'buggy';
      test('$controller, A finishes first with $outcome', () async {
        final views = <String>[];
        final result = await replay(
          searchScenario(guard: guard, views: views),
          early,
        );
        expect(result.status, Status.passed, reason: result.message);
        expect(views, [guard ? 'loading' : staleView, 'dart']);
      });

      test('$controller, A finishes last with $outcome', () async {
        final views = <String>[];
        final result = await replay(
          searchScenario(guard: guard, views: views),
          late,
        );
        expect(views, ['dart', guard ? 'dart' : staleView]);
        expect(
          result.status,
          guard ? Status.passed : Status.violation,
          reason: result.message,
        );
        if (!guard) {
          expect(result.category, 'stale-$outcome');
          expect(result.step, 4);
          expect(result.expected, 'dart');
          expect(result.actual, staleView);
        }
      });
    }

    test('shrinking keeps the stale-$outcome failure replayable', () async {
      final scenario = searchScenario(guard: false);
      final padded = late.withSteps([
        {'op': 'search', 'id': 'extra', 'query': 'irrelevant'},
        {'op': 'complete', 'id': 'extra', 'outcome': 'success'},
        ...late.steps,
      ]);
      final failure = await replay(scenario, padded);
      expect(failure.category, 'stale-$outcome');
      final reduction = await shrink(scenario, failure);
      final saved = Trace.decode(reduction.best.trace.encode());
      expect(saved.steps, hasLength(4));
      final queries = saved.steps.take(2).map((s) => s['query']).toSet();
      expect(queries, hasLength(2));
      expect(queries, everyElement(hasLength(1)));
      final replayed = await replay(searchScenario(guard: false), saved);
      expect(replayed.sameFailure(failure), isTrue);
      final fixed = await replay(searchScenario(guard: true), saved);
      expect(fixed.status, Status.passed, reason: fixed.message);
    });
  }

  test('both portable inputs survive a round trip and reject truncation', () {
    for (final trace in [lateError, lateSuccess]) {
      final text = trace.encode();
      expect(Trace.decode(text).toJson(), trace.toJson());
      expect(
        () => Trace.decode(text.substring(0, text.length - 1)),
        throwsFormatException,
      );
    }
  });

  group('malformed search histories', () {
    final [a, b, completeB, completeA] = lateSuccess.steps;
    const distinct = 'Each search needs a distinct ID and query';
    final invalid = <(String, List<Step>, String)>[
      ('empty history', [], 'Incomplete search'),
      (
        'duplicate request ID',
        [
          a,
          {...b, 'id': 'A'},
        ],
        distinct,
      ),
      (
        'duplicate query',
        [
          a,
          {...b, 'query': 'dar'},
        ],
        distinct,
      ),
      ('completion before search', [completeA], 'No pending request'),
      ('duplicate completion', [b, completeB, completeB], 'No pending request'),
      ('pending request', [a, b, completeB], 'Incomplete search'),
      (
        'unknown outcome',
        [
          a,
          {...completeA, 'outcome': 'unknown'},
        ],
        'Unknown completion outcome',
      ),
      (
        'missing query',
        [
          {'op': 'search', 'id': 'A'},
        ],
        'Unknown search action',
      ),
      (
        'unknown operation',
        [
          {'op': 'skip'},
        ],
        'Unknown search action',
      ),
    ];
    for (final (name, steps, diagnostic) in invalid) {
      test('$name is inconclusive', () async {
        final result = await replay(
          searchScenario(guard: false),
          lateSuccess.withSteps(steps),
        );
        expect(result.status, Status.inconclusive);
        expect(result.category, isNull);
        expect(result.message, contains(diagnostic));
        expect(result.step, steps.isEmpty ? isNull : steps.length);
      });
    }
  });
}
