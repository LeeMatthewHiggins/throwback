import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:throwback/throwback.dart';

import '../examples/dallow_baseline.dart';

void main() {
  final saved = Trace.decode(
    File('examples/dallow-baseline.json').readAsStringSync(),
  );

  test('the parser matrix contains 30 distinct mutations', () {
    final cases = baselineScenario((_) => 'accepted').cases!();
    final mutations = cases.map((steps) => jsonEncode(steps[1]));
    expect(mutations, hasLength(30));
    expect(mutations.toSet(), hasLength(30));
  });

  test('reduction keeps the malformed kind and removes the controls', () async {
    final scenario = baselineScenario((document) {
      final baseline = jsonDecode(document) as Map<String, Object?>;
      final entries = baseline['findings']! as List<Object?>;
      final entry = entries.single! as Map<String, Object?>;
      return entry['kind'] is int ? 'TypeError' : 'accepted';
    });
    final campaign = await explore(scenario);
    final failure = campaign.violations.singleWhere(
      (result) => result.actual == 'TypeError',
    );
    expect(failure.trace.steps, hasLength(2));
    final reduction = await shrink(scenario, failure);
    expect(reduction.best.trace.toJson(), saved.toJson());
    expect(reduction.best.actual, 'TypeError');
    expect(reduction.best.category, 'unexpected-parser-result');
  });

  test('only the documented rejection passes a malformed input', () async {
    for (final (parse, expected) in <(String Function(String), Status)>[
      ((_) => 'GateException', Status.passed),
      ((_) => 'accepted', Status.violation),
      ((_) => 'TypeError', Status.violation),
      ((_) => throw StateError('unrelated'), Status.inconclusive),
    ]) {
      final result = await replay(baselineScenario(parse), saved);
      expect(result.status, expected);
    }
  });
}
