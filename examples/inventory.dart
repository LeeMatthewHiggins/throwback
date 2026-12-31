// A two-slot bin must never let a withdrawal make its stock negative.
import 'dart:convert';
import 'dart:io';

import 'package:throwback/model.dart';
import 'package:throwback/throwback.dart';

FiniteModel<int> inventoryModel({required bool fixed}) => FiniteModel<int>(
  initial: const [
    (action: {'op': 'open', 'stock': 1}, state: 1),
  ],
  key: (stock) => stock,
  successors: (stock) sync* {
    if (stock < 2) yield (action: {'op': 'add'}, state: stock + 1);
    final next = fixed && stock == 0 ? 0 : stock - 1;
    yield (action: {'op': 'take'}, state: next);
  },
  violation: (stock) => stock < 0 ? 'underflow' : null,
);

Scenario inventory({required bool fixed}) => Scenario(
  id: 'inventory',
  invariant: 'nonnegative',
  requireCheck: true,
  run: (run) {
    int? stock;
    for (final step in run.steps) {
      switch (step) {
        case {'op': 'open', 'stock': final int n}
            when stock == null && n >= 0 && n <= 2:
          stock = n;
        case {'op': 'add'} when stock != null && stock < 2:
          stock++;
        case {'op': 'take'} when stock != null:
          if (!fixed || stock > 0) stock--;
        default:
          run.invalid('Invalid inventory action');
      }
      run.check(stock >= 0, 'underflow', actual: stock);
    }
  },
);

Future<void> main() async {
  final broken = await inventoryModel(
    fixed: false,
  ).check(inventory(fixed: false));
  if (broken.outcome != Outcome.violation) {
    throw StateError('Expected underflow');
  }
  final trace = broken.reproduction!.trace;
  final fixed = inventory(fixed: true);
  final saved = Trace.decode(
    await File.fromUri(
      Platform.script.resolve('inventory.json'),
    ).readAsString(),
  );
  if (saved.encode() != trace.encode()) throw StateError('Unexpected trace');
  final result = await replay(fixed, saved);
  if (result.status != Status.passed) throw StateError(result.message);

  final model = inventoryModel(fixed: true);
  final complete = await model.check(fixed, maxDepth: 1);
  final partial = await model.check(fixed, maxStates: 2);
  if (!complete.complete || partial.outcome != Outcome.sampled) {
    throw StateError('Unexpected search outcomes');
  }
  for (final report in [broken, complete, partial]) {
    print(jsonEncode(report.toJson()));
  }
}
