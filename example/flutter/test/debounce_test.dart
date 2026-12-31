import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:throwback/throwback.dart' as tb;

import '../../../examples/debounce.dart';

const _result = Key('debounce-result');

Future<void> _drive(
  WidgetTester tester,
  SearchSession session,
  List<String> views,
) async {
  final view = ValueNotifier(session.search.view);
  session.search.onView = (value) => view.value = value;
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Column(
          children: [
            TextField(onChanged: session.search.type, showCursor: false),
            ValueListenableBuilder<String>(
              valueListenable: view,
              builder: (_, text, _) => Text(text, key: _result),
            ),
          ],
        ),
      ),
    ),
  );
  try {
    await session.play(
      type: (query) => tester.enterText(find.byType(TextField), query),
      read: () async {
        await tester.pump();
        final actual = tester.widget<Text>(find.byKey(_result)).data!;
        views.add(actual);
        return actual;
      },
    );
  } finally {
    session.search.onView = null;
    await tester.pumpWidget(const SizedBox.shrink());
    view.dispose();
  }
}

void main() {
  final trace = tb.Trace.decode(
    File('../../examples/debounce.json').readAsStringSync(),
  );
  for (final guarded in [true, false]) {
    testWidgets('a late retry after debounce, guarded=$guarded', (
      tester,
    ) async {
      final views = <String>[];
      final scenario = debounceScenario(
        guarded: guarded,
        drive: (session) => _drive(tester, session, views),
      );
      final result = await tb.replay(scenario, trace, timeout: Duration.zero);
      expect(
        result.status,
        guarded ? tb.Status.passed : tb.Status.violation,
        reason: result.message,
      );
      expect(views, ['loading', guarded ? 'dart' : 'dar']);
      if (!guarded) {
        expect(result.category, 'stale-retry');
        expect(result.step, 4);
        expect(result.expected, 'dart');
        expect(result.actual, 'dar');
      }
    });
  }
}
