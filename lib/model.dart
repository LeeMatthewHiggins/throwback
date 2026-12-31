/// Bounded, breadth-first exploration of a declared finite state model.
library;

import 'dart:collection';

import 'throwback.dart';

/// A concrete action and its destination. Initial actions select a start
/// state and appear at the beginning of every counterexample trace.
typedef ModelStep<S> = ({Step action, S state});

/// A state key must be immutable. Equal keys must have equivalent future
/// behaviour and satisfy the same invariant.
final class FiniteModel<S> {
  const FiniteModel({
    required this.initial,
    required this.key,
    required this.successors,
    required this.violation,
  });

  final List<ModelStep<S>> initial;
  final Object Function(S state) key;

  /// Yield each enabled transition. Calls and individual iterator advances
  /// must terminate. Enumeration order breaks ties between shortest paths.
  final Iterable<ModelStep<S>> Function(S state) successors;

  /// Return the failure category, or null if the state satisfies the rule.
  final String? Function(S state) violation;

  /// Check the invariant at each new state. Reproduce the first model
  /// failure against [implementation] before reporting it as a violation.
  Future<ModelReport> check(
    Scenario implementation, {
    int maxDepth = 64,
    int maxStates = 1000,
    int maxTransitions = 10000,
    bool Function()? cancelled,
  }) {
    RangeError.checkValueInInterval(maxDepth, 0, maxTraceSteps - 1, 'maxDepth');
    if (maxStates < 1) throw ArgumentError.value(maxStates, 'maxStates');
    if (maxTransitions < 1) {
      throw ArgumentError.value(maxTransitions, 'maxTransitions');
    }
    return _Search(this, implementation, (
      maxDepth: maxDepth,
      maxStates: maxStates,
      maxTransitions: maxTransitions,
    ), cancelled).run();
  }
}

typedef ModelBounds = ({int maxDepth, int maxStates, int maxTransitions});

/// Evidence applies only to the initial states, transitions and equality
/// supplied by the author. A complete search never implies an app-wide proof.
final class ModelReport {
  const ModelReport._({
    required this.outcome,
    required this.bounds,
    required this.visitedStates,
    required this.transitions,
    required this.pendingStates,
    required this.remainingStarts,
    this.reason,
    this.modelCategory,
    this.reproduction,
  });

  final Outcome outcome;
  final ModelBounds bounds;
  final int visitedStates;
  final int transitions;

  /// Discovered states whose outgoing transitions were not fully enumerated.
  /// This includes the state being expanded when the search stopped.
  final int pendingStates;
  final int remainingStarts;
  final String? reason;
  final String? modelCategory;

  /// Includes the concrete trace even if the implementation disagreed.
  final ReplayResult? reproduction;

  bool get complete => outcome == Outcome.passed;

  Map<String, Object?> toJson() => {
    'status': outcome.name,
    'complete': complete,
    'maxDepth': bounds.maxDepth,
    'maxStates': bounds.maxStates,
    'maxTransitions': bounds.maxTransitions,
    'visitedStates': visitedStates,
    'transitions': transitions,
    'pendingStates': pendingStates,
    'remainingStarts': remainingStarts,
    if (reason != null) 'reason': reason,
    if (modelCategory != null) 'modelCategory': modelCategory,
    if (reproduction != null) 'reproduction': reproduction!.toJson(),
  };
}

typedef _Witness = ({String category, Trace trace});
typedef _Node<S> = ({S state, Trace trace});

final class _Stop implements Exception {
  const _Stop(this.reason, [this.outcome = Outcome.sampled]);
  final Outcome outcome;
  final String reason;
}

final class _Search<S> {
  _Search(this.model, this.scenario, this.bounds, this.cancelled);

  final FiniteModel<S> model;
  final Scenario scenario;
  final ModelBounds bounds;
  final bool Function()? cancelled;
  final _seen = <Object>{};
  final _queue = Queue<_Node<S>>();
  int _starts = 0;
  int _transitions = 0;
  String? _modelCategory;

  ModelReport _report(
    Outcome outcome, [
    String? reason,
    ReplayResult? result,
  ]) => ModelReport._(
    outcome: outcome,
    bounds: bounds,
    visitedStates: _seen.length,
    transitions: _transitions,
    pendingStates: _queue.length,
    remainingStarts: model.initial.length - _starts,
    reason: reason,
    modelCategory: _modelCategory,
    reproduction: result,
  );

  Future<ModelReport> run() async {
    try {
      if (model.initial.isEmpty) {
        return _report(Outcome.inconclusive, 'No initial states');
      }
      final witness = _search();
      if (witness == null) return _report(Outcome.passed);
      _modelCategory = witness.category;
      final result = await replay(scenario, witness.trace, requireCheck: true);
      if (result.status != Status.violation ||
          result.category != witness.category ||
          result.step != witness.trace.steps.length) {
        return _report(
          Outcome.inconclusive,
          'Model failure did not reproduce',
          result,
        );
      }
      return _report(Outcome.violation, null, result);
    } on _Stop catch (stop) {
      return _report(stop.outcome, stop.reason);
    } on Object catch (error) {
      return _report(
        Outcome.inconclusive,
        'Model interrupted (${error.runtimeType})',
      );
    }
  }

  _Witness? _search() {
    for (final root in model.initial) {
      final failure = _visit(root, null);
      _starts++;
      if (failure != null) return failure;
    }
    while (_queue.isNotEmpty) {
      _checkCancellation();
      final node = _queue.first;
      for (final edge in model.successors(node.state)) {
        if (_transitions == bounds.maxTransitions) {
          throw const _Stop('Transition limit');
        }
        _transitions++;
        final failure = _visit(edge, node);
        if (failure != null) return failure;
      }
      _queue.removeFirst();
    }
    return null;
  }

  void _checkCancellation() {
    if (cancelled?.call() == true) {
      throw const _Stop('Search cancelled', Outcome.inconclusive);
    }
  }

  _Witness? _visit(ModelStep<S> edge, _Node<S>? parent) {
    _checkCancellation();
    final key = model.key(edge.state);
    if (_seen.contains(key)) {
      scenario.trace([edge.action]);
      return null;
    }
    final path = parent?.trace.steps ?? const <Step>[];
    if (path.length > bounds.maxDepth) throw const _Stop('Depth limit');
    if (_seen.length == bounds.maxStates) throw const _Stop('State limit');
    final trace = scenario.trace([...path, edge.action]);
    _seen.add(key);
    _queue.add((state: edge.state, trace: trace));
    final category = model.violation(edge.state);
    return category == null ? null : (category: category, trace: trace);
  }
}
