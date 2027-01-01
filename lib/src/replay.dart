import 'dart:async';

import 'generation.dart';
import 'trace.dart';

const defaultTimeout = Duration(seconds: 5);

final _coverageId = RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$');

/// A trusted registration. Create fresh application state inside [run].
final class Scenario {
  const Scenario({
    required this.id,
    required this.invariant,
    required this.run,
    this.version = 1,
    this.requireCheck = false,
    this.recordSyntheticState = false,
    this.requiredCoverage = const {},
    this.cases,
    this.verifyCases,
    this.samples,
    this.simplify,
  });

  final String id;
  final String invariant;
  final int version;
  final FutureOr<void> Function(Replay replay) run;
  final Iterable<List<Step>> Function()? cases;

  /// Optional check of the actual results after exhausting [cases].
  /// Returning false makes the campaign inconclusive unless a violation was found.
  /// This check does not run for samples, reduction or individual replays.
  final bool Function(List<ReplayResult> results)? verifyCases;

  /// Supply [samples] instead of [cases] to draw a bounded sample.
  /// Neither source is required for replay.
  final SeededCases? samples;

  /// Require at least one [Replay.check] before a replay can pass.
  final bool requireCheck;

  /// Allow the CLI to save expected and actual scalar values in the local
  /// failure report. Enable only for scenarios using synthetic state.
  final bool recordSyntheticState;

  /// Events that must occur across the cases in an exploration. Use stable
  /// identifiers here, never input data. A single replay can cover a subset.
  final Set<String> requiredCoverage;

  /// Coverage IDs start with an ASCII letter or digit and may also contain
  /// periods, underscores and hyphens. The maximum length is 128 characters.
  bool get hasValidCoverage => requiredCoverage.every(_coverageId.hasMatch);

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

/// Stable across reductions and source edits. A scenario version change
/// indicates incompatible inputs and must also prevent a match.
typedef FailureIdentity = ({
  String scenario,
  int scenarioVersion,
  String invariant,
  String category,
});

/// Results are deliberately separate from the trace so the same case can pass
/// after a fix. Keep any application values in [expected] and [actual] synthetic.
final class ReplayResult {
  ReplayResult._(
    Replay run,
    this.status,
    this.message, {
    this.category,
    this.step,
    this.expected,
    this.actual,
    Trace? failingPrefix,
  }) : trace = failingPrefix ?? run._trace,
       checks = run._checks,
       coverage = Set.unmodifiable(run._coverage);

  final Trace trace;
  final int checks;
  final Set<String> coverage;
  final Status status;
  final String message;
  final String? category;
  final int? step;
  final Object? expected;
  final Object? actual;

  FailureIdentity? get failureIdentity => status == Status.violation
      ? (
          scenario: trace.scenario,
          scenarioVersion: trace.scenarioVersion,
          invariant: trace.invariant,
          category: category!,
        )
      : null;

  bool sameFailure(ReplayResult other) {
    final identity = failureIdentity;
    return identity != null && identity == other.failureIdentity;
  }

  Map<String, Object?> toJson() => {
    'scenario': trace.scenario,
    'scenarioVersion': trace.scenarioVersion,
    'invariant': trace.invariant,
    'status': status.name,
    'steps': trace.steps.length,
    'checks': checks,
    'coverage': coverage.toList()..sort(),
    'message': message,
    if (category != null) 'category': category,
    if (failureIdentity case final identity?)
      'failureIdentity': {
        'scenario': identity.scenario,
        'scenarioVersion': identity.scenarioVersion,
        'invariant': identity.invariant,
        'category': identity.category,
      },
    if (step != null) 'step': step,
  };
}

final class _Stop implements Exception {
  const _Stop();
}

/// Consume the step stream once. Call [invalid] for impossible histories, and
/// [violate] only for a property failure on a valid execution.
final class Replay {
  Replay._(
    this._trace,
    Scenario scenario,
    bool requireCheck,
    this._allowFailurePrefix,
  ) : _requireCheck = scenario.requireCheck || requireCheck,
      _declared = Set.unmodifiable(scenario.requiredCoverage);

  final Trace _trace;
  final bool _requireCheck;
  final bool _allowFailurePrefix;
  final Set<String> _declared;
  final _coverage = <String>{};
  int _checks = 0;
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

  /// Record one evaluation of the invariant. A false condition stops the
  /// replay with the same failure identity as a direct [violate] call.
  void check(
    bool condition,
    String category, {
    Object? expected,
    Object? actual,
  }) {
    if (category.trim().isEmpty) invalid('A failure category is required');
    _checks++;
    if (!condition) violate(category, expected: expected, actual: actual);
  }

  /// Mark an event declared in [Scenario.requiredCoverage] as observed.
  void cover(String label) {
    if (!_declared.contains(label)) invalid('Undeclared coverage label');
    _coverage.add(label);
  }

  Never invalid(String reason) {
    _stopped = _incomplete(reason);
    throw const _Stop();
  }

  Never violate(String category, {Object? expected, Object? actual}) {
    if (_stopped != null) throw const _Stop();
    if (category.trim().isEmpty) invalid('A failure category is required');
    if (_consumed < _trace.steps.length && !_allowFailurePrefix) {
      _stopped = _unconsumed();
      throw const _Stop();
    }
    _stopped ??= ReplayResult._(
      this,
      Status.violation,
      'Invariant violated',
      failingPrefix: _consumed == _trace.steps.length
          ? null
          : _trace.withSteps(_trace.steps.take(_consumed).toList()),
      category: category,
      step: _step,
      expected: expected,
      actual: actual,
    );
    throw const _Stop();
  }

  ReplayResult _incomplete(String why) =>
      ReplayResult._(this, Status.inconclusive, why, step: _step);

  ReplayResult _unconsumed() => ReplayResult._(
    this,
    Status.inconclusive,
    'Unconsumed steps',
    step: _consumed + 1,
  );

  ReplayResult get _result {
    if (_stopped != null) return _stopped!;
    if (_consumed != _trace.steps.length) {
      return _unconsumed();
    }
    if (_requireCheck && _checks == 0) {
      return _incomplete('No invariant check was performed');
    }
    return ReplayResult._(this, Status.passed, 'All steps passed');
  }
}

String? _registrationError(Scenario scenario, Trace trace) {
  if (scenario.id != trace.scenario ||
      scenario.version != trace.scenarioVersion ||
      scenario.invariant != trace.invariant) {
    return 'Scenario, version or invariant mismatch';
  }
  if (!scenario.hasValidCoverage) return 'Invalid coverage declaration';
  return null;
}

/// Run an exact case. [requireCheck] can add to a scenario's requirements.
/// Exploration and shrinking can use [allowFailurePrefix] to keep generated
/// actions up to a failure. Leave this off when replaying a saved trace.
/// A single replay need not cover every declared event.
/// A zero timeout delegates timing to the test harness.
/// A timeout cannot stop synchronous code or cancel external work.
Future<ReplayResult> replay(
  Scenario scenario,
  Trace trace, {
  Duration timeout = defaultTimeout,
  bool requireCheck = false,
  bool allowFailurePrefix = false,
}) async {
  final run = Replay._(trace, scenario, requireCheck, allowFailurePrefix);
  final error = _registrationError(scenario, trace);
  if (error != null) return run._incomplete(error);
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
