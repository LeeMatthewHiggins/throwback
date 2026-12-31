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
  final report = await explore(broken);
  if (report.outcome != Outcome.violation) {
    throw StateError(report.reason ?? 'Expected the counter to underflow');
  }

  final reduced = await shrink(broken, report.violations.first);
  final saved = reduced.best.trace.encode();
  print('Smallest case found: $saved');

  // A regression test can load the same JSON without running the generator.
  final fixed = await replay(counter(guarded: true), Trace.decode(saved));
  if (fixed.status != Status.passed) throw StateError(fixed.message);
  print('The guarded counter passed the same case.');
}
