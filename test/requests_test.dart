import 'dart:async';

import 'package:test/test.dart';
import 'package:throwback/requests.dart';
import 'package:throwback/throwback.dart';

import '../examples/search_replay.dart';

typedef _Requests = ControlledRequests<String, int>;

Scenario _scenario(FutureOr<void> Function(_Requests) body) => Scenario(
  id: 'requests',
  invariant: 'requests-settle',
  run: (run) async {
    final requests = _Requests(run);
    await body(requests);
    requests.finish();
  },
);

void main() {
  test(
    'responses settle in trace order with fresh IDs for each replay',
    () async {
      final scenario = _scenario((requests) async {
        final first = requests.start('A');
        final second = requests.start('B');
        requests.complete('B', 2);
        expect(await second, 2);
        expect(requests.isPending('A'), isTrue);
        expect(requests.isPending('B'), isFalse);
        requests.complete('A', 1);
        expect(await first, 1);
      });
      final trace = scenario.trace([]);
      for (var i = 0; i < 2; i++) {
        final result = await replay(scenario, trace);
        expect(result.status, Status.passed, reason: result.message);
      }
    },
  );

  test('a simulated error reaches a late listener without escaping', () async {
    final scenario = _scenario((requests) async {
      final response = requests.start('A');
      final error = StateError('simulated');
      requests.fail('A', error);
      await Future<void>.value();
      await expectLater(response, throwsA(same(error)));
    });
    final result = await replay(scenario, scenario.trace([]));
    expect(result.status, Status.passed, reason: result.message);
  });

  test('a dropped lookup cannot pass after a successful check', () async {
    final scenario = Scenario(
      id: 'search',
      invariant: 'latest-wins',
      run: (run) {
        final service = SearchReplay(run);
        return service.play(
          search: (query) {
            if (query == 'first') unawaited(service.lookup(query));
          },
          readView: (query) async => query,
        );
      },
    );
    final trace = scenario.trace([
      {'op': 'search', 'id': 'A', 'query': 'first'},
      {'op': 'complete', 'id': 'A', 'outcome': 'success'},
      {'op': 'search', 'id': 'B', 'query': 'dropped'},
    ]);
    final result = await replay(scenario, trace);
    expect(result.checks, 1);
    expect(result.status, Status.inconclusive);
    expect(result.message, 'Search did not start a request');
  });

  const id = 'private-test-input';
  final invalid = <(String, void Function(_Requests), String)>[
    (
      'duplicate start',
      (requests) {
        unawaited(requests.start(id));
        unawaited(requests.start(id));
      },
      'Duplicate request',
    ),
    (
      'reused ID',
      (requests) {
        unawaited(requests.start(id));
        requests.complete(id, 1);
        unawaited(requests.start(id));
      },
      'Duplicate request',
    ),
    (
      'missing request',
      (requests) => requests.complete(id, 1),
      'No pending request',
    ),
    (
      'second response',
      (requests) {
        unawaited(requests.start(id));
        requests.fail(id, StateError(id));
        requests.complete(id, 1);
      },
      'No pending request',
    ),
    (
      'missing failure',
      (requests) => requests.fail(id, StateError(id)),
      'No pending request',
    ),
    (
      'unfinished',
      (requests) => unawaited(requests.start(id)),
      'Unfinished requests',
    ),
    (
      'after finish',
      (requests) {
        requests.finish();
        unawaited(requests.start(id));
      },
      'Request started after finish',
    ),
  ];
  for (final (name, body, message) in invalid) {
    test('$name is inconclusive and hides the request ID', () async {
      final scenario = _scenario(body);
      final result = await replay(scenario, scenario.trace([]));
      expect(result.status, Status.inconclusive);
      expect(result.category, isNull);
      expect(result.message, message);
      expect(result.message, isNot(contains(id)));
    });
  }
}
