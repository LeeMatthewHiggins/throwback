import 'dart:async';

import 'trace.dart';

const defaultTimeout = Duration(seconds: 5);

/// A trusted registration. Create fresh application state inside [run].
final class Scenario {
  const Scenario({
    required this.id,
    required this.invariant,
    required this.run,
    this.version = 1,
    this.cases,
    this.simplify,
  });

  final String id;
  final String invariant;
  final int version;
  final FutureOr<void> Function(Replay replay) run;
  final Iterable<List<Step>> Function()? cases;

  /// Return strictly simpler alternatives to one step, preserving its meaning.
  final Iterable<Step> Function(Step step)? simplify;

  Trace trace(List<Step> steps) => Trace(
    scenario: id,
    scenarioVersion: version,
    invariant: invariant,
    steps: steps,
  );
}

enum Status { passed, violation, inconclusive }

/// Results are deliberately separate from the trace so the same case can pass
/// after a fix. Keep any application values in [expected] and [actual] synthetic.
final class ReplayResult {
  const ReplayResult._(
    this.trace,
    this.status,
    this.message, {
    this.category,
    this.step,
    this.expected,
    this.actual,
  });

  final Trace trace;
  final Status status;
  final String message;
  final String? category;
  final int? step;
  final Object? expected;
  final Object? actual;

  bool sameFailure(ReplayResult other) =>
      status == Status.violation &&
      other.status == Status.violation &&
      trace.scenario == other.trace.scenario &&
      trace.scenarioVersion == other.trace.scenarioVersion &&
      trace.invariant == other.trace.invariant &&
      category == other.category;

  Map<String, Object?> toJson() => {
    'scenario': trace.scenario,
    'scenarioVersion': trace.scenarioVersion,
    'invariant': trace.invariant,
    'status': status.name,
    'steps': trace.steps.length,
    'message': message,
    if (category != null) 'category': category,
    if (step != null) 'step': step,
  };
}

final class _Stop implements Exception {
  const _Stop();
}

/// Consume the step stream once. Call [invalid] for impossible histories, and
/// [violate] only for a property failure on a valid execution.
final class Replay {
  Replay._(this._trace);
  final Trace _trace;
  bool _started = false;
  int _consumed = 0;
  ReplayResult? _stopped;

  Iterable<Step> get steps sync* {
    if (_started) invalid('Steps can only be consumed once');
    _started = true;
    for (final step in _trace.steps) {
      if (_stopped != null) throw const _Stop();
      _consumed++;
      yield step;
    }
  }

  int? get _step => _consumed == 0 ? null : _consumed;

  Never invalid(String reason) {
    _stopped = _incomplete(reason);
    throw const _Stop();
  }

  Never violate(String category, {Object? expected, Object? actual}) {
    if (category.trim().isEmpty) invalid('A failure category is required');
    _stopped ??= ReplayResult._(
      _trace,
      Status.violation,
      'Invariant violated',
      category: category,
      step: _step,
      expected: expected,
      actual: actual,
    );
    throw const _Stop();
  }

  ReplayResult _incomplete(String why) =>
      ReplayResult._(_trace, Status.inconclusive, why, step: _step);

  ReplayResult get _result {
    if (_stopped != null) return _stopped!;
    if (_consumed != _trace.steps.length) {
      return _incomplete('Unconsumed steps after step $_consumed');
    }
    return ReplayResult._(_trace, Status.passed, 'All steps passed');
  }
}

/// Run an exact case. A zero timeout delegates timing to the test harness.
/// A timeout cannot stop synchronous code or cancel external work.
Future<ReplayResult> replay(
  Scenario scenario,
  Trace trace, {
  Duration timeout = defaultTimeout,
}) async {
  final run = Replay._(trace);
  if (scenario.id != trace.scenario ||
      scenario.version != trace.scenarioVersion ||
      scenario.invariant != trace.invariant) {
    return run._incomplete('Scenario, version or invariant mismatch');
  }
  if (timeout.isNegative) throw ArgumentError.value(timeout, 'timeout');
  try {
    final work = Future<void>.sync(() => scenario.run(run));
    await (timeout == Duration.zero ? work : work.timeout(timeout));
  } on _Stop {
    return run._result;
  } on TimeoutException {
    return run._incomplete('Scenario timed out');
  } on Object catch (error) {
    // Exceptions may contain credentials or user input. Do not copy their text.
    return run._incomplete('Unexpected ${error.runtimeType} in scenario');
  }
  return run._result;
}
