# Check a finite model

A bin starts with one item and holds two. Adding an item is enabled when
there is space. Taking an item is always enabled and should leave an empty
bin empty. The faulty transition takes the stock below zero.

Run the [example](../examples/inventory.dart) and its
[tests](../test/model_test.dart) from the checkout.

```sh
dart pub get
dart run examples/inventory.dart
dart test test/model_test.dart
```

The example prints one JSON report per search.

| Search | Outcome | Evidence |
| --- | --- | --- |
| Faulty transition | `violation` | Open with one item, take twice. Replay confirms `underflow` at step 3. |
| Repaired model | `passed` | All three stocks (0, 1, 2) and all five enabled transitions were explored. |
| Repaired model with two states allowed | `sampled` | The state limit stopped exploration with two states still awaiting full expansion. |

The [saved counterexample](../examples/inventory.json) is an ordinary v1
trace. The same file passes against the repaired implementation. The example
checks that the discovered trace matches the fixture.

## Build a model

Import `package:throwback/model.dart` and `package:throwback/throwback.dart`.
Provide a `FiniteModel<S>` and a replayable `Scenario`.

- Each `initial` entry contains a concrete action that selects its start state.
  The action counts as a trace step. The start state is at depth zero.
- `key` identifies states using Dart equality and hash codes. Keep keys and
  states immutable. States sharing a key must agree on the invariant and
  have equivalent future behaviour. Include every variable that can affect
  later choices.
- `successors` yields each enabled action and its destination. Search visits
  states breadth-first. Initial and successor order break ties.
- `violation` checks each new state, including the starts. Return `null`
  for a valid state or a stable failure category otherwise.

```dart
final report = await model.check(
  implementation,
  maxDepth: 8,
  maxStates: 100,
  maxTransitions: 500,
);
if (report.outcome == Outcome.violation) {
  final trace = report.reproduction!.trace;
  print(trace.encode()); // Review synthetic inputs before saving.
}
```

The checker stops at the first model failure. It replays the concrete path
against the scenario and requires the same category at the final step.
If the implementation disagrees, the report is `inconclusive` and retains
the replay result for inspection. A complete pass describes the declared
model alone. The checker only runs the implementation when it finds a model
failure. Test the implementation separately.

## Read the limits

The default bounds are 64 transitions deep, 1,000 distinct state keys and
10,000 transitions. Repeated edges count toward the transition budget, even
if the destination was already visited. A boundary state can still close a
cycle. Finding a new state beyond a bound or another edge beyond the budget
makes the search `sampled`. The iterator can be read one item ahead.

`visitedStates` counts discovered keys. `pendingStates` counts discovered
states awaiting full expansion and includes the interrupted state.
`remainingStarts` counts unprocessed initial entries. Unknown successors
cannot be counted in advance. Only a fully drained search reports
`complete: true`.

Cancellation through `cancelled`, a model error, an empty start list or an
invalid trace makes the result `inconclusive`. The search runs synchronously
until replay. Keep the start list finite and callbacks quick and deterministic.
No budget can interrupt a callback that blocks or an iterator that never
returns from a single advance.
