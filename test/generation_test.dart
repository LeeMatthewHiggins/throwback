import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:throwback/throwback.dart';

import '../examples/generated.dart' show stockScenario;

typedef _Json = Map<String, Object?>;

void main() {
  test('the same seed restarts the stream and preserves its prefix', () async {
    final scenario = stockScenario(seed: 7, fixed: true);
    final short = await explore(scenario, maxCases: 4);
    final longer = await explore(scenario, maxCases: 20);
    final other = await explore(
      stockScenario(seed: 8, fixed: true),
      maxCases: 20,
    );
    List<String> traces(Campaign c) =>
        c.results.map((r) => r.trace.encode()).toList();
    expect(traces(short), traces(longer).take(4));
    expect(traces(longer), isNot(traces(other)));
    expect(short.outcome, Outcome.sampled);
    expect(short.exhausted, isFalse);
    expect(short.maxCases, 4);
    expect(short.seed, 7);
    expect(short.results, hasLength(4));
    for (final result in longer.results) {
      final step = result.trace.steps.single;
      expect(step['stock'], isIn([10, 50, 100]));
      expect(step['count'], inInclusiveRange(1, step['stock']! as int));
    }
    expect(short.results.first.trace.steps.single['count'], 1);
    final second = short.results[1].trace.steps.single;
    expect(second['count'], second['stock']);
  });

  test('the budget bounds draws even for a single possible input', () async {
    var draws = 0;
    final scenario = Scenario(
      id: 'singleton',
      invariant: 'only-choice',
      samples: SeededCases(
        seed: 0,
        build: (draw) {
          draws++;
          return [
            {
              'op': draw.pick(['tick']),
              'value': draw.integer(-2, -2),
            },
          ];
        },
      ),
      run: (run) => run.check(run.steps.single['value'] == -2, 'value'),
    );
    final report = await explore(scenario, maxCases: 3);
    expect(draws, 3);
    expect(report.outcome, Outcome.sampled);
    expect(report.checks, 3);
  });

  test('invalid seed, range, empty choice and budget are rejected', () {
    SeededCases samples(int seed, Object Function(Draw) value) => SeededCases(
      seed: seed,
      build: (draw) => [
        {'op': 'read', 'value': value(draw)},
      ],
    );
    expect(() => samples(-1, (_) => 0), throwsRangeError);
    expect(() => samples(0x100000000, (_) => 0), throwsRangeError);
    expect(
      () => samples(1, (_) => 0).generate(0).toList(),
      throwsArgumentError,
    );
    for (final value in <Object Function(Draw)>[
      (draw) => draw.pick<int>([]),
      (draw) => draw.integer(2, 1),
      (draw) => draw.integer(-0x80000001, 0),
      (draw) => draw.integer(0, 0x80000000),
    ]) {
      expect(() => samples(1, value).generate(1).single, throwsArgumentError);
    }
    final full = samples(
      0xffffffff,
      (draw) => draw.integer(-0x80000000, 0x7fffffff),
    );
    expect(
      full.generate(1).single.single['value'],
      inInclusiveRange(-0x80000000, 0x7fffffff),
    );
  });

  test('ambiguous sources are inconclusive without drawing either', () async {
    final scenario = Scenario(
      id: 'mixed',
      invariant: 'defined-source',
      cases: () => fail('unexpected enumeration'),
      samples: SeededCases(seed: 42, build: (_) => fail('unexpected draw')),
      run: (_) => fail('unexpected run'),
    );
    final report = await explore(scenario);
    expect(report.outcome, Outcome.inconclusive);
    expect(report.reason, contains('either cases or samples'));
  });

  test('a generated failure shrinks and replays across processes', () async {
    final root = Directory.systemTemp.createTempSync('throwback generated ');
    addTearDown(() => root.deleteSync(recursive: true));
    Future<_Json> run(
      List<String> args, {
      int exit = 0,
      int seed = 42,
      bool fixed = false,
    }) async {
      final result = await Process.run(Platform.resolvedExecutable, [
        '-DSEED=$seed',
        '-DFIXED=$fixed',
        File('examples/generated.dart').absolute.path,
        ...args,
        '--json',
      ], workingDirectory: root.path);
      expect(
        result.exitCode,
        exit,
        reason: '${result.stdout}\n${result.stderr}',
      );
      return jsonDecode(result.stdout as String) as _Json;
    }

    const exploreArgs = ['explore', 'stock.reserve', '--max-cases', '2'];
    final sample = await run(exploreArgs, fixed: true);
    expect(sample['status'], 'sampled');
    expect(sample['exhausted'], isFalse);
    expect(sample['seed'], 42);
    expect(sample['maxCases'], 2);

    final report = await run(exploreArgs, seed: 91, exit: 1);
    expect(report['violations'], 1);
    final row = (report['failures'] as List<Object?>).single! as _Json;
    expect(row['confirmation'], 'confirmed');
    expect(row['seed'], 91);
    expect(row['maxCases'], 2);
    final reduced = row['reduced']! as String;
    final data = File(p.join(root.path, reduced)).readAsStringSync();
    expect(Trace.decode(data).steps, [
      {'op': 'reserve', 'stock': 1, 'count': 1},
    ]);
    final failed = await run(['replay', reduced], seed: 17, exit: 1);
    expect(failed['category'], 'order-rejected');
    final passed = await run(['replay', reduced], seed: 18, fixed: true);
    expect(passed['status'], 'passed');
  });
}
