// An old retry can replace a newer result even after cancelling debounce.
import 'dart:async';
import 'dart:io';

import 'package:throwback/clock.dart';
import 'package:throwback/throwback.dart';

final class DebouncedSearch {
  DebouncedSearch(this._clock, this._guarded);

  final VirtualClock _clock;
  final bool _guarded;
  int _generation = 0;
  void Function()? _cancel;
  void Function(String)? onView;
  String view = 'idle';

  void type(String query) {
    final generation = ++_generation;
    _cancel?.call();
    _show('loading');
    _cancel = _clock.schedule(
      const Duration(milliseconds: 300),
      () => _fetch(query, generation),
    );
  }

  void _fetch(String query, int generation, {bool retry = false}) {
    _clock.schedule(const Duration(milliseconds: 50), () {
      // The first attempt for 'dar' hits a transient failure.
      if (query == 'dar' && !retry) {
        _clock.schedule(
          const Duration(milliseconds: 450),
          () => _fetch(query, generation, retry: true),
        );
      } else if (!_guarded || generation == _generation) {
        _show(query);
      }
    });
  }

  void _show(String text) {
    view = text;
    onView?.call(text);
  }
}

const _steps = <Step>[
  {'op': 'type', 'query': 'd'},
  {'op': 'type', 'query': 'dar'},
  {'op': 'advance', 'ms': 300},
  {'op': 'type', 'query': 'dart'},
  {'op': 'advance', 'ms': 350},
  {'op': 'advance', 'ms': 550},
];

Scenario debounceScenario({
  required bool guarded,
  Future<void> Function(SearchSession session)? drive,
}) => Scenario(
  id: 'search.debounce',
  invariant: 'latest-query-visible',
  requireCheck: true,
  cases: () => [_steps],
  run: (run) => withVirtualClock(run, (clock) {
    final session = SearchSession._(run, clock, guarded);
    if (drive != null) return drive(session);
    return session.play(
      type: session.search.type,
      read: () => session.search.view,
    );
  }),
);

/// The controller and widget supply different ways to type and read text.
final class SearchSession {
  SearchSession._(this._run, this._clock, bool guarded)
    : search = DebouncedSearch(_clock, guarded);

  final Replay _run;
  final VirtualClock _clock;
  final DebouncedSearch search;

  Future<void> play({
    required FutureOr<void> Function(String) type,
    required FutureOr<String> Function() read,
  }) async {
    String? latest;
    for (final step in _run.steps) {
      switch (step) {
        case {'op': 'type', 'query': final String query} when query.isNotEmpty:
          latest = query;
          await type(query);
        case {'op': 'advance', 'ms': final int ms} when ms >= 0 && ms <= 60000:
          _clock.advance(Duration(milliseconds: ms));
          final actual = await read();
          if (latest != null && actual != 'loading') {
            _run.check(
              actual == latest,
              'stale-retry',
              expected: latest,
              actual: actual,
            );
          }
        default:
          _run.invalid('Invalid debounce action');
      }
    }
  }
}

Future<void> main() async {
  final buggy = debounceScenario(guarded: false);
  final failure = (await explore(buggy)).violations.single;
  final reduced = await shrink(buggy, failure);
  final saved = Trace.decode(
    await File.fromUri(Platform.script.resolve('debounce.json')).readAsString(),
  );
  if (saved.encode() != reduced.best.trace.encode()) {
    throw StateError('The reduction differs from the saved schedule');
  }
  final fixed = await replay(debounceScenario(guarded: true), saved);
  if (fixed.status != Status.passed) throw StateError(fixed.message);
  print(
    'Reduced ${failure.trace.steps.length} steps to ${saved.steps.length}. '
    'The guarded controller passed.',
  );
}
