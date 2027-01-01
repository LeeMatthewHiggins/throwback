# Check a function against a reference

Use differential testing when you can write a second, simpler way to
compute an answer. The [example](../examples/differential.dart) compares
binary search with a linear scan. Both should find the first index whose
value is at least the target, or the length when there is no such value.
The broken search skips equal values.

## Find and replay the mismatch

Run `dart pub get` from the checkout. Run these commands separately.
The first two intentionally exit 1.

```sh
dart examples/differential.dart
dart examples/differential.dart explore search.lower-bound --max-cases 64 --json
dart -DFIXED=true examples/differential.dart
```

The [seeded generator](generation.md) starts with an empty list and a list
of 32 nines. Later draws vary the length from 0 to 32 and the values and
target from −9 to 9. The scenario sorts each list before comparing the two
functions. The first mismatch shrinks to a single value, `[9]`. For a target
of `9`, the scan returns index `0` and the broken search returns `1`.

The first command prints these synthetic outputs. The second saves a trace
and confirms the mismatch in another process. Set `trace` to the
`failures[0].reduced` path in that JSON report. The first replay exits 1
with `wrong-insertion-index` and the second exits 0.

```sh
trace='replace-with-the-reduced-trace-path'
dart -DSEED=17 examples/differential.dart replay "$trace"
dart -DSEED=17 -DFIXED=true examples/differential.dart replay "$trace"
```

Changing the seed cannot change the saved values. A clean 64-case search
still reports `sampled` with `exhausted: false`.

## Add a comparison

Import `package:throwback/differential.dart` alongside the core library.
Inside the scenario, pass the same immutable input to both synchronous
functions.

```dart
run.compare(
  query,
  category: 'wrong-insertion-index',
  reference: linearScan,
  implementation: binarySearch,
);
```

A comparison records one invariant check. It uses `==` unless you supply
`equals`. For example, compare list contents explicitly. On a mismatch
`ReplayResult.expected` holds the reference value and `actual` holds the
implementation value. Keep them synthetic. The CLI omits both from stdout
and redacts them by default in the [local report](../tool/TOOL.md#match-a-failure).

The reference runs first. Returning `null` makes the case inconclusive and
skips the implementation. Wrap legitimate nullable outputs in a record
such as `(value: result)`. An unexpected exception is also inconclusive.

A linear scan costs O(n) per input, compared with O(log n) for binary
search. The example deliberately limits the reference to 32 elements.
A replay containing 33 sorted values is inconclusive. Both functions
must be deterministic, and a shared mistake can still pass a comparison.
