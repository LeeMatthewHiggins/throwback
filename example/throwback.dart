// Run with dart run example/throwback.dart from the Throwback checkout.
import 'package:throwback/throwback.dart';

Scenario counter({required bool guarded}) => Scenario(
  id: 'counter',
  invariant: 'never-negative',
  requireCheck: true,
  cases: () => [
    [
      {'op': 'reset'},
      {'op': 'decrement'},
    ],
  ],
  run: (run) {
    var value = 0;
    for (final step in run.steps) {
      switch (step['op']) {
        case 'reset':
          value = 0;
        case 'decrement':
          if (!guarded || value > 0) value--;
        default:
          run.invalid('Unknown action');
      }
      run.check(value >= 0, 'underflow', actual: value);
    }
  },
);

Future<void> main() async {
  final broken = counter(guarded: false);
  final failure = (await explore(broken)).violations.single;
  final reduced = await shrink(broken, failure);
  final trace = reduced.best.trace;
  print('Smallest case found: ${trace.encode()}');

  final fixed = await replay(counter(guarded: true), trace);
  if (fixed.status != Status.passed) throw StateError(fixed.message);
  print('The guarded counter passed the same case.');
}
