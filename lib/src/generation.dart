import 'dart:math';

import 'trace.dart';

/// A fresh stream of concrete inputs for each exploration.
///
/// Use only [Draw] and local state in [build]. The same code, seed and Dart
/// SDK reproduce the same prefix. Replay uses the trace, never the seed.
final class SeededCases {
  SeededCases({required this.seed, required this.build}) {
    RangeError.checkValueInInterval(seed, 0, 0xffffffff, 'seed');
  }

  final int seed;
  final List<Step> Function(Draw draw) build;

  /// Generate at most [count] cases, without looking ahead past the budget.
  Iterable<List<Step>> generate(int count) sync* {
    if (count < 1) throw ArgumentError.value(count, 'count');
    final random = Random(seed);
    for (var index = 0; index < count; index++) {
      yield build(Draw._(random, index));
    }
  }
}

/// Draw constrained inputs for a single generated case.
final class Draw {
  Draw._(this._random, this._index);

  final Random _random;
  final int _index;

  /// Pick a value from a nonempty list in a stable order.
  T pick<T>(List<T> choices) {
    if (choices.isEmpty) throw ArgumentError('Expected at least one choice');
    return choices[_random.nextInt(choices.length)];
  }

  /// Draw from the inclusive signed 32-bit interval [min] through [max].
  /// With [boundaries], draw the minimum in case one and maximum in case two.
  int integer(int min, int max, {bool boundaries = false}) {
    RangeError.checkValueInInterval(min, -0x80000000, 0x7fffffff, 'min');
    RangeError.checkValueInInterval(max, min, 0x7fffffff, 'max');
    if (boundaries && _index == 0) return min;
    if (boundaries && _index == 1) return max;
    return min + _random.nextInt(max - min + 1);
  }
}
