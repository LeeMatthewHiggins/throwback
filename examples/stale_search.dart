// The same scenario runs against deliberately broken and guarded controllers.
import 'dart:async';
import 'dart:io';

import 'package:throwback/throwback.dart';

class _Search {
  _Search(this.guard);
  final bool guard;
  int _latest = 0;
  String view = 'idle';

  Future<void> start(Future<String> response) async {
    final request = ++_latest;
    view = 'loading';
    String result;
    try {
      result = await response;
    } on StateError {
      result = 'error';
    }
    if (!guard || request == _latest) view = result;
  }
}

typedef _Pending = ({
  Completer<String> response,
  String query,
  Future<void> applied,
});

Iterable<List<Step>> searchCases() sync* {
  for (final order in ['AB', 'BA']) {
    for (final outcome in ['success', 'error']) {
      yield [
        {'op': 'search', 'id': 'A', 'query': 'dar'},
        {'op': 'search', 'id': 'B', 'query': 'dart'},
        for (final id in order.split(''))
          {
            'op': 'complete',
            'id': id,
            'outcome': id == 'A' ? outcome : 'success',
          },
      ];
    }
  }
}

Scenario searchScenario({required bool guard, List<String>? views}) => Scenario(
  id: 'search.latest-result',
  invariant: 'latest-success-remains-visible',
  cases: searchCases,
  simplify: (step) sync* {
    if (step case {
      'op': 'search',
      'query': final String query,
    } when query.length > 1) {
      yield {...step, 'query': query.substring(0, 1)};
      yield {...step, 'query': query.substring(query.length - 1)};
    }
  },
  run: (run) async {
    final search = _Search(guard);
    final pending = <String, _Pending>{};
    final queries = <String, String>{};
    String? latest;
    String? expected;

    for (final step in run.steps) {
      switch (step) {
        case {
          'op': 'search',
          'id': final String id,
          'query': final String query,
        }:
          if (queries.containsKey(id) || queries.containsValue(query)) {
            run.invalid('Each search needs a distinct ID and query');
          }
          queries[id] = query;
          latest = id;
          expected = null;
          final response = Completer<String>();
          pending[id] = (
            response: response,
            query: query,
            applied: search.start(response.future),
          );
        case {
          'op': 'complete',
          'id': final String id,
          'outcome': final String outcome,
        }:
          final call = pending.remove(id);
          if (call == null) run.invalid('No pending request $id');
          switch (outcome) {
            case 'success':
              if (id == latest) expected = call.query;
              call.response.complete(call.query);
            case 'error':
              call.response.completeError(StateError('Simulated failure'));
            default:
              run.invalid('Unknown completion outcome');
          }
          await call.applied;
          views?.add(search.view);
          if (expected != null && search.view != expected) {
            run.violate(
              'stale-$outcome',
              expected: expected,
              actual: search.view,
            );
          }
        default:
          run.invalid('Unknown search action');
      }
    }
    if (pending.isNotEmpty || queries.isEmpty) run.invalid('Incomplete search');
  },
);

Future<void> main() async {
  for (final guard in [false, true]) {
    final scenario = searchScenario(guard: guard);
    final report = await explore(scenario);
    final count = report.violations.length;
    if (!report.exhausted ||
        report.results.length != 4 ||
        count != (guard ? 0 : 2)) {
      throw StateError('Unexpected search outcomes');
    }
    for (final file in ['stale-search', 'stale-success']) {
      final source = File.fromUri(Platform.script.resolve('$file.json'));
      final result = await replay(
        scenario,
        Trace.decode(await source.readAsString()),
      );
      if (result.status != (guard ? Status.passed : Status.violation)) {
        throw StateError('Unexpected replay result for $file');
      }
    }
    print(
      '${guard ? "Guarded" : "Buggy"} controller: $count of 4 cases failed. Both saved traces matched.',
    );
  }
}
