# Explore seeded inputs

Use `Scenario.samples` when a rule should hold across many valid inputs.
Use `Scenario.cases` for a list you intend to exhaust. Supply only one
source. Either can use the same checks, reducer and trace format.

The [stock example](../examples/generated.dart) draws an inventory size,
then asks for a quantity between one and the available stock.

```dart
samples: SeededCases(
  seed: 42,
  build: (draw) {
    final stock = draw.pick([10, 50, 100]);
    final count = draw.integer(1, stock, boundaries: true);
    return [
      {'op': 'reserve', 'stock': stock, 'count': count},
    ];
  },
),
```

`pick` chooses an element of a nonempty list. `integer` includes both
endpoints and accepts signed 32-bit bounds. With `boundaries: true`, the
first case draws the minimum and the second draws the maximum. Later cases
draw across the interval. Multiple boundary draws use the same case index,
so this does not enumerate every combination.

## Find the off-by-one error

After `dart pub get`, run this in the repository root.

```sh
dart examples/generated.dart explore stock.reserve --max-cases 2 --json
```

The buggy shop rejects a valid order for the last item. The second case
exposes the bug and the command exits 1. The reducer finds the same
`order-rejected` violation with one item in stock and one requested.

Replace `<trace>` with the `failures[0].reduced` path. Run these commands
separately. The first still exits 1 with a different seed. The second
passes after the example switches to its fixed implementation.

```sh
dart -DSEED=17 examples/generated.dart replay <trace>
dart -DFIXED=true examples/generated.dart replay <trace>
```

## Interpret the result

The CLI records `seed` and `maxCases` in the exploration and failure reports.
The library exposes them on `Campaign`. A successful generated run is always
`sampled` with `exhausted: false`, even when every draw fits the budget.
Repeated values are possible. Missing required coverage is inconclusive.

Choose a seed from 0 to 4,294,967,295. Each exploration restarts the stream.
The same seed, deterministic builder, Dart SDK and platform reproduce the
same prefix of draws. Avoid wall time, external state and unbounded loops
in the builder. Keep the concrete trace for regressions because Dart's
random stream can change across SDK versions. Replay never draws inputs.
