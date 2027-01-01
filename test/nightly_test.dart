import 'dart:convert';

import 'package:test/test.dart';

import '../tool/nightly.dart' show nightlyCases;

void main() {
  test('five searches cover 120 orders and 16 stale outcomes each', () {
    final orders = <String, Set<String>>{};
    for (final steps in nightlyCases()) {
      final order = jsonEncode(steps.skip(5).map((s) => s['id']).toList());
      final outcomes = steps.skip(5).map((s) => s['outcome']).toList();
      expect((orders[order] ??= {}).add(jsonEncode(outcomes)), isTrue);
      expect(
        steps.singleWhere(
          (s) => s['id'] == 'darts' && s['op'] == 'complete',
        )['outcome'],
        'success',
      );
    }
    expect(orders, hasLength(120));
    expect(orders.values, everyElement(hasLength(16)));
  });
}
