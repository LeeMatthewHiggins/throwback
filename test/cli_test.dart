import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

typedef _Json = Map<String, Object?>;

void main() {
  late Directory root;
  late File trace;
  const scenario = 'search.latest-result';
  final guarded = File('tool/throwback.dart').absolute.path;
  final buggy = File('examples/buggy.dart').absolute.path;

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

  test(
    'exploration confirms each category separately outside the runner',
    () async {
      final report = await cli(['explore', scenario], broken: true, code: 1);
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
        expect((row['command'] as String), contains(path));
        expect(
          File(p.join(root.path, row['original'] as String)).existsSync(),
          isTrue,
        );
        expect(
          File(p.join(root.path, p.dirname(path), 'report.json')).existsSync(),
          isTrue,
        );
        expect((await cli(['replay', path]))['status'], 'passed');
      }
    },
  );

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
