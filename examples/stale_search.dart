// The same scenario runs against deliberately broken and guarded controllers.
import 'dart:io';

import 'package:throwback/throwback.dart';

import 'search_replay.dart';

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

/// Reject accidental file or socket access inside the Dart search demo.
/// This is a test guard for these APIs, not a sandbox for untrusted code.
Future<void> controlledSearch(Replay run, Future<void> Function() body) {
  Never unexpected() => run.invalid('Unexpected I/O in controlled search');
  return IOOverrides.runZoned(
    body,
    createFile: (_) => unexpected(),
    createDirectory: (_) => unexpected(),
    socketConnect: (_, _, {sourceAddress, sourcePort = 0, timeout}) =>
        unexpected(),
    socketStartConnect: (_, _, {sourceAddress, sourcePort = 0}) => unexpected(),
  );
}

Scenario searchScenario({required bool guard, List<String>? views}) => Scenario(
  id: 'search.latest-result',
  invariant: 'latest-success-remains-visible',
  requireCheck: true,
  recordSyntheticState: true,
  requiredCoverage: const {'late-reply'},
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
  run: (run) => controlledSearch(run, () {
    final requests = SearchReplay(run);
    final controller = _Search(guard);
    final applied = <String, Future<void>>{};
    return requests.play(
      search: (query) {
        applied[query] = controller.start(requests.lookup(query));
      },
      readView: (query) async {
        await applied.remove(query)!;
        return controller.view;
      },
      views: views,
    );
  }),
);

Future<void> _checkSavedTraces(Scenario scenario, Status expected) async {
  for (final file in ['stale-search', 'stale-success']) {
    final source = File.fromUri(Platform.script.resolve('$file.json'));
    final result = await replay(
      scenario,
      Trace.decode(await source.readAsString()),
    );
    if (result.status != expected) {
      throw StateError('Unexpected replay result for $file');
    }
  }
}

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
    await _checkSavedTraces(scenario, guard ? Status.passed : Status.violation);
    print(
      '${guard ? "Guarded" : "Buggy"} controller: $count of 4 cases failed. Both saved traces matched.',
    );
  }
}
