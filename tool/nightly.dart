// The broader search shares the controller and replay schema with the demo.
import 'dart:io';

import 'package:throwback/cli.dart';
import 'package:throwback/throwback.dart';

import '../examples/stale_search.dart';

const _queries = ['d', 'da', 'dar', 'dart', 'darts'];

Iterable<List<Step>> _completions(List<String> pending) sync* {
  if (pending.isEmpty) {
    yield [];
    return;
  }
  for (final id in pending) {
    final rest = pending.where((other) => other != id).toList();
    for (final tail in _completions(rest)) {
      for (final outcome in ['success', if (id != _queries.last) 'error']) {
        yield [
          {'op': 'complete', 'id': id, 'outcome': outcome},
          ...tail,
        ];
      }
    }
  }
}

Iterable<List<Step>> nightlyCases() sync* {
  for (final order in _completions(_queries)) {
    yield [
      for (final query in _queries)
        {'op': 'search', 'id': query, 'query': query},
      ...order,
    ];
  }
}

bool _validStart(List<Step> steps) {
  if (steps.length != 2 * _queries.length) return false;
  for (final (index, query) in _queries.indexed) {
    final step = steps[index];
    if (step['op'] != 'search' ||
        step['id'] != query ||
        step['query'] != query) {
      return false;
    }
  }
  return true;
}

bool _recordHistory(Map<String, Set<int>> orders, List<Step> steps) {
  if (!_validStart(steps)) return false;
  final pending = _queries.toSet();
  final order = <String>[];
  var errors = 0;
  for (final step in steps.skip(_queries.length)) {
    final id = step['id'];
    if (step['op'] != 'complete' || id is! String || !pending.remove(id)) {
      return false;
    }
    order.add(id);
    if (step['outcome'] == 'error' && id != _queries.last) {
      errors |= 1 << _queries.indexOf(id);
    } else if (step['outcome'] != 'success') {
      return false;
    }
  }
  return (orders[order.join(',')] ??= {}).add(errors);
}

bool _completeMatrix(List<ReplayResult> results) {
  final orders = <String, Set<int>>{};
  for (final result in results) {
    if (!_recordHistory(orders, result.trace.steps)) return false;
  }
  return orders.length == 120 && orders.values.every((set) => set.length == 16);
}

Scenario nightlyScenario({
  Iterable<List<Step>> Function() cases = nightlyCases,
}) {
  final search = searchScenario(guard: true);
  return Scenario(
    id: search.id,
    version: search.version,
    invariant: search.invariant,
    cases: cases,
    verifyCases: _completeMatrix,
    run: search.run,
    simplify: search.simplify,
    requiredCoverage: search.requiredCoverage,
    requireCheck: true,
  );
}

Future<void> main(List<String> args) async {
  exitCode = await runThrowback(args, [nightlyScenario()]);
}
