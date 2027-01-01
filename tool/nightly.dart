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

Future<void> main(List<String> args) async {
  final search = searchScenario(guard: true);
  exitCode = await runThrowback(args, [
    Scenario(
      id: search.id,
      version: search.version,
      invariant: search.invariant,
      cases: nightlyCases,
      run: search.run,
      simplify: search.simplify,
      requiredCoverage: search.requiredCoverage,
      requireCheck: true,
    ),
  ]);
}
