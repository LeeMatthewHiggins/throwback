import 'dart:convert';

import 'replay.dart';
import 'trace.dart';

const defaultShrinkBudget = Duration(seconds: 10);

/// Exhaustion applies only to the caller's finite iterable.
enum Outcome { passed, sampled, violation, inconclusive }

final class Campaign {
  Campaign._(
    List<ReplayResult> cases,
    this.exhausted,
    this._reason,
    Set<String> requiredCoverage,
    this.maxCases,
    this.seed,
  ) : results = List.unmodifiable(cases),
      checks = cases.fold(0, (total, result) => total + result.checks),
      coverage = Set.unmodifiable(cases.expand((result) => result.coverage)) {
    missingCoverage = Set.unmodifiable(requiredCoverage.difference(coverage));
  }

  final List<ReplayResult> results;
  final int maxCases;

  /// The generation seed, or null for a caller-supplied list of cases.
  final int? seed;
  final bool exhausted;
  final int checks;
  final Set<String> coverage;
  late final Set<String> missingCoverage;
  final String? _reason;

  String? get reason {
    if (_reason != null || missingCoverage.isEmpty) return _reason;
    final labels = missingCoverage.toList()..sort();
    return 'Missing required coverage: ${labels.join(', ')}';
  }

  Iterable<ReplayResult> get violations =>
      results.where((r) => r.status == Status.violation);
  Outcome get outcome {
    if (violations.isNotEmpty) return Outcome.violation;
    if (reason != null ||
        results.isEmpty ||
        results.any((r) => r.status == Status.inconclusive)) {
      return Outcome.inconclusive;
    }
    return exhausted ? Outcome.passed : Outcome.sampled;
  }
}

String? _sourceError(Scenario scenario) {
  if (scenario.cases == null && scenario.samples == null) {
    return 'No cases registered';
  }
  if (scenario.cases != null && scenario.samples != null) {
    return 'Choose either cases or samples';
  }
  return null;
}

void _validateBudget(int maxCases, Duration timeout) {
  if (timeout.isNegative) throw ArgumentError.value(timeout, 'timeout');
  if (maxCases < 1) throw ArgumentError.value(maxCases, 'maxCases');
}

String? _completionReason(Scenario scenario, List<ReplayResult> results) {
  if (results.isEmpty) return 'No cases generated';
  final verify = scenario.verifyCases;
  if (scenario.samples == null &&
      verify != null &&
      !verify(List<ReplayResult>.unmodifiable(results))) {
    return 'Completed cases failed verification';
  }
  return null;
}

/// Try at most [maxCases] cases. A finite list is read one item ahead to
/// distinguish exhaustion from a sample. Seeded cases are always a sample.
/// The generator must not block or perform I/O.
/// [requireCheck] applies to each case. Coverage is measured across cases.
Future<Campaign> explore(
  Scenario scenario, {
  int maxCases = 100,
  bool requireCheck = false,
  Duration timeout = defaultTimeout,
}) async {
  _validateBudget(maxCases, timeout);
  final results = <ReplayResult>[];
  final samples = scenario.samples;
  if (!scenario.hasValidCoverage) {
    return Campaign._(
      results,
      false,
      'Invalid coverage declaration',
      const {},
      maxCases,
      samples?.seed,
    );
  }
  final requiredCoverage = Set<String>.of(scenario.requiredCoverage);
  Campaign finish(bool exhausted, [String? reason]) => Campaign._(
    results,
    exhausted,
    reason,
    requiredCoverage,
    maxCases,
    samples?.seed,
  );

  final error = _sourceError(scenario);
  if (error != null) return finish(false, error);
  try {
    final cases = samples?.generate(maxCases) ?? scenario.cases!();
    for (final steps in cases) {
      if (results.length == maxCases) return finish(false);
      final result = await replay(
        scenario,
        scenario.trace(steps),
        allowFailurePrefix: true,
        timeout: timeout,
        requireCheck: requireCheck,
      );
      results.add(result);
      if (result.status == Status.inconclusive) {
        return finish(false, result.message);
      }
    }
    return finish(samples == null, _completionReason(scenario, results));
  } on Object catch (error) {
    return finish(false, 'Invalid generator output (${error.runtimeType})');
  }
}

