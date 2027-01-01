import 'dart:convert';

import 'package:throwback/test_events.dart';

typedef _Json = Map<String, Object?>;

const _error = '../../examples/stale-search.json';
const _success = '../../examples/stale-success.json';
const _search = (
  scenario: 'search.latest-result',
  scenarioVersion: 1,
  invariant: 'latest-success-remains-visible',
);

// Independent of the widget registration loop. Only BA uses a saved replay.
// A null category requires a guarded pass, a null pair an unmarked test.
const _required = <String, (String, String?)?>{
  'guarded, order BA, A returns error': (_error, null),
  'buggy, order BA, A returns error': (_error, 'stale-error'),
  'guarded, order BA, A returns success': (_success, null),
  'buggy, order BA, A returns success': (_success, 'stale-success'),
  'guarded, order AB, A returns error': null,
  'buggy, order AB, A returns error': null,
  'guarded, order AB, A returns success': null,
  'buggy, order AB, A returns success': null,
  'an empty search trace is inconclusive': null,
  'a completion without a request is inconclusive': null,
};

/// Check this checkout's whole widget suite, including tests without markers.
_Json widgetReport(List<String> lines, int runnerExitCode) {
  final report = testReport(
    lines,
    runner: TestRunner.flutter,
    runnerExitCode: runnerExitCode,
    requiredPaths: const [],
    requiredIdentities: const {_error: _search, _success: _search},
  );
  if (report['status'] != 'passed') return report;

  final markers = {
    for (final key in ['results', 'demonstrations'])
      for (final row in (report[key] as List<Object?>).cast<_Json>())
        row['testID']: (row['path'], row['expectedCategory']),
  };
  final pending = {..._required};
  var unexpected = false;
  for (final (id, name) in _visibleTests(lines)) {
    if (!pending.containsKey(name) || pending[name] != markers[id]) {
      unexpected = true;
    } else {
      pending.remove(name);
    }
  }
  if (unexpected || pending.isNotEmpty) {
    return {
      ...report,
      'status': 'inconclusive',
      'exitCode': 2,
      'missingWidgetTests': pending.keys.toList(),
      'unexpectedWidgetTest': unexpected,
    };
  }
  return {...report, 'verifiedWidgetTests': _required.keys.toList()};
}

// testReport has already validated the stream, skips and test outcomes.
// Ignore the runner's hidden loader. Never include arbitrary names in output.
Iterable<(int, Object?)> _visibleTests(List<String> lines) sync* {
  final names = <int, Object?>{};
  for (final line in lines) {
    if (line.trim().isEmpty) continue;
    switch (jsonDecode(line)) {
      case {
        'type': 'testStart',
        'test': {'id': final int id, 'name': final name},
      }:
        names[id] = name;
      case {'type': 'testDone', 'testID': final int id, 'hidden': false}:
        yield (id, names[id]);
    }
  }
}
