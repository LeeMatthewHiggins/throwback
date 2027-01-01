import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:throwback/throwback.dart';

typedef _Json = Map<String, Object?>;

_Json _readReport(Directory root, _Json row) {
  final file = File(p.join(root.path, row['report'] as String));
  final data = file.readAsStringSync();
  expect(() => Trace.decode(data), throwsFormatException);
  return jsonDecode(data) as _Json;
}

void _checkSearchEvidence(Directory root, _Json row) {
  final report = _readReport(root, row);
  expect(row, isNot(contains('evidence')));
  expect(report['failureIdentity'], {
    'scenario': 'search.latest-result',
    'scenarioVersion': 1,
    'invariant': 'latest-success-remains-visible',
    'category': row['category'],
  });
  expect(report['runner'], 'dart');
  expect(report['dart'], Platform.version.split(' ').first);
  expect(report['flutter'], '3.44.4');
  expect(report, contains('revision'));
  expect(report['cases'], 4);
  expect(report['maxCases'], 100);
  expect(report['maxShrinks'], 100);
  expect(report['timeoutMs'], 5000);
  expect(report['shrinkBudgetMs'], 10000);
  expect(report['exhausted'], isTrue);
  final evidence = report['evidence']! as _Json;
  for (final name in ['original', 'reduced']) {
    final file = File(p.join(root.path, row[name] as String));
    final trace = Trace.decode(file.readAsStringSync());
    expect(evidence[name], {
      'step': 4,
      'redacted': false,
      'expected': trace.steps[1]['query'],
      'actual': row['category'] == 'stale-error'
          ? 'error'
          : trace.steps[0]['query'],
    });
  }
}

