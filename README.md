# Throwback

**Fail once. Replay at will.**

Throwback explores the inputs and event orders you give it, simplifies a failing case and saves the steps as JSON. Replay the same file against the original code and the fix. Run it in Dart or use it in a Flutter widget test.

This is a development preview. You supply the scenario, the property to check and the events you control. Throwback does not intercept arbitrary futures, network calls or isolate scheduling.

## Try it in this checkout

Use Dart 3.11 or later. No global installation is needed.

```sh
dart pub get
dart run examples/stale_search.dart
dart run throwback explore search.latest-result
dart run throwback check
```

The example starts two searches, first `dar` and then `dart`. The second search succeeds. What if the older request finishes last? A broken controller overwrites the new result with stale data or an error. The guarded version ignores both late replies.

| First to finish | A’s outcome | Broken final view | Guarded final view |
| --- | --- | --- | --- |
| A | Success | dart | dart |
| A | Error | dart | dart |
| B | Success | dar | dart |
| B | Error | error | dart |

The example checks both implementations. The default CLI entry point uses the guarded version, so all four cases should pass.

### Catch a real failure

```sh
dart run examples/buggy.dart explore search.latest-result
```

This deliberately broken runner exits **1**. It finds both failures, reduces each one and starts a fresh Dart process to check that the same failure still occurs. Copy a replay command from the output, or compare the two controllers using a checked-in trace.

```sh
dart run examples/buggy.dart replay examples/stale-search.json
dart run throwback replay examples/stale-search.json
```

The first command reports `stale-error` at step 4. The second passes. Try [the stale success](examples/stale-success.json) for the other failure, or [replay both in Flutter](example/flutter/README.md).

### Keep a regression

```sh
dart run throwback save examples/stale-success.json --name late-success
dart run throwback save examples/stale-success.json --name late-success --apply
dart run throwback check
dart test
```

The first command previews the destination. Review the input for sensitive values before applying. Throwback writes `test/regressions/late-success.json` once and refuses to overwrite an existing case. The [regression test](test/regression_test.dart) picks it up automatically. Remove that JSON file to drop the case.

## Use it in another project

Add this checkout as a local development dependency in your package.

```sh
dart pub add dev:throwback --path=../throwback
```

Create `tool/throwback.dart` in that package. Here is a small example with a deliberately broken counter.

```dart
import 'dart:io';
import 'package:throwback/cli.dart';
import 'package:throwback/throwback.dart';

final counter = Scenario(
  id: 'counter',
  invariant: 'never-negative',
  cases: () sync* {
    yield [{'op': 'reset'}, {'op': 'decrement'}];
  },
  run: (run) {
    var value = 0;
    for (final step in run.steps) {
      switch (step['op']) {
        case 'reset':
          value = 0;
        case 'decrement':
          value--;
        default:
          run.invalid('Unknown action');
      }
      if (value < 0) run.violate('underflow', expected: 0, actual: value);
    }
  },
);

Future<void> main(List<String> args) async {
  exitCode = await runThrowback(args, [counter]);
}
```

Run `dart run throwback explore counter`. The reduced trace should contain only `decrement`. Guard the decrement with `if (value > 0)` and replay the same file. Adapt the [test registration](test/regression_test.dart) to run saved traces in your ordinary test suite. For async operations, see how the [search example](examples/stale_search.dart) controls completions with `Completer`.

## CLI reference

| Command | Purpose |
| --- | --- |
| `explore <scenario>` | Run generated cases and reduce the first violation of each category. |
| `replay <file>` | Replay the saved steps using the registered scenario. |
| `save <file> --name <case>` | Replay and preview a regression. Add `--apply` to write it. |
| `check` | Replay every JSON file directly under `test/regressions/`. An empty set is inconclusive. |

Use `--json` for a machine-readable report. The defaults are `--max-cases 100`, `--max-shrinks 100` and `--timeout-ms 5000` per replay. The first two flags apply to exploration. Reductions have a ten-second budget per category.

| Exit | Meaning |
| --- | --- |
| 0 | All listed cases passed, the bounded sample passed, or the requested save or preview succeeded. |
| 1 | A scenario violated its invariant. |
| 2 | Execution was inconclusive, for example an impossible sequence or timeout. |
| 64 | Invalid invocation, unreadable trace format or unknown scenario. |

A `sampled` result means more cases were available. Check `exhausted` when your job requires the entire list. An exhausted list covers only your generator’s declared inputs.

## How replay works

- A [v1 trace](examples/stale-search.json) contains the scenario ID and version, invariant ID and concrete steps. Keep the invariant stable when fixing a bug. Increment the scenario version when changing the meaning of its inputs.
- Each call must start with fresh state. Consume `run.steps` in order. Call `run.invalid` for impossible histories and `run.violate` for genuine failures. Unexpected exceptions are inconclusive.
- The reducer tries deleting blocks of steps and then calls your optional `simplify` function for shorter inputs. It keeps a candidate only if the scenario, version, invariant and failure category match. It may find a smaller case without finding the absolute minimum.
- The CLI saves `original.json`, `reduced.json` and `report.json` under `.dart_tool/throwback/`. A confirmed reduction reproduces in a fresh process. For other outcomes, the replay command points to the original.
- Use only trusted project code and synthetic inputs. Traces are data, with a 1 MiB limit, up to 4,096 steps and bounded nesting. The CLI runs your project’s `tool/throwback.dart`. Async timeouts cannot cancel external work or stop a synchronous loop.

## Development

```sh
dart format --output=none --set-exit-if-changed lib bin tool examples test
dart analyze --fatal-infos
dart test
```

The [Flutter package](example/flutter) has its own dependencies and tests. The main package uses the Dart SDK alone.

## Roadmap

Read the [design and roadmap](doc/roadmap.md) and [why Throwback owns replay](doc/reuse.md). [Dallow](https://github.com/LeeMatthewHiggins/dallow) handles static analysis and test impact independently.
