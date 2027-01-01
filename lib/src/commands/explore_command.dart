import 'package:args/args.dart';

import '../../throwback.dart';
import '../failure_evidence.dart';
import '../files.dart';
import '../replay_worker.dart';
import 'throwback_command.dart';

final class ExploreCommand extends ThrowbackCommand {
  ExploreCommand(super.scenarios) {
    configure(argParser);
  }

  static void configure(ArgParser parser, {bool hide = false}) {
    parser
      ..addFlag(
        'strict',
        hide: hide,
        negatable: false,
        help: 'Require a check in each case and full exploration.',
      )
      ..addOption(
        'max-cases',
        hide: hide,
        defaultsTo: '100',
        help: 'Maximum cases per exploration.',
      )
      ..addOption(
        'max-shrinks',
        hide: hide,
        defaultsTo: '100',
        help: 'Maximum attempts per failure category.',
      );
  }

  @override
  String get name => 'explore';

  @override
  String get description =>
      'Try cases and reduce the first violation in each category.';

  @override
  String get argumentsUsage => '<scenario> [options]';

  @override
  Future<Report> execute() async {
    final scenario = lookup(argResults!.rest.single);
    final limit = readInt(optionsFor('max-cases'), 'max-cases');
    final attempts = readInt(
      optionsFor('max-shrinks'),
      'max-shrinks',
      minimum: 0,
    );
    final strict = optionsFor('strict').flag('strict');
    final campaign = await explore(
      scenario,
      maxCases: limit,
      timeout: timeout,
      requireCheck: strict,
    );
    final reason = strict && campaign.outcome == Outcome.sampled
        ? 'Strict exploration requires all cases to run'
        : campaign.reason;
    final count = campaign.results.length;
    final bounds = {
      'strict': strict,
      'cases': count,
      'maxCases': campaign.maxCases,
      if (campaign.seed != null) 'seed': campaign.seed,
      'maxShrinks': attempts,
      'shrinkBudgetMs': defaultShrinkBudget.inMilliseconds,
      'timeoutMs': timeout.inMilliseconds,
      'exhausted': campaign.exhausted,
    };
    final seen = <FailureIdentity>{};
    final failures = <Report>[];
    late final environment = failureEnvironment();
    for (final violation in campaign.violations) {
      if (!seen.add(violation.failureIdentity!)) continue;
      failures.add(
        await _reduce(scenario, violation, attempts, {
          ...bounds,
          ...await environment,
        }),
      );
    }
    final broken = campaign.violations.length;
    return {
      'status': campaign.outcome.name,
      'scenario': scenario.id,
      'invariant': scenario.invariant,
      ...bounds,
      'checks': campaign.checks,
      'coverage': campaign.coverage.toList()..sort(),
      'missingCoverage': campaign.missingCoverage.toList()..sort(),
      'violations': broken,
      'failures': failures,
      'message':
          '${scenario.id} · ${countLabel(count, 'case')} · ${countLabel(campaign.checks, 'check')} · ${countLabel(broken, 'violation')}'
          '${reason == null ? "" : " · $reason"}',
      if (reason != null) 'reason': reason,
    };
  }

  Future<Report> _reduce(
    Scenario scenario,
    ReplayResult failure,
    int attempts,
    Report context,
  ) async {
    final dir = artifactDirectory();
    final original = writeTrace(dir, 'original.json', failure.trace);
    final reduction = await shrink(
      scenario,
      failure,
      maxAttempts: attempts,
      timeout: timeout,
    );
    final result = reduction.best;
    final reduced = writeTrace(dir, 'reduced.json', result.trace);
    final confirmation = await confirmReplay(reduced, result, timeout);
    final useReduction = confirmation == 'confirmed';
    final originalConfirmation = useReduction
        ? null
        : await confirmReplay(original, failure, timeout);
    final recommended = switch ((confirmation, originalConfirmation)) {
      ('confirmed', _) => 'reduced',
      (_, 'confirmed') => 'original',
      _ => null,
    };
    final trace = useReduction ? reduced : original;
    final report = {
      ...(useReduction ? result : failure).toJson(),
      ...context,
      'schemaVersion': 1,
      'runner': 'dart',
      'original': original.path,
      'reduced': reduced.path,
      'originalSteps': failure.trace.steps.length,
      'originalStep': failure.step,
      'reducedSteps': result.trace.steps.length,
      'reducedStep': result.step,
      'attempts': reduction.attempts,
      'stopped': reduction.reason,
      'confirmation': confirmation,
      'originalConfirmation': originalConfirmation,
      'recommended': recommended,
      'path': trace.path,
      if (recommended == null)
        'diagnosticCommand': replayCommand(trace.path, timeout)
      else
        'command': replayCommand(trace.path, timeout),
    };
    final path = writeReport(dir, {
      ...report,
      'evidence': {
        'original': observation(scenario, failure),
        'reduced': observation(scenario, result),
      },
    });
    return {...report, 'report': path};
  }
}
