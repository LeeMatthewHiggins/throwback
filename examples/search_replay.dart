import 'dart:async';

import 'package:throwback/throwback.dart';

/// One fake search service per replay. The controller and widget supply
/// different ways to start a search and observe its result.
final class SearchReplay {
  SearchReplay(this._run);

  final Replay _run;
  final _queries = <String, String>{};
  final _pending = <String, Completer<String>>{};
  String? _latest;
  String? _expected;

  Future<String> lookup(String query) {
    final response = Completer<String>();
    _pending[query] = response;
    return response.future;
  }

  Future<void> play({
    required FutureOr<void> Function(String query) search,
    required Future<String> Function(String query) readView,
    List<String>? views,
  }) async {
    for (final step in _run.steps) {
      switch (step) {
        case {
          'op': 'search',
          'id': final String id,
          'query': final String query,
        }:
          _start(id, query);
          await search(query);
        case {
          'op': 'complete',
          'id': final String id,
          'outcome': final String outcome,
        }:
          final query = _complete(id, outcome);
          final actual = await readView(query);
          views?.add(actual);
          _checkView(id, outcome, actual);
        default:
          _run.invalid('Unknown search action');
      }
    }
    if (_pending.isNotEmpty || _queries.isEmpty) {
      _run.invalid('Incomplete search');
    }
  }

  void _checkView(String id, String outcome, String actual) {
    final expected = _expected;
    if (expected == null) return;
    if (id != _latest) _run.cover('late-reply');
    _run.check(
      actual == expected,
      'stale-$outcome',
      expected: expected,
      actual: actual,
    );
  }

  void _start(String id, String query) {
    if (_queries.containsKey(id) || _queries.containsValue(query)) {
      _run.invalid('Each search needs a distinct ID and query');
    }
    _queries[id] = query;
    _latest = id;
    _expected = null;
  }

  String _complete(String id, String outcome) {
    final query = _queries[id];
    final response = _pending.remove(query);
    if (query == null || response == null) _run.invalid('No pending request');
    switch (outcome) {
      case 'success':
        if (id == _latest) _expected = query;
        response.complete(query);
      case 'error':
        response.completeError(StateError('Simulated failure'));
      default:
        _run.invalid('Unknown completion outcome');
    }
    return query;
  }
}
