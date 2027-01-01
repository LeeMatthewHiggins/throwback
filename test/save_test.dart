import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:throwback/throwback.dart' show Trace;

const _errorDigest =
    'd2cf38a898d59758f3fe6ab7f407bf36aa4d94269483891bdccdee26f52c85a9';
const _runner = r'tool/team $runner.dart';
const _fixture = 'test/regressions/late_error.json';
const _test = 'test/regressions/late_error_test.dart';

/// Each package resolves only local or already cached dependencies. No global
/// CLI, repository configuration or discovery artifacts are needed.
Future<Directory> _package() async {
  final root = Directory.systemTemp.createTempSync('throwback clean ');
  addTearDown(() => root.deleteSync(recursive: true));
  File(p.join(root.path, 'pubspec.yaml')).writeAsStringSync('''
name: clean_package
environment:
  sdk: ^3.11.0
dev_dependencies:
  test: ^1.26.0
  throwback:
    path: ${jsonEncode(Directory.current.path)}
''');
  for (final name in ['stale_search', 'search_replay']) {
    final path = 'examples/$name.dart';
    final file = File(p.join(root.path, path));
    file.parent.createSync(recursive: true);
    File(path).copySync(file.path);
  }
  final entry = File(p.join(root.path, _runner));
  entry.parent.createSync();
  entry.writeAsStringSync(
    File(
      'tool/throwback.dart',
    ).readAsStringSync().replaceFirst('guard: true', 'guard: false'),
  );
  final get = await _dart(root, ['pub', 'get', '--offline']);
  expect(get.exitCode, 0, reason: get.stderr as String);
  return root;
}

Future<ProcessResult> _dart(Directory root, List<String> args) =>
    Process.run(Platform.resolvedExecutable, args, workingDirectory: root.path);

