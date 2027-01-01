import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:throwback/test_events.dart';
import 'package:throwback/throwback.dart' as tb;

import '../../../examples/search_replay.dart';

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
  requireCheck: true,
  requiredCoverage: const {'late-reply'},
  run: (run) async {
    final requests = SearchReplay(run);
    await tester.pumpWidget(_Search(guarded: guarded, lookup: requests.lookup));
    try {
      await requests.play(
        search: (query) async {
          await tester.enterText(find.byType(TextField), query);
          await tester.pump();
        },
        readView: (_) async {
          // Let the future settle, then render the state it produced.
          await tester.idle();
          await tester.pump();
          return tester.widget<Text>(find.byKey(_resultKey)).data!;
        },
        views: views,
      );
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
    }
  },
);

tb.Trace _load(String name) =>
    tb.Trace.decode(File('../../examples/$name.json').readAsStringSync());

void _recordSavedReplay(
  tb.ReplayResult result, {
  required String outcome,
  required bool guarded,
}) {
  if (Platform.environment['THROWBACK_EVENTS'] != '1') return;
  final file = outcome == 'error' ? 'stale-search' : 'stale-success';
  recordReplay(
    result,
    path: '../../examples/$file.json',
    expectedCategory: guarded ? null : 'stale-$outcome',
  );
}

void _testOrder(
  tb.Trace trace, {
  required String outcome,
  required bool guarded,
  required bool isLate,
}) {
  final implementation = guarded ? 'guarded' : 'buggy';
  final order = isLate ? 'BA' : 'AB';
  testWidgets('$implementation, order $order, A returns $outcome', (
    tester,
  ) async {
    final views = <String>[];
    final result = await tb.replay(
      _scenario(tester, guarded: guarded, views: views),
      trace,
      timeout: Duration.zero,
    );
    final stale = outcome == 'error' ? 'error' : 'dar';
    final fails = isLate && !guarded;
    if (isLate) {
      _recordSavedReplay(result, outcome: outcome, guarded: guarded);
    }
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

void main() {
  for (final outcome in ['error', 'success']) {
    final late = _load(outcome == 'error' ? 'stale-search' : 'stale-success');
    final early = late.withSteps([
      ...late.steps.take(2),
      ...late.steps.skip(2).toList().reversed,
    ]);
    for (final guarded in [true, false]) {
      _testOrder(late, outcome: outcome, guarded: guarded, isLate: true);
      _testOrder(early, outcome: outcome, guarded: guarded, isLate: false);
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
