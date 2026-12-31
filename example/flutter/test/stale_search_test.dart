import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:throwback/throwback.dart' as tb;

const _resultKey = Key('result');

/// A request guard is the only difference between the two implementations.
class _Search extends StatefulWidget {
  const _Search({required this.lookup, required this.guarded});

  final Future<String> Function(String) lookup;
  final bool guarded;

  @override
  State<_Search> createState() => _SearchState();
}

class _SearchState extends State<_Search> {
  int _latest = 0;
  String _result = 'idle';

  Future<void> _search(String query) async {
    final request = ++_latest;
    setState(() => _result = 'loading');
    String value;
    try {
      value = await widget.lookup(query);
    } on StateError {
      value = 'error';
    }
    if (!mounted || (widget.guarded && request != _latest)) return;
    setState(() => _result = value);
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: Scaffold(
      body: Column(
        children: [
          TextField(onChanged: _search, showCursor: false),
          Text(_result, key: _resultKey),
        ],
      ),
    ),
  );
}

tb.Scenario _scenario(
  WidgetTester tester, {
  required bool guarded,
  required List<String> views,
}) => tb.Scenario(
  id: 'search.latest-result',
  invariant: 'latest-success-remains-visible',
  run: (run) async {
    final queries = <String, String>{};
    final pending = <String, Completer<String>>{};
    String? latest;
    String? expected;

    await tester.pumpWidget(
      _Search(
        guarded: guarded,
        lookup: (query) => (pending[query] = Completer<String>()).future,
      ),
    );
    try {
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
            await tester.enterText(find.byType(TextField), query);
            await tester.pump();

          case {
            'op': 'complete',
            'id': final String id,
            'outcome': final String outcome,
          }:
            final query = queries[id];
            final response = pending.remove(query);
            if (query == null || response == null) {
              run.invalid('No pending request');
            }
            switch (outcome) {
              case 'success':
                if (id == latest) expected = query;
                response.complete(query);
              case 'error':
                response.completeError(StateError('Simulated failure'));
              default:
                run.invalid('Unknown completion outcome');
            }
            // Let the future settle, then render the state it produced.
            await tester.idle();
            await tester.pump();
            final actual = tester.widget<Text>(find.byKey(_resultKey)).data!;
            views.add(actual);
            if (expected != null && actual != expected) {
              run.violate('stale-$outcome', expected: expected, actual: actual);
            }

          default:
            run.invalid('Unknown search action');
        }
      }
      if (pending.isNotEmpty || queries.isEmpty)
        run.invalid('Incomplete search');
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
    }
  },
);

tb.Trace _load(String name) =>
    tb.Trace.decode(File('../../examples/$name.json').readAsStringSync());

void main() {
  for (final outcome in ['error', 'success']) {
    final late = _load(outcome == 'error' ? 'stale-search' : 'stale-success');
    final early = late.withSteps([
      ...late.steps.take(2),
      ...late.steps.skip(2).toList().reversed,
    ]);
    final stale = outcome == 'error' ? 'error' : 'dar';
    for (final guarded in [true, false]) {
      final implementation = guarded ? 'guarded' : 'buggy';
      for (final isLate in [true, false]) {
        final order = isLate ? 'BA' : 'AB';
        testWidgets('$implementation, order $order, A returns $outcome', (
          tester,
        ) async {
          final views = <String>[];
          final result = await tb.replay(
            _scenario(tester, guarded: guarded, views: views),
            isLate ? late : early,
            timeout: Duration.zero,
          );
          final fails = isLate && !guarded;
          expect(
            result.status,
            fails ? tb.Status.violation : tb.Status.passed,
            reason: result.message,
          );
          if (fails) {
            expect(result.category, 'stale-$outcome');
            expect(result.step, 4);
            expect(result.expected, 'dart');
            expect(result.actual, stale);
          }
          expect(
            views,
            isLate
                ? ['dart', guarded ? 'dart' : stale]
                : [guarded ? 'loading' : stale, 'dart'],
          );
        });
      }
    }
  }

  testWidgets('an empty search trace is inconclusive', (tester) async {
    final trace = _load('stale-search');
    final result = await tb.replay(
      _scenario(tester, guarded: true, views: []),
      trace.withSteps([]),
      timeout: Duration.zero,
    );
    expect(result.status, tb.Status.inconclusive);
    expect(result.message, 'Incomplete search');
  });

  testWidgets('a completion without a request is inconclusive', (tester) async {
    final trace = _load('stale-search');
    final result = await tb.replay(
      _scenario(tester, guarded: true, views: []),
      trace.withSteps([trace.steps.last]),
      timeout: Duration.zero,
    );
    expect(result.status, tb.Status.inconclusive);
    expect(result.message, contains('No pending request'));
  });
}
