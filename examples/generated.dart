// A shop must accept an order for exactly the stock it has left.
import 'dart:io';

import 'package:throwback/cli.dart';
import 'package:throwback/throwback.dart';

Scenario stockScenario({required int seed, required bool fixed}) => Scenario(
  id: 'stock.reserve',
  invariant: 'accept-available-orders',
  requireCheck: true,
  samples: SeededCases(
    seed: seed,
    build: (draw) {
      final stock = draw.pick([10, 50, 100]);
      final count = draw.integer(1, stock, boundaries: true);
      return [
        {'op': 'reserve', 'stock': stock, 'count': count},
      ];
    },
  ),
  simplify: (step) sync* {
    yield {'op': 'reserve', 'stock': 1, 'count': 1};
  },
  run: (run) {
    for (final step in run.steps) {
      if (step case {
        'op': 'reserve',
        'stock': final int stock,
        'count': final int count,
      } when count > 0 && count <= stock) {
        final accepted = fixed ? count <= stock : count < stock;
        run.check(accepted, 'order-rejected', expected: true, actual: accepted);
      } else {
        run.invalid('Expected a positive order within the available stock');
      }
    }
  },
);

Future<void> main(List<String> args) async {
  const seed = int.fromEnvironment('SEED', defaultValue: 42);
  const fixed = bool.fromEnvironment('FIXED');
  exitCode = await runThrowback(args, [
    stockScenario(seed: seed, fixed: fixed),
  ]);
}
