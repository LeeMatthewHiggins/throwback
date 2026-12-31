import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:throwback/model.dart';
import 'package:throwback/throwback.dart';

import '../examples/inventory.dart' show inventory, inventoryModel;

const _start = (action: <String, Object?>{'op': 'open', 'stock': 1}, state: 1);

FiniteModel<int> _model(Iterable<ModelStep<int>> Function(int) successors) =>
    FiniteModel<int>(
      initial: const [_start],
      key: (n) => n,
      successors: successors,
      violation: (_) => null,
    );

void main() {
  final fixed = inventory(fixed: true);
  final broken = inventory(fixed: false);
  final model = inventoryModel(fixed: true);
  final buggyModel = inventoryModel(fixed: false);

  test('a counterexample replays unchanged before and after the fix', () async {
    final report = await buggyModel.check(broken);
    expect(report.outcome, Outcome.violation);
    expect(report.complete, isFalse);
    final failure = report.reproduction!;
    expect(failure.step, 3);
    expect(failure.category, 'underflow');
    final fixture = Trace.decode(
      File('examples/inventory.json').readAsStringSync(),
    );
    expect(failure.trace.toJson(), fixture.toJson());
    expect((await replay(broken, fixture)).sameFailure(failure), isTrue);
    expect((await replay(fixed, fixture)).status, Status.passed);
    expect(report.toJson()['modelCategory'], 'underflow');
  });

  test('a cycle closing exactly at the limits is fully explored', () async {
    final report = await model.check(
      fixed,
      maxStates: 3,
      maxDepth: 1,
      maxTransitions: 5,
    );
    expect(report.outcome, Outcome.passed);
    expect(report.complete, isTrue);
    expect(report.visitedStates, 3);
    expect(report.transitions, 5);
    expect(report.pendingStates, 0);
    expect(report.remainingStarts, 0);
    expect(report.reproduction, isNull);
    expect(report.toJson()['maxDepth'], 1);
    expect(report.toJson()['maxStates'], 3);
    expect(report.toJson()['maxTransitions'], 5);
  });

  test('every budget preserves evidence of unfinished work', () async {
    final limits = [
      ('Depth limit', await model.check(fixed, maxDepth: 0)),
      ('State limit', await model.check(fixed, maxStates: 2)),
      ('Transition limit', await model.check(fixed, maxTransitions: 4)),
    ];
    for (final (reason, report) in limits) {
      expect(report.outcome, Outcome.sampled);
      expect(report.reason, reason);
      expect(report.complete, isFalse);
      expect(report.pendingStates, greaterThan(0));
      expect(report.visitedStates, lessThanOrEqualTo(report.bounds.maxStates));
      expect(
        report.transitions,
        lessThanOrEqualTo(report.bounds.maxTransitions),
      );
    }
  });

  test('even infinite self-loops stop after one lookahead', () async {
    var offered = 0;
    final looping = _model((_) sync* {
      while (true) {
        offered++;
        if (offered > 6) throw StateError('unbounded generator');
        yield (action: {'op': 'wait'}, state: 1);
      }
    });
    final result = await looping.check(fixed, maxTransitions: 5);
    expect(result.outcome, Outcome.sampled);
    expect(result.visitedStates, 1);
    expect(result.transitions, 5);
    expect(offered, 6);
  });

  test('state identity uses the declared key across all starts', () async {
    final starts = FiniteModel<List<int>>(
      initial: [
        for (final n in [0, 0, 1])
          (action: {'op': 'open', 'stock': n}, state: [n]),
      ],
      key: (stock) => stock.single,
      successors: (_) => [],
      violation: (_) => null,
    );
    final full = await starts.check(fixed, maxDepth: 0);
    expect(full.complete, isTrue);
    expect(full.visitedStates, 2);
    final stopped = await starts.check(fixed, maxStates: 1);
    expect(stopped.outcome, Outcome.sampled);
    expect(stopped.remainingStarts, 1);
    expect(stopped.pendingStates, 1);
  });

  test('initial violations are checked before any transitions', () async {
    final starts = FiniteModel<int>(
      initial: const [_start],
      key: (value) => value,
      successors: (_) => throw StateError('unreachable'),
      violation: (_) => 'start',
    );
    final scenario = Scenario(
      id: 'initial',
      invariant: 'start-empty',
      run: (run) => run.check(run.steps.single['stock'] == 0, 'start'),
    );
    final report = await starts.check(scenario, maxDepth: 0);
    expect(report.outcome, Outcome.violation);
    expect(report.reproduction!.step, 1);
    expect(report.transitions, 0);
  });

  test('a different category or failure step cannot confirm a model', () async {
    for (final scenario in [
      fixed,
      Scenario(
        id: broken.id,
        invariant: broken.invariant,
        run: (run) {
          run.steps.toList();
          run.violate('other');
        },
      ),
      Scenario(
        id: broken.id,
        invariant: broken.invariant,
        run: (run) {
          run.steps.first;
          run.violate('underflow');
        },
      ),
    ]) {
      final result = await buggyModel.check(scenario);
      expect(result.outcome, Outcome.inconclusive);
      expect(result.reproduction, isNotNull);
      expect(result.modelCategory, 'underflow');
      expect(result.complete, isFalse);
    }
  });

  test(
    'cancellation, model errors and invalid actions stay inconclusive',
    () async {
      final interrupted = _model((_) => throw StateError('private data'));
      final malformed = _model((_) => [(action: {}, state: 1)]);
      final empty = FiniteModel<int>(
        initial: [],
        key: (n) => n,
        successors: (_) => [],
        violation: (_) => null,
      );
      final cancelled = await model.check(fixed, cancelled: () => true);
      expect(cancelled.reason, 'Search cancelled');
      for (final result in [
        cancelled,
        await interrupted.check(fixed),
        await malformed.check(fixed),
        await empty.check(fixed),
      ]) {
        expect(result.outcome, Outcome.inconclusive);
        expect(result.complete, isFalse);
        expect(jsonEncode(result.toJson()), isNot(contains('private data')));
      }
    },
  );

  test('invalid budgets fail before search', () {
    expect(() => model.check(fixed, maxStates: 0), throwsArgumentError);
    expect(() => model.check(fixed, maxTransitions: 0), throwsArgumentError);
    expect(() => model.check(fixed, maxDepth: -1), throwsRangeError);
    expect(() => model.check(fixed, maxDepth: maxTraceSteps), throwsRangeError);
  });
}
