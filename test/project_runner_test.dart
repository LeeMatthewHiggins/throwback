import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:throwback/src/files.dart' show projectEntry;

typedef _Json = Map<String, Object?>;

void main() {
  final entry = File('bin/throwback.dart').absolute.path;
  const runner = "buggy runner's.dart";
  const scenario = 'search.latest-result';
  late Directory root;

  File local(String path) => File(p.join(root.path, path));

  setUp(() {
    // Stay under this package so the fixtures use its locked dependencies.
    root = Directory('.dart_tool').createTempSync('runner tests ');
    local(runner).writeAsStringSync("""
import '../../examples/buggy.dart' as demo;
Future<void> main(List<String> args) => demo.main(args);
""");
  });

  tearDown(() => root.deleteSync(recursive: true));

  Future<ProcessResult> launch(List<String> args) => Process.run(
    Platform.resolvedExecutable,
    [entry, ...args],
    workingDirectory: root.path,
  );

  test('the CLI cannot launch itself as a project runner', () {
    final launcher = File(entry).uri;
    expect(
      () => projectEntry('bin/throwback.dart', launcher),
      throwsFormatException,
    );
    expect(
      projectEntry('tool/throwback.dart', launcher),
      endsWith('throwback.dart'),
    );
  });

  test(
    'the selected registration confirms and prints a local replay',
    () async {
      final result = await launch([
        '--runner',
        runner,
        'explore',
        scenario,
        '--max-cases',
        '3',
        '--max-shrinks',
        '1',
        '--timeout-ms',
        '6000',
      ]);
      expect(result.exitCode, 1, reason: '${result.stderr}\n${result.stdout}');
      final text = result.stdout as String;
      expect(text, contains('stale-success · step 4 · confirmed'));
      final path = RegExp(r'Trace: (.+)').firstMatch(text)![1]!;
      expect(local(path).existsSync(), isTrue);
      expect(
        text,
        contains(
          "dart run 'buggy runner'\\''s.dart' replay --timeout-ms 6000 $path",
        ),
      );

      // Reproduce with the exact arguments, without evaluating shell output.
      final replay = await Process.run(Platform.resolvedExecutable, [
        'run',
        runner,
        'replay',
        '--timeout-ms',
        '6000',
        path,
      ], workingDirectory: root.path);
      expect(replay.exitCode, 1, reason: '${replay.stderr}\n${replay.stdout}');
      expect(replay.stdout, contains('stale-success at step 4'));
    },
  );

  test(
    'a literal trace name survives quotes, spaces and a leading dash',
    () async {
      const name = "--late error's.json";
      File('examples/stale-search.json').copySync(local(name).path);
      final result = await launch(['replay', '--runner', runner, '--', name]);
      expect(result.exitCode, 1, reason: '${result.stderr}\n${result.stdout}');
      expect(result.stdout, contains("replay -- '--late error'\\''s.json'"));
    },
  );

  test('runner selection stays inside the project and out of help', () async {
    const trap = 'trap.dart';
    local(trap).writeAsStringSync("""
import 'dart:io';
void main() => File('launched').createSync();
""");
    expect((await launch(['--runner', trap, 'check', '--help'])).exitCode, 0);
    for (final args in [
      ['check'],
      ['--runner', local(trap).absolute.path, 'check'],
      ['--runner', '../../tool/throwback.dart', 'check'],
      ['--runner', trap, 'install-skill'],
    ]) {
      final result = await launch(['--json', ...args]);
      expect(result.exitCode, 64, reason: args.toString());
      final report = jsonDecode(result.stdout as String) as _Json;
      expect(report['status'], 'inconclusive');
    }
    expect(local('launched').existsSync(), isFalse);
  });

  test(
    'a symlink cannot select a registration outside the project',
    () async {
      Link(
        local('external.dart').path,
      ).createSync(File('examples/buggy.dart').absolute.path);
      final result = await launch(['--runner', 'external.dart', 'check']);
      expect(result.exitCode, 64);
    },
    skip: Platform.isWindows,
  );

  test('trace data cannot choose a runner or execute a command', () async {
    final original =
        jsonDecode(File('examples/stale-search.json').readAsStringSync())
            as _Json;
    final trace = local('input.json');
    for (final (changes, code) in <(_Json, int)>[
      ({'schemaVersion': 2}, 64),
      ({'scenarioVersion': 2}, 2),
      ({'scenario': 'unknown'}, 64),
      ({'runner': runner}, 64),
      (
        {
          'steps': [
            {'op': 'exec', 'command': 'touch launched'},
          ],
        },
        2,
      ),
    ]) {
      trace.writeAsStringSync(jsonEncode({...original, ...changes}));
      final result = await launch([
        '--runner',
        runner,
        'replay',
        'input.json',
        '--json',
      ]);
      expect(result.exitCode, code, reason: result.stdout as String);
      expect(
        (jsonDecode(result.stdout as String) as _Json)['status'],
        'inconclusive',
      );
    }
    expect(local('launched').existsSync(), isFalse);
  });

  test(
    'SIGINT reaches the confirmation worker and prevents a pass',
    () async {
      local(runner).writeAsStringSync(r"""
import 'dart:async';
import 'dart:io';
import '../../examples/buggy.dart' as demo;

Future<void> main(List<String> args) async {
  if (!args.contains('replay')) return demo.main(args);
  ProcessSignal.sigint.watch().listen((_) {
    File('stopped').writeAsStringSync('$pid');
    exit(0); // A cancelled worker cannot turn the command into a pass.
  });
  File('ready').writeAsStringSync('$pid');
  Timer(const Duration(seconds: 20), () => exit(90));
}
""");
      final process = await Process.start(Platform.resolvedExecutable, [
        entry,
        '--runner',
        runner,
        'explore',
        scenario,
        '--json',
      ], workingDirectory: root.path);
      final output = process.stdout.transform(utf8.decoder).join();
      final errors = process.stderr.transform(utf8.decoder).join();
      try {
        final limit = Stopwatch()..start();
        while (!local('ready').existsSync() && limit.elapsed.inSeconds < 12) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
        expect(process.kill(ProcessSignal.sigint), isTrue);
        final code = await process.exitCode.timeout(const Duration(seconds: 6));
        expect(code, 130, reason: await errors);
        expect(await output, isEmpty);
        expect(
          local('stopped').readAsStringSync(),
          local('ready').readAsStringSync(),
        );
      } finally {
        process.kill();
      }
    },
    skip: Platform.isWindows,
  );
}