void main() {
  late Directory root;
  late File trace;
  const scenario = 'search.latest-result';
  final guarded = File('tool/throwback.dart').absolute.path;
  final buggy = File('examples/buggy.dart').absolute.path;
  final leaky = File('test/fixtures/leaky_state.dart').absolute.path;

  setUp(() {
    root = Directory.systemTemp.createTempSync('throwback test ');
    trace = File(
      'examples/stale-search.json',
    ).copySync(p.join(root.path, 'case one.json'));
  });

  tearDown(() {
    root.deleteSync(recursive: true);
  });

  Future<_Json> cli(
    List<String> arguments, {
    bool broken = false,
    String? entry,
    int code = 0,
  }) async {
    final result = await Process.run(Platform.resolvedExecutable, [
      entry ?? (broken ? buggy : guarded),
      ...arguments,
      '--json',
    ], workingDirectory: root.path);
    expect(result.exitCode, code, reason: '${result.stderr}\n${result.stdout}');
    final json = jsonDecode(result.stdout as String) as _Json;
    expect(json['schemaVersion'], 1);
    expect(json['exitCode'], code);
    return json;
  }

  for (final (status, limit, code) in [
    ('passed', 4, 0),
    ('sampled', 3, 0),
    ('inconclusive', 2, 2),
    ('violation', 4, 1),
  ]) {
    test('published $status example agrees with the CLI', () async {
      final file = File('doc/results/$status.json');
      final example = jsonDecode(file.readAsStringSync()) as _Json;
      final broken = status == 'violation';
      final report = await cli(
        [
          'explore',
          scenario,
          '--max-cases',
          '$limit',
          if (status != 'sampled') '--strict',
        ],
        broken: broken,
        code: code,
      );
      expect(report['status'], status);
      expect(
        example['entryPoint'],
        broken ? 'examples/buggy.dart' : 'tool/throwback.dart',
      );
      for (final key in [
        'schemaVersion',
        'runner',
        'scenario',
        'status',
        'cases',
        'strict',
        'maxCases',
        'maxShrinks',
        'timeoutMs',
        'exhausted',
        'checks',
        'missingCoverage',
        'violations',
        'exitCode',
      ]) {
        expect(report[key], example[key], reason: key);
      }
    });
  }

  test('command help works without a project entry point', () async {
    Future<String> help(List<String> args) async {
      final result = await Process.run(Platform.resolvedExecutable, [
        File('bin/throwback.dart').absolute.path,
        ...args,
      ], workingDirectory: root.path);
      expect(result.exitCode, 0, reason: result.stderr as String);
      return result.stdout as String;
    }

    final explore = await help(['explore', '--help']);
    expect(explore, contains('explore <scenario>'));
    expect(explore, contains('--strict'));
    expect(explore, isNot(contains('--apply')));
    final save = await help(['help', 'save']);
    expect(save, contains('--apply'));
    expect(save, isNot(contains('--strict')));
  });

  test('legacy option order still respects command boundaries', () async {
    final report = await cli([
      '--max-cases',
      '4',
      '--strict',
      'explore',
      scenario,
      '--timeout-ms',
      '6000',
    ]);
    expect(report['status'], 'passed');
    expect(report['maxCases'], 4);
    expect(report['timeoutMs'], 6000);
    expect(report['strict'], isTrue);
    final preview = await cli(['--name', 'late-error', 'save', trace.path]);
    expect(preview['status'], 'preview');
    await cli(['--strict', 'check'], code: 64);
    await cli(['--name', 'test', 'replay', trace.path], code: 64);
  });

  test('the option terminator protects literal filenames', () async {
    trace.copySync(p.join(root.path, '--json'));
    final text = await Process.run(Platform.resolvedExecutable, [
      guarded,
      'replay',
      '--',
      '--json',
    ], workingDirectory: root.path);
    expect(text.exitCode, 0, reason: text.stderr as String);
    expect(text.stdout, contains('Throwback · passed'));
    final json = await Process.run(Platform.resolvedExecutable, [
      guarded,
      '--json',
      '--',
      'replay',
      trace.path,
    ], workingDirectory: root.path);
    expect(json.exitCode, 0, reason: json.stderr as String);
    expect((jsonDecode(json.stdout as String) as _Json)['status'], 'passed');
  });

  test('usage failures return a single redacted JSON report', () async {
    for (final args in <List<String>>[
      [],
      ['private-value'],
      ['replay'],
      ['check', 'extra'],
      ['save', trace.path],
      ['explore', scenario, '--timeout-ms', '0'],
    ]) {
      final report = await cli(args, code: 64);
      expect(report['status'], 'inconclusive');
      expect(report['message'], isNot(contains('private-value')));
    }
  });

  test(
    'exploration confirms each category separately outside the runner',
    () async {
      final config = File(
        p.join(root.path, '.dart_tool', 'package_config.json'),
      );
      config.createSync(recursive: true);
      config.writeAsStringSync('{"flutterVersion":"3.44.4","extra":"private"}');
      final report = await cli(['explore', scenario], broken: true, code: 1);
      expect(jsonEncode(report), isNot(contains('private')));
      expect(report['status'], 'violation');
      expect(report['cases'], 4);
      expect(report['checks'], 6);
      expect(report['coverage'], ['late-reply']);
      expect(report['missingCoverage'], isEmpty);
      expect(report['violations'], 2);
      final failures = (report['failures'] as List<Object?>).cast<_Json>();
      expect(
        failures.map((m) => m['category']),
        unorderedEquals(['stale-error', 'stale-success']),
      );
      for (final row in failures) {
        expect(row['confirmation'], 'confirmed');
        final path = row['reduced'] as String;
        expect(row['originalConfirmation'], isNull);
        expect(row['recommended'], 'reduced');
        expect(row['path'], path);
        expect(row['step'], row['reducedStep']);
        expect((row['command'] as String), contains(path));
        expect(
          File(p.join(root.path, row['original'] as String)).existsSync(),
          isTrue,
        );
        expect(row['report'], p.join(p.dirname(path), 'report.json'));
        _checkSearchEvidence(root, row);
        expect((await cli(['replay', path]))['status'], 'passed');
      }
    },
  );

  test(
    'fresh workers distinguish three ways leaked state can mislead reduction',
    () async {
      final report = await cli(['explore', 'cache'], entry: leaky, code: 1);
      final rows = (report['failures'] as List<Object?>).cast<_Json>();
      expect(
        {for (final row in rows) row['category']: row['confirmation']},
        {
          'leaked-pass': 'did not reproduce',
          'leaked-different': 'different failure',
          'leaked-invalid': 'inconclusive',
        },
      );
      for (final row in rows) {
        expect(row['originalConfirmation'], row['confirmation']);
        expect(row, containsPair('recommended', null));
        expect(row['path'], row['original']);
        expect(row['step'], 2);
        expect(row['originalSteps'], 2);
        expect(row['steps'], 2);
        expect(row['reducedStep'], 1);
        expect(row['reducedSteps'], 1);
        expect(row, isNot(contains('command')));
        expect(row['diagnosticCommand'], contains(row['original']));
        final saved = _readReport(root, row);
        expect(saved['originalConfirmation'], row['originalConfirmation']);
        expect(saved['confirmation'], row['confirmation']);
        for (final key in ['original', 'reduced']) {
          final file = File(p.join(root.path, row[key] as String));
          final input = jsonDecode(file.readAsStringSync()) as _Json;
          expect(input['steps'], hasLength(key == 'original' ? 2 : 1));
        }
      }
    },
  );

  test('only an original with its own setup earns a replay command', () async {
    final report = await cli(['explore', 'mixed'], entry: leaky, code: 1);
    final rows = (report['failures'] as List<Object?>).cast<_Json>();
    expect(rows.first['recommended'], isNull);
    final row = rows.last;
    expect(row['confirmation'], 'did not reproduce');
    expect(row['originalConfirmation'], 'confirmed');
    expect(row['recommended'], 'original');
    expect(row['path'], row['original']);
    expect(row['step'], 2);
    expect(row['reducedStep'], 1);
    expect(row['command'], contains(row['original']));
    expect(row, isNot(contains('diagnosticCommand')));
    final replay = await cli(
      ['replay', row['path']! as String],
      entry: leaky,
      code: 1,
    );
    expect(replay['failureIdentity'], row['failureIdentity']);
    expect(replay['step'], row['step']);
  });

  test(
    'text distinguishes diagnostics from confirmed original replays',
    () async {
      final result = await Process.run(Platform.resolvedExecutable, [
        leaky,
        'explore',
        'mixed',
      ], workingDirectory: root.path);
      expect(result.exitCode, 1);
      final text = result.stdout as String;
      expect(text, contains('leaked-pass · step 2 · unconfirmed'));
      expect(text, contains('neither trace reproduced'));
      expect(text, contains('Unconfirmed diagnostic'));
      expect(text, contains('leaked-fallback · step 2 · confirmed original'));
      expect(text, isNot(contains('reduced.json')));
    },
  );

  test('a worker crash keeps the original and redacts both states', () async {
    final report = await cli(
      ['explore', 'counter'],
      entry: File('test/fixtures/crashing_worker.dart').absolute.path,
      code: 1,
    );
    final row = (report['failures'] as List<Object?>).single! as _Json;
    expect(row['confirmation'], 'inconclusive');
    expect(row['originalConfirmation'], 'inconclusive');
    expect(row, isNot(contains('command')));
    expect(row['diagnosticCommand'], contains(row['original']));
    final saved = _readReport(root, row);
    expect(saved['flutter'], isNull);
    expect(saved['evidence'], {
      'original': {'step': 2, 'redacted': true},
      'reduced': {'step': 1, 'redacted': true},
    });
    expect(jsonEncode([report, saved]), isNot(contains('private')));
  });

  test('two early replies cannot satisfy the late-reply requirement', () async {
    final report = await cli(
      ['explore', scenario, '--max-cases', '2'],
      broken: true,
      code: 2,
    );
    expect(report['status'], 'inconclusive');
    expect(report['checks'], 2);
    expect(report['missingCoverage'], ['late-reply']);
    expect(report['reason'], contains('late-reply'));
  });

  test('limit reports a sample and invalid flags are usage errors', () async {
    final report = await cli(['explore', scenario, '--max-cases', '3']);
    expect(report['status'], 'sampled');
    expect(report['exhausted'], isFalse);
    expect(report['cases'], 3);
    expect(report['coverage'], ['late-reply']);
    await cli(['explore', scenario, '--max-cases', '0'], code: 64);
    await cli(['explore', 'unknown'], code: 64);
    await cli(['replay', trace.path, '--apply'], code: 64);
  });

  group('strict exploration', () {
    const strict = ['explore', scenario, '--strict'];

    test('passes checked complete runs and retains violations', () async {
      final pass = await cli(strict);
      expect(pass['strict'], isTrue);
      expect(pass['status'], 'passed');
      expect(pass['exhausted'], isTrue);
      final failure = await cli(strict, broken: true, code: 1);
      expect(failure['status'], 'violation');
      expect(failure['violations'], 2);
    });

    test('distinguishes a partial run from missing coverage', () async {
      final sample = await cli([...strict, '--max-cases', '3'], code: 2);
      expect(sample['status'], 'sampled');
      expect(sample['reason'], contains('all cases'));
      final missing = await cli([...strict, '--max-cases', '2'], code: 2);
      expect(missing['status'], 'inconclusive');
      expect(missing['missingCoverage'], ['late-reply']);
    });

    test('an uninstrumented counter cannot pass strict mode', () async {
      final entry = File('test/fixtures/unchecked.dart').absolute.path;
      const explore = ['explore', 'counter'];
      expect((await cli(explore, entry: entry))['status'], 'passed');
      final unchecked = await cli(
        [...explore, '--strict'],
        entry: entry,
        code: 2,
      );
      expect(unchecked['status'], 'inconclusive');
      expect(unchecked['checks'], 0);
      expect(unchecked['reason'], contains('No invariant check'));
    });

    test('text output explains why the sample failed', () async {
      final result = await Process.run(Platform.resolvedExecutable, [
        guarded,
        ...strict,
        '--max-cases',
        '3',
      ], workingDirectory: root.path);
      expect(result.exitCode, 2);
      expect(result.stdout, contains('Strict exploration requires all cases'));
    });

    test('rejects strict outside exploration', () async {
      await cli(['check', '--strict'], code: 64);
      await cli(['replay', trace.path, '--strict'], code: 64);
      await cli(['save', trace.path, '--name', 'sample', '--strict'], code: 64);
    });
  });

  test(
    'save previews first, refuses overwrites and runs in ordinary checks',
    () async {
      final args = ['save', trace.path, '--name', 'late-error'];
      final preview = await cli(args);
      expect(preview['status'], 'preview');
      final file = File(p.join(root.path, preview['path'] as String));
      expect(file.existsSync(), isFalse);
      await cli(['check'], code: 2);
      final saved = await cli([...args, '--apply']);
      expect(saved['status'], 'saved');
      final before = file.readAsStringSync();
      await cli([...args, '--apply'], code: 64);
      expect(file.readAsStringSync(), before);
      expect((await cli(['check']))['status'], 'passed');
      final failed = await cli(['check'], broken: true, code: 1);
      expect(failed['status'], 'violation');
    },
    timeout: const Timeout(Duration(minutes: 1)),
  );

  for (final broken in [false, true]) {
    final verdict = broken ? 'violation' : 'passed';
    test('save shows $verdict separately from preview and write', () async {
      final input = File('examples/stale-success.json').readAsStringSync();
      trace.writeAsStringSync(input.replaceAll('dar', 'private-query'));
      final runner = broken ? buggy : guarded;
      final path = p.join('test', 'regressions', 'trial.json');
      for (final apply in [false, true]) {
        final args = ['save', trace.path, if (apply) '--apply', '--name'];
        final status = apply ? 'saved' : 'preview';
        final text = await Process.run(Platform.resolvedExecutable, [
          runner,
          ...args,
          'trial',
        ], workingDirectory: root.path);
        expect(text.exitCode, 0, reason: text.stderr as String);
        expect(text.stdout, contains('Throwback · $status'));
        expect(text.stdout, contains('Replay: $verdict'));
        if (broken) expect(text.stdout, contains('stale-success at step 4'));
        expect(text.stdout, contains('Trace: $path'));
        expect(text.stdout, isNot(contains('private-query')));
        expect(File(p.join(root.path, path)).existsSync(), apply);

        final json = await cli([...args, 'machine'], broken: broken);
        expect(json['status'], status);
        expect(json['replayStatus'], verdict);
        expect(json['steps'], 4);
        expect(json['message'], isNot(contains('Replay:')));
        expect(jsonEncode(json), isNot(contains('private-query')));
      }

      final replay = await Process.run(Platform.resolvedExecutable, [
        runner,
        'replay',
        trace.path,
      ], workingDirectory: root.path);
      expect(replay.exitCode, broken ? 1 : 0);
      final output = replay.stdout as String;
      expect(trace.path.allMatches(output), hasLength(1));
      expect(output, contains(broken ? ' replay ' : 'Trace: ${trace.path}'));
    });
  }

  test(
    'a one-step violation shows its category without private state',
    () async {
      trace.writeAsStringSync(
        Trace(
          scenario: 'counter',
          invariant: 'never-negative',
          steps: [
            {'op': 'decrement'},
          ],
        ).encode(),
      );
      final run = await Process.run(Platform.resolvedExecutable, [
        File('test/fixtures/crashing_worker.dart').absolute.path,
        'save',
        trace.path,
        '--name',
        'counter',
      ], workingDirectory: root.path);
      expect(run.exitCode, 0, reason: run.stderr as String);
      expect(run.stdout, contains('1 step\n'));
      expect(run.stdout, contains('Replay: violation · underflow at step 1'));
      expect(run.stdout, isNot(contains('private')));
    },
  );

  group('check text', () {
    final folder = p.join('test', 'regressions');
    final error = p.join(folder, 'late-error.json');
    final success = p.join(folder, 'late-success.json');
    final invalid = p.join(folder, 'invalid.json');

    void write(String path, Trace value) {
      final file = File(p.join(root.path, path));
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(value.encode());
    }

    Future<String> check(String runner, int code) async {
      final run = await Process.run(Platform.resolvedExecutable, [
        runner,
        'check',
      ], workingDirectory: root.path);
      expect(run.exitCode, code, reason: '${run.stderr}\n${run.stdout}');
      expect(run.stdout, isNot(contains('private')));
      return run.stdout as String;
    }

    test('lists both violations and keeps all-pass output short', () async {
      write(error, Trace.decode(trace.readAsStringSync()));
      final input = File('examples/stale-success.json').readAsStringSync();
      write(success, Trace.decode(input.replaceAll('dar', 'private-query')));
      final output = await check(buggy, 1);
      expect(output, contains('2 regressions · 2 failed · 0 inconclusive'));
      expect(output, contains('$error · violation · stale-error at step 4'));
      expect(
        output,
        contains('$success · violation · stale-success at step 4'),
      );
      expect(
        (await check(guarded, 0)).trim(),
        'Throwback · passed · 2 regressions passed',
      );
    });

    test(
      'shows each incomplete case while a violation takes precedence',
      () async {
        final input = Trace.decode(trace.readAsStringSync());
        write(
          invalid,
          input.withSteps([
            {...input.steps.last, 'id': 'private-id'},
          ]),
        );
        write(error, input);
        write(
          success,
          input.withSteps([
            ...input.steps.take(2),
            ...input.steps.skip(2).toList().reversed,
          ]),
        );
        final output = await check(buggy, 1);
        expect(output, contains('3 regressions · 1 failed · 1 inconclusive'));
        expect(
          output,
          contains('$invalid · inconclusive · replay stopped at step 1'),
        );
        expect(output, contains('$error · violation · stale-error at step 4'));
        expect(output, isNot(contains(success)));
        expect(
          await check(guarded, 2),
          contains('3 regressions · 0 failed · 1 inconclusive'),
        );

        final report = await cli(['check'], broken: true, code: 1);
        expect(report['status'], 'violation');
        expect(
          report['message'],
          '$error · search.latest-result · stale-error at step 4',
        );
        expect(report['results'], hasLength(3));
      },
    );
  });

  test('save refuses unconsumed actions after an early failure', () async {
    final data = jsonDecode(trace.readAsStringSync()) as _Json;
    (data['steps'] as List<Object?>).add({'op': 'bogus'});
    trace.writeAsStringSync(jsonEncode(data));
    await cli(
      ['save', trace.path, '--name', 'bad', '--apply'],
      broken: true,
      code: 2,
    );
    expect(Directory(p.join(root.path, 'test')).existsSync(), isFalse);
  });

  test('malformed completions never leak their request IDs', () async {
    final data = jsonDecode(trace.readAsStringSync()) as _Json;
    final step = (data['steps'] as List<Object?>).last as _Json;
    step['id'] = 'private\\ninput';
    trace.writeAsStringSync(jsonEncode(data));
    final result = await cli(['replay', trace.path], code: 2);
    expect(result['step'], 4);
    expect(jsonEncode(result), isNot(contains('private')));
  });

  test('unknown actions, invalid JSON and missing files cannot pass', () async {
    trace.writeAsStringSync(
      trace.readAsStringSync().replaceFirst('"complete"', '"bogus"'),
    );
    await cli(['replay', trace.path], code: 2);
    await cli(['save', trace.path, '--name', 'bad', '--apply'], code: 2);
    trace.writeAsStringSync('broken sensitive value');
    final report = await cli(['replay', trace.path], code: 64);
    expect(jsonEncode(report), isNot(contains('sensitive value')));
    await cli(['replay', 'absent.json'], code: 64);
  });

  test(
    'no saving through relative paths or linked directories',
    () async {
      final args = ['save', trace.path, '--apply', '--name'];
      await cli([...args, '../unsafe'], code: 64);
      final target = Directory(p.join(root.path, 'other'))..createSync();
      Link(p.join(root.path, 'test')).createSync(target.path);
      await cli([...args, 'test'], code: 64);
      expect(target.listSync(), isEmpty);
    },
    skip: Platform.isWindows,
  );
}
