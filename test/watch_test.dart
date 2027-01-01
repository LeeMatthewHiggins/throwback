import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

typedef _Json = Map<String, Object?>;

const _fixed = "export '../../tool/throwback.dart' show main;";
const _broken = "export '../../examples/buggy.dart' show main;";
const _blocking = r"""
import 'dart:async';
import 'dart:io';
import '../../tool/throwback.dart' as demo;

Future<void> main(List<String> args) async {
  if (!args.contains('check')) return demo.main(args);
  ProcessSignal.sigterm.watch().listen((_) {
    File('cancelled').createSync();
    // An obsolete child might report success while shutting down.
    print('{"schemaVersion":1,"status":"passed","exitCode":0,"message":"obsolete"}');
    exit(0);
  });
  File('ready').createSync();
  Timer(const Duration(seconds: 45), () => exit(90));
}
""";

void main() {
  late Directory root;
  File local(String path) => File(p.join(root.path, path));
  final watch = [
    File('bin/throwback.dart').absolute.path,
    '--runner',
    'app.dart',
    'watch',
  ];
  final args = [...watch, 'search.latest-result', '--max-shrinks', '0'];

  setUp(() {
    root = Directory('.dart_tool').createTempSync('watch test ');
    local('app.dart').writeAsStringSync(_fixed);
    local('test/regressions/one.json').parent.createSync(recursive: true);
    for (final name in ['one', 'two']) {
      File(
        'examples/stale-search.json',
      ).copySync(local('test/regressions/$name.json').path);
    }
  });
  tearDown(() => root.deleteSync(recursive: true));

  Future<void> waitForBlockedCheck() async {
    final start = Stopwatch()..start();
    while (!local('ready').existsSync() && start.elapsed.inSeconds < 25) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(local('ready').existsSync(), isTrue);
  }

  Future<_Json> once(List<String> options, int code, {int maxCases = 3}) async {
    final result = await Process.run(Platform.resolvedExecutable, [
      ...args,
      '--max-cases',
      '$maxCases',
      ...options,
      '--json',
    ], workingDirectory: root.path);
    expect(result.exitCode, code, reason: '${result.stderr}\n${result.stdout}');
    final data = jsonDecode(result.stdout as String) as _Json;
    expect(data['exitCode'], code);
    return data;
  }

  void replaceStage(String stage, _Json fields) {
    final report = jsonEncode({
      'schemaVersion': 1,
      'runner': 'dart',
      'exitCode': 0,
      'status': 'passed',
      'message': 'synthetic',
      ...fields,
    });
    local('app.dart').writeAsStringSync("""
import '../../tool/throwback.dart' as demo;

Future<void> main(List<String> args) async {
  if (!args.contains('$stage')) return demo.main(args);
  print(r'$report');
}
""");
  }

  Future<List<String>> textOnce(
    List<String> options,
    int code, {
    int maxCases = 4,
  }) async {
    final result = await Process.run(Platform.resolvedExecutable, [
      ...args,
      '--max-cases',
      '$maxCases',
      '--strict',
      '--once',
      ...options,
    ], workingDirectory: root.path);
    expect(result.exitCode, code, reason: '${result.stderr}\n${result.stdout}');
    return const LineSplitter().convert(result.stdout as String);
  }

  test(
    'watch --once text lists each requested trace before the suite',
    () async {
      const path = 'test/regressions/one.json';
      final lines = await textOnce(['--first', path], 0);
      expect(lines, [
        'replay · passed · 1 trace · $path',
        'check · passed · 2 regressions',
        'explore · passed · 4 cases · 6 checks · 0 violations',
        startsWith('Throwback · passed · search.latest-result'),
      ]);
      final json = await once(
        ['--once', '--strict', '--first', path],
        0,
        maxCases: 4,
      );
      expect(
        json['message'],
        'search.latest-result · 4 cases · 6 checks · 0 violations',
      );
      expect(json['stages'], hasLength(3));
    },
  );

  test('watch --once text omits replay when no trace was requested', () async {
    final lines = await textOnce([], 0);
    expect(lines, [
      'check · passed · 2 regressions',
      'explore · passed · 4 cases · 6 checks · 0 violations',
      startsWith('Throwback · passed · search.latest-result'),
    ]);
  });

  test(
    'watch --once text keeps the first violation and final verdict',
    () async {
      local('app.dart').writeAsStringSync(_broken);
      final lines = await textOnce([], 1, maxCases: 2);
      expect(lines, [
        'check · violation · 2 regressions',
        'explore · inconclusive · 2 cases · 2 checks · 0 violations',
        matches(
          RegExp(r'^Throwback · violation · first violation in \d+ ms · '),
        ),
        startsWith('dart run app.dart replay'),
      ]);
    },
  );

  test('watch --once text distinguishes missing counts from zero', () async {
    final lines = await textOnce(['--first', 'missing.json'], 2);
    expect(
      lines.first,
      'replay · inconclusive · count unavailable · missing.json',
    );
    expect(lines.last, startsWith('Throwback · inconclusive · '));
  });

  test('strict watch accepts a complete cycle', () async {
    final report = await once(['--once', '--strict'], 0, maxCases: 4);
    expect(report['status'], 'passed');
    final stages = (report['stages']! as List<Object?>).cast<_Json>();
    expect(stages.map((s) => s['status']), ['passed', 'passed']);
  });

  test(
    'strict watch rejects a pass with missing checks and coverage',
    () async {
      replaceStage('explore', {
        'scenario': 'search.latest-result',
        'cases': 1,
        'checks': 0,
        'violations': 0,
        'failures': [],
        'exhausted': true,
        'strict': true,
        'missingCoverage': ['late-reply'],
      });
      final report = await once(['--once', '--strict'], 2, maxCases: 4);
      expect(report['status'], 'inconclusive');
      final stages = (report['stages']! as List<Object?>).cast<_Json>();
      expect(stages.map((s) => s['status']), ['passed', 'inconclusive']);
    },
  );

  test('strict watch rejects a passing check with a failed row', () async {
    replaceStage('check', {
      'cases': 2,
      'results': [
        {'path': 'test/regressions/one.json', 'status': 'passed'},
        {'path': 'test/regressions/two.json', 'status': 'violation'},
      ],
    });
    final report = await once(['--once', '--strict'], 2, maxCases: 4);
    expect(report['status'], 'inconclusive');
    final stages = (report['stages']! as List<Object?>).cast<_Json>();
    expect(stages.map((s) => s['status']), ['inconclusive', 'passed']);
  });

  test(
    'watch requires a bounded lifetime for JSON and preserves strict samples',
    () async {
      expect((await once([], 64))['status'], 'inconclusive');
      final report = await once(['--once', '--strict'], 2);
      expect(report['status'], 'sampled');
      expect(report, isNot(contains('firstFailureMs')));
      final stages = (report['stages']! as List<Object?>).cast<_Json>();
      expect(stages.last['cases'], 3);
      expect(stages.last['maxShrinks'], 0);
    },
  );

  test(
    'watch times the first saved failure before checking all regressions and exploring',
    () async {
      local('app.dart').writeAsStringSync(_broken);
      const first = '--saved failure.json';
      File('examples/stale-success.json').copySync(local(first).path);
      final report = await once(['--once', '--first', first], 1);
      expect(report['status'], 'violation');
      final stages = (report['stages']! as List<Object?>).cast<_Json>();
      expect(stages.map((s) => s['stage']), ['replay', 'check', 'explore']);
      expect(stages.first['path'], first);
      expect(stages.first['category'], 'stale-success');
      expect(stages[1]['cases'], 2);
      expect(stages.map((s) => s['status']), everyElement('violation'));
      expect(
        report['firstFailureMs'],
        inInclusiveRange(0, report['elapsedMs']! as int),
      );
    },
  );

  test('a changed registration cannot substitute a passing trace', () async {
    local('app.dart').writeAsStringSync("""
import '../../tool/throwback.dart' as demo;

Future<void> main(List<String> args) {
  if (args.contains('replay')) {
    return demo.main(['replay', 'test/regressions/one.json', '--json']);
  }
  return demo.main(args);
}
""");
    final report = await once(['--once', '--first', 'deleted.json'], 2);
    expect(report['status'], 'inconclusive');
    expect(report['message'], contains('requested trace'));
  });

  test('a changed registration invalidates a one-cycle report', () async {
    local('app.dart').writeAsStringSync("""
import 'dart:io';
import '../../tool/throwback.dart' as demo;

Future<void> main(List<String> args) async {
  if (args.contains('check')) {
    File('app.dart').writeAsStringSync("$_fixed");
  }
  await demo.main(args);
}
""");
    final report = await once(['--once'], 2);
    expect(report['status'], 'inconclusive');
    expect(report['message'], contains('Project changed'));
  });

  test(
    'watch queues only the confirmed original after a failed reduction',
    () async {
      final app = local('app.dart')
        ..writeAsStringSync(
          "export '../../test/fixtures/leaky_state.dart' show main;",
        );
      final process = await Process.start(Platform.resolvedExecutable, [
        ...watch,
        'mixed',
      ], workingDirectory: root.path);
      final lines = StreamIterator(
        process.stdout.transform(utf8.decoder).transform(const LineSplitter()),
      );
      final errors = process.stderr.transform(utf8.decoder).join();
      try {
        final seen = <String>[];
        while (await lines.moveNext().timeout(const Duration(seconds: 35))) {
          final line = lines.current;
          seen.add(line);
          if (line.startsWith('Watch · violation')) break;
        }
        final output = seen.join('\n');
        expect(output, contains('leaked-pass · step 2 · unconfirmed'));
        expect(
          output,
          contains('leaked-fallback · step 2 · confirmed original'),
        );
        final command = seen.singleWhere(
          (s) => s.startsWith('Watch · dart run'),
        );
        final path = command.split(' ').last;
        expect(path, endsWith('/original.json'));
        expect(local(path).readAsStringSync(), contains('fallback'));
        app.writeAsStringSync(_fixed);
        final replays = <String>[];
        while (await lines.moveNext().timeout(const Duration(seconds: 35))) {
          final line = lines.current;
          if (line.startsWith('Watch · replay ')) replays.add(line);
          if (line.startsWith('Watch · check ')) break;
        }
        expect(replays, [contains(path)]);
      } finally {
        process.kill();
        await lines.cancel();
        await errors;
      }
    },
    skip: Platform.isWindows,
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test(
    'an empty suite keeps only the last complete cycle’s failures',
    () async {
      const first = 'priority.json';
      local('test/regressions/one.json').renameSync(local(first).path);
      local('test/regressions/two.json').deleteSync();
      final app = local('app.dart')..writeAsStringSync(_broken);
      final process = await Process.start(Platform.resolvedExecutable, [
        ...args,
        '--max-cases',
        '3',
        '--first',
        first,
      ], workingDirectory: root.path);
      final lines = StreamIterator(
        process.stdout.transform(utf8.decoder).transform(const LineSplitter()),
      );
      final errors = process.stderr.transform(utf8.decoder).join();
      String? previous;

      Future<void> cycle(String verdict) async {
        final events = await _until(lines, errors, verdict);
        // An edit can interrupt a cycle after its replays. Only the last
        // start belongs to this verdict. Keep every replay within that run.
        final start = events.lastIndexOf('Watch · running');
        expect(start, greaterThanOrEqualTo(0), reason: events.join('\n'));
        final output = events.skip(start + 1);
        final replays = output
            .where((line) => line.startsWith('Watch · replay '))
            .map((line) => line.split(' · ')[1].substring('replay '.length));
        expect(replays, [first, ?previous]);
        expect(output, contains(contains('No regression traces')));
        final exploration = output.singleWhere(
          (line) => line.startsWith('Watch · explore '),
        );
        if (verdict == 'violation') {
          final trace = exploration.split(' · ').last;
          expect(trace, endsWith('/reduced.json'));
          expect(trace, isNot(previous));
          previous = trace;
        } else {
          expect(exploration, contains('sampled'));
          previous = null;
        }
      }

      try {
        await cycle('violation');
        for (var edit = 1; edit <= 3; edit++) {
          local('change.dart').writeAsStringSync('// edit $edit');
          await cycle('violation');
        }

        // Interrupt a run in which both priority traces have already passed.
        // Leave those lines in the stream so the next assertion sees both
        // the interrupted and completed runs.
        app.writeAsStringSync(_blocking);
        await waitForBlockedCheck();
        app.writeAsStringSync(_fixed);
        await cycle('inconclusive');
        expect(local('cancelled').existsSync(), isTrue);
        local('change.dart').writeAsStringSync('// after the fix');
        await cycle('inconclusive');
      } finally {
        process.kill();
        await lines.cancel();
        await errors;
      }
    },
    skip: Platform.isWindows,
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'rapid edits cancel work, recheck the fix and catch the same bug again',
    () async {
      final app = local('app.dart')..writeAsStringSync(_blocking);
      final process = await Process.start(Platform.resolvedExecutable, [
        ...args,
        '--strict',
      ], workingDirectory: root.path);
      final lines = StreamIterator(
        process.stdout.transform(utf8.decoder).transform(const LineSplitter()),
      );
      final error = process.stderr.transform(utf8.decoder).join();
      Future<List<String>> until(String prefix) => _until(lines, error, prefix);

      try {
        await until('running');
        await waitForBlockedCheck();
        for (final source in [_broken, _fixed, _broken]) {
          app.writeAsStringSync(source);
        }
        final first = await until('violation');
        expect(local('cancelled').existsSync(), isTrue);
        expect(first.join('\n'), isNot(contains('obsolete')));
        expect(first.where((s) => s == 'Watch · running'), hasLength(1));
        expect(first.last, contains('first violation in '));

        app.writeAsStringSync(_fixed);
        final fixed = await until('passed');
        final stages = fixed.where((s) => s.contains(' · passed · ')).toList();
        expect(stages.first, contains('replay test/regressions/one.json'));
        expect(stages[stages.length - 3], contains('check'));
        expect(stages[stages.length - 2], contains('explore'));
        expect(
          stages.any((s) => s.contains('replay .dart_tool/throwback/')),
          isTrue,
        );

        local('test/regressions/two.json').deleteSync();
        final removed = await until('inconclusive');
        expect(removed.last, contains('Regression deleted'));
        local('test/regressions/one.json').deleteSync();
        final empty = await until('inconclusive');
        expect(empty.last, contains('Regression deleted'));
        File(
          'examples/stale-search.json',
        ).copySync(local('test/regressions/one.json').path);
        local(
          'test/regressions/one.json',
        ).copySync(local('test/regressions/two.json').path);
        app.writeAsStringSync('invalid registration');
        await until('inconclusive');
        app.writeAsStringSync(_broken);
        await until('violation');

        app.writeAsStringSync(_blocking);
        await until('running');
        expect(process.kill(ProcessSignal.sigint), isTrue);
        expect(
          await process.exitCode.timeout(const Duration(seconds: 10)),
          130,
        );
        while (await lines.moveNext()) {
          expect(lines.current, isNot(contains('passed')));
        }
      } finally {
        process.kill();
        await lines.cancel();
      }
    },
    skip: Platform.isWindows,
    timeout: const Timeout(Duration(minutes: 2)),
  );
}

Future<List<String>> _until(
  StreamIterator<String> lines,
  Future<String> errors,
  String prefix,
) async {
  final seen = <String>[];
  while (await lines.moveNext().timeout(const Duration(seconds: 35))) {
    final line = lines.current;
    seen.add(line);
    if (line.startsWith('Watch · $prefix')) return seen;
  }
  fail('Watch ended before $prefix. $seen ${await errors}');
}
