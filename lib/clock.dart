/// Deterministic, app-owned timers for a single Throwback replay.
library;

import 'dart:async';
import 'dart:collection';

import 'throwback.dart';

typedef _Alarm = ({Duration due, int sequence, FutureOr<void> Function() fire});

/// Give [body] a fresh clock. Unfinished timers or unsupported scheduling
/// make the replay inconclusive. The callback budget spans all advances.
Future<void> withVirtualClock(
  Replay run,
  FutureOr<void> Function(VirtualClock clock) body, {
  int maxCallbacks = 1000,
}) async {
  if (maxCallbacks < 1) throw ArgumentError.value(maxCallbacks, 'maxCallbacks');
  final clock = VirtualClock._(run, maxCallbacks);
  await body(clock);
  if (clock._pending.isNotEmpty) run.invalid('Pending virtual timer');
}

/// A monotonic clock that starts at zero and moves only on [advance].
final class VirtualClock {
  VirtualClock._(this._run, this._remaining);
  final Replay _run;
  final _pending = SplayTreeSet<_Alarm>((a, b) {
    final byTime = a.due.compareTo(b.due);
    return byTime != 0 ? byTime : a.sequence.compareTo(b.sequence);
  });
  int _remaining;
  int _next = 0;
  bool _advancing = false;
  Duration _elapsed = Duration.zero;

  /// Inside a callback this is its scheduled time.
  Duration get elapsed => _elapsed;

  Duration _deadline(Duration delay) {
    final deadline = _elapsed + delay;
    if (delay.isNegative || deadline < _elapsed) {
      _run.invalid('Invalid virtual duration');
    }
    return deadline;
  }

  /// Queue a synchronous callback. The returned function cancels it.
  /// Cancelling twice or after the callback has started has no effect.
  void Function() schedule(Duration delay, FutureOr<void> Function() callback) {
    final alarm = (due: _deadline(delay), sequence: _next++, fire: callback);
    _pending.add(alarm);
    return () => _pending.remove(alarm);
  }

  /// Run through the target time, including callbacks due exactly then.
  /// Equal deadlines use insertion order, including new zero-delay timers.
  void advance(Duration delta) {
    if (_advancing) _run.invalid('Recursive clock advance');
    final target = _deadline(delta);
    _advancing = true;
    try {
      while (_pending.isNotEmpty && _pending.first.due <= target) {
        if (_remaining-- <= 0) _run.invalid('Virtual callback limit reached');
        final alarm = _pending.first;
        _pending.remove(alarm);
        _elapsed = alarm.due;
        _fire(alarm.fire);
      }
      _elapsed = target;
    } finally {
      _advancing = false;
    }
  }

  void _fire(FutureOr<void> Function() callback) {
    Never unsupported() =>
        _run.invalid('Unsupported asynchronous timer callback');
    if (callback is Future<void> Function()) unsupported();
    final result = runZoned(
      callback,
      zoneSpecification: ZoneSpecification(
        createTimer: (_, _, _, _, _) => unsupported(),
        createPeriodicTimer: (_, _, _, _, _) => unsupported(),
        scheduleMicrotask: (_, _, _, _) => unsupported(),
      ),
    );
    if (result is Future<void>) {
      result.ignore();
      unsupported();
    }
  }
}
