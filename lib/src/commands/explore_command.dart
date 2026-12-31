import 'dart:io';

import 'package:args/args.dart';

import '../../throwback.dart';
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
    final seen = <String>{};
    final failures = <Report>[];
    for (final violation in campaign.violations) {
      if (!seen.add(violation.category!)) continue;
      failures.add(await _reduce(scenario, violation, attempts, campaign));
    }
    final count = campaign.results.length;
    final broken = campaign.violations.length;
    return {
      'status': campaign.outcome.name,
      'strict': strict,
      'scenario': scenario.id,
      'invariant': scenario.invariant,
      'cases': count,
      'maxCases': campaign.maxCases,
      if (campaign.seed != null) 'seed': campaign.seed,
      'maxShrinks': attempts,
      'timeoutMs': timeout.inMilliseconds,
      'exhausted': campaign.exhausted,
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
    Campaign campaign,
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
    final recommended = confirmation == 'confirmed' ? reduced : original;
    final report = {
      ...result.toJson(),
      'schemaVersion': 1,
      'dart': Platform.version.split(' ').first,
      'original': original.path,
      'reduced': reduced.path,
      'originalSteps': failure.trace.steps.length,
      if (campaign.seed != null) ...{
        'seed': campaign.seed,
        'maxCases': campaign.maxCases,
      },
      'originalStep': failure.step,
      'timeoutMs': timeout.inMilliseconds,
      'attempts': reduction.attempts,
      'stopped': reduction.reason,
      'confirmation': confirmation,
      'command': replayCommand(recommended.path, timeout),
    };
    writeReport(dir, report);
    return report;
  }
}
