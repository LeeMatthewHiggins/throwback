import 'package:args/args.dart';

import '../../throwback.dart';
import '../files.dart';
import 'throwback_command.dart';

final class SaveCommand extends ThrowbackCommand {
  SaveCommand(super.scenarios) {
    configure(argParser);
  }

  static void configure(ArgParser parser, {bool hide = false}) {
    parser
      ..addOption('name', hide: hide, help: 'Filename without extension.')
      ..addFlag(
        'dart-test',
        hide: hide,
        negatable: false,
        help: 'Include a package:test file that replays this single case.',
      )
      ..addFlag(
        'apply',
        hide: hide,
        negatable: false,
        help: 'Write the reviewed regression.',
      );
  }

  @override
  String get name => 'save';

  @override
  String get description => 'Preview a regression or write it after review.';

  @override
  String get argumentsUsage =>
      '<trace.json> --name <case> [--dart-test] [--apply]';

  @override
  Future<Report> execute() async {
    final source = argResults!.rest.single;
    final trace = loadTrace(source);
    final scenario = lookup(trace.scenario);
    if (scenario.version != trace.scenarioVersion ||
        scenario.invariant != trace.invariant) {
      throw const FormatException('Incompatible trace');
    }
    final name = optionsFor('name').option('name');
    if (name == null) {
      throw const FormatException('Specify --name for the regression');
    }
    final result = await replay(scenario, trace, timeout: timeout);
    if (result.status == Status.inconclusive) {
      return {
        'status': 'inconclusive',
        'message': 'Cannot save an incomplete replay: ${result.message}',
      };
    }
    return _save(name, trace, result.status);
  }

  Report _save(String name, Trace trace, Status status) {
    final apply = optionsFor('apply').flag('apply');
    final saved = saveRegression(
      name,
      trace,
      apply: apply,
      dartTest: optionsFor('dart-test').flag('dart-test'),
      timeout: timeout,
    );
    return {
      'status': apply ? 'saved' : 'preview',
      'replayStatus': status.name,
      'path': saved.path,
      'traceDigest': trace.digest,
      'steps': trace.steps.length,
      if (saved.testPath != null) 'testPath': saved.testPath,
      if (!apply && saved.testSource != null) 'testSource': saved.testSource,
      'message':
          '${trace.scenario} · ${trace.steps.length} steps · '
          '${apply ? "saved" : "review the source first, then repeat with --apply"}',
    };
  }
}
