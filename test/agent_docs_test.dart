import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:throwback/src/command_runner.dart';

void main() {
  const skillPath = 'skills/throwback/SKILL.md';
  const referencePath = 'tool/TOOL.md';
  final skill = File(skillPath).readAsStringSync();
  final reference = File(referencePath).readAsStringSync();
  final skillExamples = RegExp(
    r'dart run throwback ([^`\n]+)',
  ).allMatches(skill).map((match) => match[0]!).toSet();
  final runner = ThrowbackCommandRunner(const {});
  final commands = runner.commands.values.where((command) => !command.hidden);

  test('agents can find the skill and the tool reference', () {
    for (final path in ['README.md', 'AGENTS.md']) {
      final doc = File(path).readAsStringSync();
      expect(doc, contains(']($skillPath)'), reason: path);
      expect(doc, contains(']($referencePath)'), reason: path);
    }
    final metadata = skill.split('---')[1];
    expect(metadata, contains('name: throwback'));
    expect(metadata, matches(RegExp(r'description: +\S')));
    if (!Platform.isWindows) {
      expect(
        File('.agents/skills/throwback/SKILL.md').readAsStringSync(),
        skill,
      );
    }
  });

  test('skill examples use the registered commands and options', () {
    final used = <String>{};
    for (final example in skillExamples) {
      final args = runner.argParser.parse(example.split(' ').skip(3));
      used.add(args.command!.name!);
    }
    expect(used, containsAll(commands.map((command) => command.name)));
  });

  test('the tool reference covers visible options and exit codes', () {
    final parsers = [
      runner.argParser,
      for (final command in commands) command.argParser,
    ];
    for (final parser in parsers) {
      for (final option in parser.options.values) {
        if (!option.hide) expect(reference, contains('`--${option.name}`'));
      }
    }
    for (final code in [0, 1, 2, 64, 130, 143]) {
      expect(reference, contains('| `$code` |'));
    }
  });

  test('the documented runner switch reproduces the same trace', () async {
    const example =
        'dart run throwback --runner examples/buggy.dart '
        'replay examples/stale-search.json --json';
    expect(skillExamples, contains(example));
    expect(reference, contains(example));
    final result = await Process.run(
      Platform.resolvedExecutable,
      example.split(' ').skip(1).toList(),
    );
    expect(result.exitCode, 1, reason: result.stderr as String);
    final report = jsonDecode(result.stdout as String) as Map<String, Object?>;
    expect(report['status'], 'violation');
    expect(report['category'], 'stale-error');
    expect(report['step'], 4);
  });

  for (final command in commands) {
    final name = command.name;
    test('the documented $name example produces a JSON report', () async {
      final prefix = 'dart run throwback $name ';
      final line = const LineSplitter()
          .convert(reference)
          .singleWhere((line) => line.startsWith(prefix));
      final examples = {
        line,
        ...skillExamples.where((s) => s.startsWith(prefix)),
      };
      for (final example in examples) {
        final args = example.split(' ').skip(1).toList();
        // Never execute Markdown as shell code or write a regression from a test.
        expect(args, isNot(contains('--apply')));
        final result = name == 'install-skill'
            ? await _installInTempProject(args)
            : await Process.run(Platform.resolvedExecutable, args);
        expect(
          result.exitCode,
          0,
          reason: '${result.stderr}\n${result.stdout}',
        );
        final report =
            jsonDecode(result.stdout as String) as Map<String, Object?>;
        expect(report['schemaVersion'], 1);
        expect(report['exitCode'], result.exitCode);
        final expected = switch (name) {
          'install-skill' => 'installed',
          'save' => 'preview',
          _ => 'passed',
        };
        expect(report['status'], expected);
        if (name == 'explore') {
          expect(report['maxCases'], 4);
          expect(report['maxShrinks'], 50);
          expect(report['timeoutMs'], 5000);
          expect(report['strict'], isTrue);
          expect(report['exhausted'], isTrue);
          expect(report['checks'], greaterThan(0));
          expect(report['missingCoverage'], isEmpty);
        } else if (name == 'save') {
          expect(report['replayStatus'], 'passed');
        }
      }
    });
  }
}

// Exercise the packaged entry point without writing into the checkout or HOME.
Future<ProcessResult> _installInTempProject(List<String> args) {
  final dir = Directory.systemTemp.createTempSync('throwback-docs-');
  addTearDown(() => dir.deleteSync(recursive: true));
  return Process.run(
    Platform.resolvedExecutable,
    [File('bin/throwback.dart').absolute.path, ...args.skip(2)],
    workingDirectory: dir.path,
    environment: {'HOME': dir.path, 'USERPROFILE': dir.path},
  );
}
