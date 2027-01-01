import 'dart:async';
import 'dart:io';

import 'package:args/args.dart';
import 'package:args/command_runner.dart';
import 'package:path/path.dart' as p;

import '../../throwback.dart';

typedef Report = Map<String, Object?>;

String countLabel(int count, String noun) =>
    '$count $noun${count == 1 ? "" : "s"}';

int readInt(ArgResults args, String key, {int minimum = 1}) {
  final value = int.tryParse(args.option(key)!);
  if (value == null || value < minimum || value > 1000000) {
    throw FormatException('--$key must be between $minimum and 1000000');
  }
  return value;
}

abstract base class ThrowbackCommand extends Command<Report> {
  ThrowbackCommand(this._scenarios);

  final Map<String, Scenario> _scenarios;

  @override
  String get invocation =>
      'dart run throwback $name $argumentsUsage'.trimRight();

  String get argumentsUsage;

  /// A command option after the verb takes precedence over its legacy alias.
  ArgResults optionsFor(String key) =>
      argResults!.wasParsed(key) ? argResults! : globalResults!;

  late Duration timeout;

  Scenario lookup(String id) {
    final scenario = _scenarios[id];
    if (scenario == null) {
      throw const FormatException(
        'Unknown scenario. Check the project registration.',
      );
    }
    return scenario;
  }

  @override
  Future<Report> run() async {
    final args = argResults!.rest;
    if (args.length != (takesArguments ? 1 : 0)) {
      usageException('Expected $invocation.');
    }
    if (globalResults!.wasParsed('runner') &&
        !p.equals(
          globalResults!.option('runner')!,
          Platform.script.toFilePath(),
        )) {
      usageException('Choose a runner with dart run throwback.');
    }
    // Parse the timeout before reading files or running user scenarios.
    timeout = Duration(milliseconds: readInt(globalResults!, 'timeout-ms'));
    if (!globalResults!.flag('json')) return execute();
    return runZoned(
      execute,
      zoneSpecification: ZoneSpecification(
        print: (self, parent, zone, line) => stderr.writeln(line),
      ),
    );
  }

  Future<Report> execute();
}