void main() {
  test('the trace digest covers the rule and ordered inputs', () {
    final trace = Trace.decode(
      File('examples/stale-search.json').readAsStringSync(),
    );
    expect(trace.digest, _errorDigest);
    for (final (key, value) in <(String, Object)>[
      ('scenario', 'other'),
      ('scenarioVersion', 2),
      ('invariant', 'other'),
      ('steps', trace.steps.reversed.toList()),
    ]) {
      final changed = Trace.decode(jsonEncode({...trace.toJson(), key: value}));
      expect(changed.digest, isNot(_errorDigest), reason: key);
    }
  });

  test(
    'a reviewed suite checks the exact paths and digests in check and watch',
    () async {
      final root = await _package();
      final runner = File(p.join(root.path, _runner));
      final guarded = File('tool/throwback.dart').readAsStringSync();
      void requireDigest(String digest) {
        runner.writeAsStringSync(
          guarded.replaceFirst(
            '[searchScenario(guard: true)]',
            "[searchScenario(guard: true)], reviewedRegressions: const {'$_fixture': '$digest'}",
          ),
        );
      }

      Future<void> check(int code, {bool watch = false}) async {
        final run = await _dart(root, [
          _runner,
          if (watch) ...[
            'watch',
            'search.latest-result',
            '--strict',
            '--once',
          ] else
            'check',
          '--json',
        ]);
        expect(run.exitCode, code, reason: '${run.stderr}\n${run.stdout}');
        final report = jsonDecode(run.stdout as String) as Map<String, Object?>;
        expect(report['status'], code == 0 ? 'passed' : 'inconclusive');
        expect(run.stdout, isNot(contains('query')));
      }

      requireDigest(_errorDigest);
      final target = File(p.join(root.path, _fixture));
      target.parent.createSync(recursive: true);
      File('examples/stale-search.json').copySync(target.path);
      await check(0);
      final extra = target.copySync(p.join(target.parent.path, 'extra.json'));
      await check(2);
      target.deleteSync();
      await check(2);
      extra.deleteSync();
      File('examples/stale-success.json').copySync(target.path);
      await check(2);
      await check(2, watch: true);
      runner.writeAsStringSync(guarded);
      await check(0); // Default discovery still accepts the new passing input.
      requireDigest(Trace.decode(target.readAsStringSync()).digest);
      await check(0, watch: true);
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test(
    'a reviewed test fails before the fix and passes after it',
    () async {
      final root = await _package();
      final input = File('examples/stale-search.json');
      final args = [
        _runner,
        'save',
        input.absolute.path,
        '--name',
        'late_error',
        '--timeout-ms',
        '6000',
        '--dart-test',
        '--json',
      ];
      Future<Map<String, Object?>> save({
        bool apply = false,
        int code = 0,
      }) async {
        final result = await _dart(root, [...args, if (apply) '--apply']);
        expect(
          result.exitCode,
          code,
          reason: '${result.stderr}\n${result.stdout}',
        );
        return jsonDecode(result.stdout as String) as Map<String, Object?>;
      }

      final fixture = File(p.join(root.path, _fixture));
      final script = File(p.join(root.path, _test));
      // Cancelling at preview must leave the runner and destinations alone.
      final runner = File(p.join(root.path, _runner));
      final original = runner.readAsStringSync();
      final preview = await save();
      expect(preview['path'], p.normalize(_fixture));
      expect(preview['testPath'], p.normalize(_test));
      expect(preview['steps'], 4);
      expect(preview['traceDigest'], _errorDigest);
      expect(preview['testSource'], contains(_errorDigest));
      expect(preview['testSource'], contains('6000'));
      expect(
        preview['testSource'],
        contains("expect(report['path'], '$_fixture')"),
      );
      expect(preview['replayStatus'], 'violation');
      expect(jsonEncode(preview), isNot(contains('query')));
      expect(fixture.parent.existsSync(), isFalse);

      expect(runner.readAsStringSync(), original);

      // A test collision must not leave an orphaned fixture.
      script.createSync(recursive: true);
      script.writeAsStringSync('// unrelated');
      await save(apply: true, code: 64);
      expect(fixture.existsSync(), isFalse);
      expect(script.readAsStringSync(), '// unrelated');
      script.deleteSync();

      expect((await save(apply: true))['status'], 'saved');
      await save(apply: true, code: 64);
      expect(script.readAsStringSync(), preview['testSource']);
      expect(
        jsonDecode(fixture.readAsStringSync()),
        jsonDecode(input.readAsStringSync()),
      );

      // Move only the reviewed pair to another clean package.
      final clean = await _package();
      final target = File(p.join(clean.path, _fixture));
      target.parent.createSync(recursive: true);
      fixture.copySync(target.path);
      script.copySync(p.join(clean.path, _test));
      const testArgs = ['test', '-r', 'expanded'];
      final failed = await _dart(clean, testArgs);
      expect(failed.exitCode, isNot(0));
      expect(failed.stdout, contains('stale-error'));
      File('tool/throwback.dart').copySync(p.join(clean.path, _runner));
      // Reformatting and changing the order of object keys leave inputs alone.
      target.writeAsStringSync(
        input.readAsStringSync().replaceFirst(
          '"op": "search", "id": "A"',
          '"id": "A", "op": "search"',
        ),
      );
      final passed = await _dart(clean, testArgs);
      expect(passed.exitCode, 0, reason: '${passed.stderr}\n${passed.stdout}');
      expect(passed.stdout, contains('late_error'));

      File('examples/stale-success.json').copySync(target.path);
      final replaced = await _dart(clean, testArgs);
      expect(replaced.exitCode, isNot(0));
      expect(replaced.stdout, contains('differs from the reviewed trace'));
      expect(replaced.stdout, isNot(contains('query')));
      target.deleteSync();
      expect((await _dart(clean, testArgs)).exitCode, isNot(0));

      // Review a replacement and regenerate the pair under the same name.
      File(p.join(clean.path, _test)).deleteSync();
      final renewed = await _dart(clean, [
        ...args.take(2),
        File('examples/stale-success.json').absolute.path,
        ...args.skip(3),
        '--apply',
      ]);
      expect(renewed.exitCode, 0, reason: renewed.stdout as String);
      expect((await _dart(clean, testArgs)).exitCode, 0);
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
