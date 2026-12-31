/// Fake asynchronous requests whose responses are chosen by a scenario.
library;

import 'dart:async';

import 'throwback.dart';

/// Create one instance inside each [Scenario.run]. Use a distinct identifier
/// for each request, including retries. Call [finish] after the last step.
///
/// The application awaits the future from [start]. The scenario controls when
/// to [complete] or [fail] it and waits for the application to react.
final class ControlledRequests<K extends Object, V> {
  ControlledRequests(this._run);

  final Replay _run;
  final _started = <K>{};
  final _pending = <K, Completer<V>>{};
  bool _finished = false;

  /// Start one request. An identifier cannot be reused in this replay.
  Future<V> start(K id) {
    if (_finished) _run.invalid('Request started after finish');
    if (!_started.add(id)) _run.invalid('Duplicate request');
    final response = Completer<V>();
    _pending[id] = response;
    // The test may deliver an error before a consumer attaches its listener.
    // Other listeners still receive the original result, including errors.
    response.future.ignore();
    return response.future;
  }

  /// Check whether an action actually issued the expected request.
  bool isPending(K id) => _pending.containsKey(id);

  Completer<V> _take(K id) =>
      _pending.remove(id) ?? _run.invalid('No pending request');

  /// Deliver a successful response exactly once.
  void complete(K id, V value) => _take(id).complete(value);

  /// Deliver an application error exactly once.
  void fail(K id, Object error, [StackTrace? stackTrace]) =>
      _take(id).completeError(error, stackTrace);

  /// End a normal run. Any unfinished request makes the replay inconclusive.
  /// Use a fixed [reason] without input data.
  void finish({String reason = 'Unfinished requests'}) {
    if (_pending.isNotEmpty) _run.invalid(reason);
    _finished = true;
  }
}
