/// Compare a synchronous implementation with an independent reference model.
library;

import 'throwback.dart';

extension DifferentialCheck on Replay {
  /// Run both pure functions on the same immutable [input].
  ///
  /// The [reference] can return null outside its supported domain. Such
  /// cases are inconclusive and skip the [implementation]. Exceptions also
  /// remain inconclusive. Use a record to wrap a legitimate nullable result.
  ///
  /// By default, results are compared with `==`. Supply [equals] for
  /// structural equality or a domain-specific tolerance. Keep inputs and
  /// outputs synthetic. A mismatch retains both values in [ReplayResult].
  void compare<Input, Output extends Object>(
    Input input, {
    required String category,
    required Output? Function(Input input) reference,
    required Output Function(Input input) implementation,
    bool Function(Output expected, Output actual)? equals,
  }) {
    final expected = reference(input);
    if (expected == null) invalid('Input outside the reference domain');
    final actual = implementation(input);
    check(
      equals?.call(expected, actual) ?? expected == actual,
      category,
      expected: expected,
      actual: actual,
    );
  }
}
