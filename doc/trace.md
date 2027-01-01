# Replay a v1 trace

A trace records what to do. The registered scenario defines the rule to
check. Observed results, including the failure category, belong in the
report so the same input can pass after a fix.

See the [late error](../examples/stale-search.json) and
[late success](../examples/stale-success.json). A UTF-8 JSON object has
exactly five fields.

| Field | Meaning |
| --- | --- |
| `schemaVersion` | Integer `1`. |
| `scenario` | ID of a trusted registration in the project. |
| `scenarioVersion` | Positive integer matching that registration. Increment it when input semantics change. |
| `invariant` | Stable ID of the rule the scenario checks. |
| `steps` | Ordered array of objects. Each has an `op` string and scenario-specific JSON values. |

IDs and operation names must be nonblank strings of at most 256 Dart
string code units. A file can contain at most 1 MiB and 4,096 steps.
Each step starts at depth 0. Each object value or list element adds one
level, up to 16. Numbers must be finite.

In the search example, `search` takes a unique `id` and distinct `query`.
A `complete` action consumes one pending ID with outcome `success` or
`error`. [Logical time](clock.md) is optional. For example, the
[debounce scenario](../examples/debounce.json) accepts
`{"op":"advance","ms":300}` to advance its own clock by 300 ms.

Replay rejects mismatched registrations before running the scenario.
Invalid actions, missing requests and unread steps are inconclusive.
Steps count from one. If a violation stops a saved replay early, inspect
the first unread step and replay the failing prefix separately. During
exploration and shrinking, Throwback keeps the generated prefix up to the
violation. A shorter candidate must reproduce the same failure identity.

Treat inputs as data. Validate operations and arguments in trusted code.
Never use a trace value to select a program, command, file path or dynamic
import. The CLI takes the input path from the caller. A scenario runs with
your own permissions, so review the registration before running it.

## Upgrade an older trace

In 0.0.3 a counter could report a violation at step 1 for `[dec, inc]`
without reading `inc`. Starting with 0.1.0, exact replay reports
`inconclusive` and identifies step 2 as unread. The old `save` command
already rejected this input. No schema conversion is needed.

Keep the original. Inspect the rule and steps locally. If the first unread
step is N, copy the first N − 1 actions into a **new** file, preserving
the IDs and versions. Replay that file on the same registration. Confirm
the expected category before using the prefix to verify a fix. An unread
suffix alone cannot tell you whether the rule failed.

Try this in the checkout with `jq` after `dart pub get`. Run each command
separately because the first two replays intentionally exit nonzero.

```sh
work=$(mktemp -d)
jq '.steps += [{"op":"search","id":"C","query":"darts"}]' examples/stale-search.json > "$work/original.json"
dart run throwback --runner examples/buggy.dart replay "$work/original.json" --json
jq '.steps = .steps[:4]' "$work/original.json" > "$work/prefix.json"
dart run throwback --runner examples/buggy.dart replay "$work/prefix.json" --json
dart run throwback replay "$work/prefix.json" --json
```

The broken controller first reports unread step 5 (exit 2). The four-step
copy reproduces `stale-error` at step 4 (exit 1). The guarded controller
passes that same copy (exit 0). For direct Dart use, create a new trace
with `trace.withSteps(trace.steps.take(4).toList())` and call `replay`
on it. Keep exact replay enabled for saved files.

## Isolate the search controller

Run `dart test test/search_test.dart test/core_test.dart` with the Dart SDK.
The same registration replays both files in both orders. Each invocation
creates a controller, fake service and pending-request table, then waits for
the controller to apply each response. A leftover request, a mismatched
registration or a timeout makes replay inconclusive.

The Dart demo intercepts file and directory construction and outgoing
`Socket.connect` and `Socket.startConnect` calls using `IOOverrides`.
An accidental call fails the run without printing its arguments. This
guard is local to the demo. Other scenarios must control their own I/O.