final class Reduction {
  const Reduction._(this.original, this.best, this.attempts, this.reason);
  final ReplayResult original;
  final ReplayResult best;
  final int attempts;
  final String reason;
}

Iterable<List<Step>> _deletions(List<Step> steps) sync* {
  // Start with large deletions, then try removing individual actions.
  for (var width = steps.length; width > 0; width ~/= 2) {
    for (var i = 0; i + width <= steps.length; i++) {
      yield [...steps.take(i), ...steps.skip(i + width)];
    }
  }
}

Iterable<List<Step>> _candidates(Scenario scenario, Trace trace) sync* {
  final steps = trace.steps;
  yield* _deletions(steps);
  final simplify = scenario.simplify;
  if (simplify == null) return;
  for (final (index, step) in steps.indexed) {
    for (final replacement in simplify(step)) {
      yield [...steps]..[index] = replacement;
    }
  }
}

Trace? _simplerTrace(Trace best, List<Step> steps) {
  final Trace candidate;
  try {
    candidate = best.withSteps(steps);
  } on FormatException {
    return null;
  }
  if (candidate.steps.length < best.steps.length) return candidate;
  if (jsonEncode(candidate.steps).length < jsonEncode(best.steps).length) {
    return candidate;
  }
  return null;
}

void _validateReduction(
  Scenario scenario,
  ReplayResult failure,
  int maxAttempts,
  Duration budget,
  Duration timeout,
) {
  if (failure.status != Status.violation ||
      failure.trace.scenario != scenario.id ||
      failure.trace.scenarioVersion != scenario.version ||
      failure.trace.invariant != scenario.invariant) {
    throw ArgumentError('Expected a violation from this scenario');
  }
  if (maxAttempts < 0 || budget.isNegative || timeout.isNegative) {
    throw ArgumentError('Budgets must be non-negative');
  }
}

// A zero replay timeout still respects the overall reduction budget.
Duration _candidateTimeout(Duration timeout, Duration remaining) =>
    timeout == Duration.zero || remaining < timeout ? remaining : timeout;

/// Greedily reduce a violation without changing its identity. Invalid traces,
/// crashes and different violations are never accepted as improvements.
Future<Reduction> shrink(
  Scenario scenario,
  ReplayResult failure, {
  int maxAttempts = 100,
  Duration budget = defaultShrinkBudget,
  Duration timeout = defaultTimeout,
}) async {
  _validateReduction(scenario, failure, maxAttempts, budget, timeout);
  var best = failure;
  var attempts = 0;
  Reduction finish(String reason) =>
      Reduction._(failure, best, attempts, reason);
  final timer = Stopwatch()..start();
  var choices = _candidates(scenario, best.trace).iterator;
  while (attempts < maxAttempts) {
    final remaining = budget - timer.elapsed;
    if (remaining <= Duration.zero) return finish('time limit');
    final List<Step> steps;
    try {
      if (!choices.moveNext()) return finish('completed');
      steps = choices.current;
    } on Object catch (error) {
      return finish('Simplification stopped (${error.runtimeType})');
    }
    attempts++;
    final candidate = _simplerTrace(best.trace, steps);
    if (candidate == null) continue;
    final result = await replay(
      scenario,
      candidate,
      allowFailurePrefix: true,
      timeout: _candidateTimeout(timeout, remaining),
    );
    if (timer.elapsed >= budget) return finish('time limit');
    if (result.sameFailure(failure)) {
      best = result;
      // Restart with large deletions from the new best trace.
      choices = _candidates(scenario, best.trace).iterator;
    }
  }
  return finish('attempt limit');
}
