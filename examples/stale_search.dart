// Executable example for the project plan. Requires only the Dart SDK.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

enum Outcome { success, error }

class _Search {
  _Search({required this.guard});

  final bool guard;
  int _latest = 0;
  String view = 'idle';

  Future<void> start(Future<String> response) async {
    final request = ++_latest;
    view = 'loading';
    try {
      final result = await response;
      if (!guard || request == _latest) view = result;
    } on StateError {
      if (!guard || request == _latest) view = 'error';
    }
  }
}

typedef _Pending = ({
  Completer<String> response,
  String query,
  Future<void> applied,
});

// The example deliberately supports just two requests and no real network.
Future<String> _replay(
  List<Map<String, dynamic>> steps, {
  required bool guard,
}) async {
  final search = _Search(guard: guard);
  final pending = <String, _Pending>{};
  final started = <String>{};

  for (final step in steps) {
    switch (step) {
      case {'op': 'search', 'id': String id, 'query': String query}:
        if (!started.add(id)) throw FormatException('Duplicate request $id');
        final response = Completer<String>();
        pending[id] = (
          response: response,
          query: query,
          applied: search.start(response.future),
        );
      case {'op': 'complete', 'id': String id, 'outcome': String outcome}:
        final call = pending.remove(id);
        if (call == null) throw FormatException('No pending request $id');
        switch (Outcome.values.byName(outcome)) {
          case Outcome.success:
            call.response.complete(call.query);
          case Outcome.error:
            call.response.completeError(StateError('Simulated failure'));
        }
        // Wait for this update before delivering the next completion.
        await call.applied;
      default:
        throw FormatException('Unknown step $step');
    }
  }
  if (pending.isNotEmpty) throw const FormatException('Missing completion');
  return search.view;
}

List<Map<String, dynamic>> _readExample() {
  final file = File.fromUri(Platform.script.resolve('stale-search.json'));
  final trace = jsonDecode(file.readAsStringSync());
  if (trace case {
    'schemaVersion': 1,
    'scenario': 'search.latest-result',
    'scenarioVersion': 1,
    'invariant': 'latest-success-remains-visible',
    'steps': List<dynamic> steps,
  }) {
    return steps.cast<Map<String, dynamic>>();
  }
  throw const FormatException('Unexpected example or trace version');
}

Future<void> main() async {
  final trace = _readExample();
  final buggy = await _replay(trace, guard: false);
  final fixed = await _replay(trace, guard: true);
  if (buggy != 'error' || fixed != 'dart') {
    throw StateError('The saved example did not reproduce the stale error');
  }
  print('Saved example reproduced. Buggy view = $buggy, fixed view = $fixed.');
  print('Order   A outcome   Buggy   Fixed');
  for (final order in ['AB', 'BA']) {
    for (final outcome in Outcome.values) {
      final steps = [
        ...trace.take(2),
        for (final id in order.split(''))
          {
            'op': 'complete',
            'id': id,
            'outcome': id == 'A' ? outcome.name : 'success',
          },
      ];
      final observed = await _replay(steps, guard: false);
      final guarded = await _replay(steps, guard: true);
      print(
        '${order.padRight(8)}${outcome.name.padRight(12)}${observed.padRight(8)}$guarded',
      );
      final stale = outcome == Outcome.success ? 'dar' : 'error';
      final expectedBug = order == 'AB' ? 'dart' : stale;
      if (observed != expectedBug || guarded != 'dart') {
        throw StateError('Unexpected behaviour for $order and ${outcome.name}');
      }
    }
  }
}
