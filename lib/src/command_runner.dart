import 'package:args/args.dart';
import 'package:args/command_runner.dart';

import '../throwback.dart';
import 'commands/check_command.dart';
import 'commands/explore_command.dart';
import 'commands/install_skill_command.dart';
import 'commands/replay_command.dart';
import 'commands/save_command.dart';
import 'commands/throwback_command.dart';
import 'commands/watch_command.dart';

/// The Very Good CLI command layout, with project-owned registrations.
/// Commands return a report so text and JSON share the same exit policy.
final class ThrowbackCommandRunner extends CommandRunner<Report> {
  ThrowbackCommandRunner(
    Map<String, Scenario> scenarios, {
    Map<String, String>? reviewedRegressions,
  }) : super(
         'dart run throwback',
         'Repeatable failures for Dart and Flutter.',
       ) {
    argParser
      ..addOption(
        'runner',
        defaultsTo: 'tool/throwback.dart',
        help:
            'Trusted Dart scenario registration relative to the project root.',
      )
      ..addFlag('json', negatable: false, help: 'Print a single JSON report.')
      ..addOption(
        'timeout-ms',
        defaultsTo: '5000',
        help: 'Per-case asynchronous timeout in milliseconds.',
      );

    // Version 0.0.1 also allowed command options before the command.
    ExploreCommand.configure(argParser, hide: true);
    SaveCommand.configure(argParser, hide: true);
    addCommand(InstallSkillCommand());
    addCommand(ExploreCommand(scenarios));
    addCommand(ReplayCommand(scenarios));
    addCommand(CheckCommand(scenarios, reviewedRegressions));
    addCommand(WatchCommand(scenarios));
    addCommand(SaveCommand(scenarios));
  }

  @override
  String get usageFooter =>
      'Only scenario commands launch the selected Dart registration.';

  /// Help and installation never execute code from the current project.
  String? projectRunner(List<String> arguments) {
    // The parser can consume --help as a missing option's value.
    final options = arguments.takeWhile((arg) => arg != '--');
    if (options.contains('--help') || options.contains('-h')) return null;
    try {
      final args = parse(arguments);
      final command = args.command;
      if (command == null ||
          commands[command.name] is! ThrowbackCommand ||
          args.flag('help') ||
          command.flag('help')) {
        return null;
      }
      return args.option('runner');
    } on UsageException {
      // Let the CLI render the error using its normal text or JSON policy.
      return null;
    }
  }

  @override
  ArgResults parse(Iterable<String> args) {
    final result = super.parse(args);
    // The original flat parser accepted "throwback -- replay <file>".
    // Keep the command visible to args while treating its operands literally.
    if (result.command == null &&
        commands.containsKey(result.rest.firstOrNull)) {
      final index = result.arguments.length - result.rest.length;
      if (index > 0 && result.arguments[index - 1] == '--') {
        return super.parse([
          ...result.arguments.take(index - 1),
          result.rest.first,
          '--',
          ...result.rest.skip(1),
        ]);
      }
    }
    return result;
  }

  @override
  Future<Report?> runCommand(ArgResults topLevelResults) {
    final command = commands[topLevelResults.command?.name];
    if (command == null &&
        topLevelResults.rest.isEmpty &&
        topLevelResults.arguments.isNotEmpty &&
        !topLevelResults.flag('help')) {
      usageException('Choose a command.');
    }
    if (command != null) _validateOptions(command, topLevelResults);
    return super.runCommand(topLevelResults);
  }

  void _validateOptions(Command<Report> command, ArgResults args) {
    for (final option in argParser.options.values) {
      if (option.hide &&
          args.wasParsed(option.name) &&
          !command.argParser.options.containsKey(option.name)) {
        usageException('Unexpected option --${option.name}.');
      }
    }
  }
}
