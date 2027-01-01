# Throwback

[![pub.dev version](https://img.shields.io/pub/v/throwback.svg)](https://pub.dev/packages/throwback)
[![pub points](https://img.shields.io/pub/points/throwback.svg)](https://pub.dev/packages/throwback/score)
[![Dallow score](doc/dallow.svg)](https://pub.dev/packages/dallow)

**Find the sequence that breaks your Dart or Flutter code. Replay it after the fix.**

A user types `dar`, then `dart`. The results for `dart` arrive first.
When the older request finishes, does the screen jump back to `dar`?
What if that request returns an error?

With Throwback, you describe the actions your test controls and the rule
that should hold. The CLI tries the sequences you supply. For the first
failure in each category, it looks for a shorter way to reproduce the bug
and saves the steps as JSON. A Dart test and a Flutter widget test can
replay the same file.

[Install](#install) · [First scenario](#use-it-in-another-project) · [Flutter demo](#try-it-in-this-checkout) · [CLI reference](#cli-reference) · [Upgrade from 0.0.3](doc/trace.md#upgrade-an-older-trace)

## Install

Use Dart 3.11 or later. Run these commands in the package you want to test.

```sh
dart pub add dev:throwback
dart run throwback --help
```

For Flutter, use `flutter pub add dev:throwback`. For a standalone launcher,
run `dart pub global activate throwback` and then `throwback --help`.
Keep the package dependency in projects that import the library.

**Upgrading to 0.1.0?** Exact replay now reports `inconclusive` if a
failure leaves steps unread. [Keep the original and replay the failing prefix](doc/trace.md#upgrade-an-older-trace).
If your package still uses 0.0.3, follow the [0.0.3 guide](https://github.com/LeeMatthewHiggins/throwback/blob/v0.0.3/README.md).

## Use it in another project

### 1. Describe a rule

Create `tool/throwback.dart` in your package. This intentionally broken
counter should never go below zero. Its **scenario** starts with a reset
and a decrement. The call to `run.check` tests the rule after each action.

```dart
import 'dart:io';

import 'package:throwback/cli.dart';
import 'package:throwback/throwback.dart';

final counter = Scenario(
  id: 'counter',
  invariant: 'never-negative',
  requireCheck: true,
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
      run.check(value >= 0, 'underflow', expected: 'nonnegative', actual: value);
    }
  },
);

Future<void> main(List<String> args) async {
  exitCode = await runThrowback(args, [counter]);
}
```

### 2. Find a shorter way to trigger the bug

```sh
dart run throwback explore counter --strict
```

The command exits **1** because the rule failed. Look for these lines.

```text
Throwback · violation · counter · 1 case · 2 checks · 1 violation
  underflow · step 1 · confirmed reduced · never-negative failed
```

The original case took two steps. Throwback removed the reset and
confirmed in a fresh process that a single decrement still causes
`underflow`. The CLI also prints a replay command with the path to the
confirmed JSON **trace**.

### 3. Fix the counter and replay the same trace

Replace `value--;` with `if (value > 0) value--;`. Run the replay command
that Throwback printed. It should now report `passed` and exit **0**.
You can also [run this example entirely in Dart](example/throwback.dart).

### 4. Keep the regression test

Use the confirmed trace path in place of `case.json` below. Preview the
files and check the replay verdict before adding `--apply`.

```sh
dart pub add dev:test
dart run throwback save case.json --name counter_underflow --dart-test
dart run throwback save case.json --name counter_underflow --dart-test --apply
dart test test/regressions/counter_underflow_test.dart
```

Commit the JSON file and generated test together. You can save a failing
case before fixing the bug. A successful write means the files were saved.
The **Replay** line tells you whether the rule held. Incomplete replays
write nothing. If your suite [already loads traces](test/regression_test.dart),
omit `--dart-test` to save just the JSON.

Before committing, review trace inputs for sensitive values. [Pin the reviewed inputs](#keep-reviewed-inputs-fixed) if your CI needs to detect a changed fixture.

## From a failure to a regression test

| Result | What it means | What to do next |
| --- | --- | --- |
| `violation` | An action broke the rule. | Inspect the category and failing step. Replay the confirmed trace. |
| `passed` | Every declared case passed. | Check whether the cases cover the behavior you care about. |
| `sampled` | Only a sample ran. | Inspect the seed and limits before drawing conclusions. |
| `inconclusive` | A check, required event or valid execution was missing. | Read the diagnostic and fix the scenario or replay input. |

If a shorter trace fails to reproduce, Throwback tries the original in
another fresh process. It recommends only a confirmed input. If neither
reproduces, the violation still counts. Look for shared state or missing setup.

Throwback controls only the actions you expose. It cannot record a live
app or force the Dart VM to repeat arbitrary scheduling decisions.
For one known input and one expected result, a unit test is usually simpler.
[See how a real Dallow bug was reproduced](doc/dallow.md).

## Try it in this checkout

Use Dart 3.11 or later. The [clean-checkout trial](doc/quickstart-trial.md)
used Dart 3.12.2 and Flutter 3.44.4. Only the widget tests need Flutter.
The following examples use files from the repository. Start in a fresh directory.

```sh
git clone --branch v0.1.0 --depth 1 https://github.com/LeeMatthewHiggins/throwback.git
cd throwback
dart pub get --enforce-lockfile
dart run examples/stale_search.dart
dart run throwback explore search.latest-result
dart run throwback check
```

Search A requests `dar`. Search B requests `dart`. The second search succeeds. What if the older request finishes last? A broken controller overwrites the new result with stale data or an error. The guarded version ignores both late replies.

Each arrow shows the view after the first response and then the second.
The [widget tests](example/flutter/README.md) check the same views.

| Completion order | A’s outcome | Broken controller | Guarded controller |
| --- | --- | --- | --- |
| A then B | Success | dar → dart | loading → dart |
| A then B | Error | error → dart | loading → dart |
| B then A | Success | dart → dar | dart → dart |
| B then A | Error | dart → error | dart → dart |

The example controls both futures and replays the saved [late success](examples/stale-success.json) and [late error](examples/stale-search.json).
It exits with code 0 when it reproduces both expected bugs and all four guarded cases pass.
The CLI uses the guarded controller by default.

### Reproduce a race

The checkout uses the guarded controller in `tool/throwback.dart` by
default. Select the deliberately broken controller with `--runner`.

```sh
dart run throwback --runner examples/buggy.dart explore search.latest-result --max-cases 4 --max-shrinks 50 --timeout-ms 5000
```

Expect exit **1** and two categories, `stale-error` and `stale-success`.
Compare the broken and fixed controllers with the same checked-in trace.

```sh
dart run throwback --runner examples/buggy.dart replay examples/stale-search.json
dart run throwback replay examples/stale-search.json
```

The first command reports `stale-error` at step 4 and exits 1. The second passes with the same trace. Repeat the pair with [the late success](examples/stale-success.json) for `stale-success`.
You can also use each recommended trace path printed by exploration.
An incomplete search or a passing sample leaves other orders untested.

### Choose a test runner

The CLI launches a Dart registration. To check rendered text, use
Flutter’s widget test runner. Both suites below read the same
`examples/stale-search.json` and `examples/stale-success.json` inputs.
They expect violations for the broken implementation and a pass for
the guarded one.

```sh
dart test test/search_test.dart
(cd example/flutter && flutter pub get --enforce-lockfile && flutter test --no-pub test/stale_search_test.dart)
```

### Keep a regression

```sh
dart run throwback save examples/stale-success.json --name late-success
dart run throwback save examples/stale-success.json --name late-success --apply
dart run throwback check
dart test
```

The first command replays the input and previews the destination. Check the separate `Replay` line. The guarded version reports `passed`. The broken version reports `violation · stale-success at step 4`. You can save either outcome, so a successful write alone cannot confirm a fix. An incomplete replay writes nothing.

Review the input for sensitive values before applying. Throwback writes `test/regressions/late-success.json` once and refuses to overwrite an existing case. The [regression test](test/regression_test.dart) picks it up automatically. Remove that JSON file to drop the case.

## Choose an example

| What do you want to test? | Start here |
| --- | --- |
| What if requests finish out of order? | [Controlled requests](doc/requests.md) and [Flutter replay](example/flutter/README.md) |
| Could a retry overwrite a newer search? | [Virtual time and debounce](doc/clock.md) |
| What happens at the edge of a valid range? | [Seeded inputs](doc/generation.md) |
| Does my binary search agree with a linear scan? | [Differential testing](doc/differential.md) |
| Can a sequence of operations make stock negative? | [Bounded state exploration](doc/model.md) |
| Has this found a real bug? | [Reproduce the Dallow parser failure](doc/dallow.md) |

## Require evidence

`requireCheck: true` makes a replay inconclusive if it finishes without evaluating a `run.check`. A false condition reports a violation. Older scenarios that only call `run.violate` can still run without opting in.

To require an event across a set of cases, declare `requiredCoverage: const {'late-reply'}` on the scenario. Call `run.cover('late-reply')` where the event occurs. In the [search example](examples/search_replay.dart), that means an older request finished after the latest one succeeded. Use stable names such as `late-reply`. Never put user data in a label.

Exploration reports `checks`, `coverage` and `missingCoverage` in JSON. A missing event makes the run inconclusive unless a violation already establishes a failure. Individual traces can still replay without hitting every event. These checks tell you which rules ran and which events the harness reported. You still choose the rules.

## Rerun a failure while you edit

From the checkout, keep the late error at the front of the queue.

```sh
dart run throwback watch search.latest-result --first examples/stale-search.json --max-cases 4 --strict
```

After an edit, watch reloads the registration and replays your chosen
trace, failed regressions and confirmed exploration failures from the
previous cycle. It then checks every saved regression and explores the
named scenario. Wait for the final verdict before trusting a pass.
Use Ctrl+C to stop.

Add `--once` to see the outcome and count for each requested replay,
the saved regressions and exploration. The final verdict includes the
time to the first violation when one occurs. Use `--once --json` for a
machine-readable report. See the [watch reference](tool/TOOL.md#watch-mode)
for file coverage and limits.

## CLI reference

Run `dart run throwback --help` to list commands. Use `dart run throwback explore --help` or `dart run throwback help save` for command-specific options.

| Command | Purpose |
| --- | --- |
| `install-skill [--global] [--force]` | Install the bundled agent skill without running project code. |
| `explore <scenario> [--strict]` | Run the supplied cases or seeded draws and reduce the first violation of each category. |
| `replay <file>` | Replay the saved steps using the registered scenario. |
| `save <file> --name <case> [--dart-test]` | Preview a fixture and optional Dart test. Add `--apply` to write them. |
| `watch <scenario>` | Check saved failures, regressions and exploration again after edits. |
| `check` | Replay JSON files directly under `test/regressions/` in filename order. A completed run lists every failed or inconclusive case. An empty set is inconclusive. A malformed file stops the command. |

Use `--runner` with a trusted, project-relative `.dart` file for a different registration. Quote paths containing spaces, for example `dart run throwback --runner 'tool/other search.dart' replay 'cases/late reply.json'`. Pass a literal filename starting with a dash after `--`. Replay uses the trace’s concrete steps. Trace data cannot select scripts or commands.

Use `--json` for a machine-readable report. The defaults are `--max-cases 100`, `--max-shrinks 100` and `--timeout-ms 5000` per replay. The first two flags apply to exploration. Reductions have a ten-second budget per category.

| Exit | Meaning |
| --- | --- |
| 0 | All listed cases passed, a non-strict sample passed, or the requested save, preview or skill installation succeeded. |
| 1 | A scenario violated its invariant. |
| 2 | Execution was inconclusive, or a strict run stopped at a sample. |
| 64 | Invalid invocation, missing registration, unreadable trace format or unknown scenario. |
| 130 / 143 | The launcher received SIGINT / SIGTERM on POSIX. The run is incomplete and may have no report. |

See the [versioned JSON examples](doc/results.md) for all four verification outcomes. The same guide shows how to link saved replays to their Dart or Flutter test events and keep expected demo failures separate.

### Require a complete run in CI

```sh
dart run throwback explore search.latest-result --strict
```

With `--strict`, every case must call `run.check`, the generator must finish and all required events must occur. A sample still reports `sampled` but exits 2. Try `--max-cases 3` to see it. Without `--strict`, that sample exits 0. Missing required coverage is inconclusive in either mode, and a violation always exits 1.

Seeded generation is always a sample, even after the last requested draw. Use strict mode for finite case lists. [See how the order changes the result](doc/blood.md#a-passing-run-that-misses-both-bugs).

## How replay works

- A [v1 trace](examples/stale-search.json) contains the scenario ID and version, invariant ID and concrete steps. Keep the invariant stable when fixing a bug. Increment the scenario version when changing the meaning of its inputs.
- Each call must start with fresh state. Consume `run.steps` in order. Call `run.invalid` for impossible histories and `run.violate` for genuine failures. Unexpected exceptions are inconclusive.
- The reducer tries deleting blocks of steps and then calls your optional `simplify` function for shorter inputs. It keeps a candidate only if its `failureIdentity` matches the original scenario, version, invariant and failure category. Step numbers, payloads and source locations can change. It may find a smaller case without finding the absolute minimum.
- The CLI saves `original.json`, `reduced.json` and `report.json` under `.dart_tool/throwback/`. Each failure’s `recommended` field identifies the confirmed input. A null value means neither trace reproduced the failure. The original remains available for diagnosis.
- Use only trusted project code and synthetic inputs. Traces are data, with a 1 MiB limit, up to 4,096 steps and [nesting up to depth 16](doc/trace.md). Async timeouts cannot cancel external work or stop a synchronous loop.

The [search scenario](examples/stale_search.dart) sets `recordSyntheticState: true` so you can compare the original and reduced views in `report.json`. The report also records the first failing step for each trace, SDK versions, Git revision when available and exploration limits. Expected and actual values are redacted by default and always omitted from CLI stdout. Trace inputs remain intact, so review them before sharing.

## Keep reviewed inputs fixed

Tests generated with `--dart-test` compare the replay’s `traceDigest` with the one saved at review. Reformatting JSON or reordering object keys is fine. Changing a step, its position, the scenario, version or invariant changes the digest. The generated source contains the digest without the step values. Review the JSON itself before committing it.

By default, `check` and `watch` discover the files currently in `test/regressions/`. To require the same files and inputs in every checkout, commit a `reviewedRegressions` map in your runner. Use project-relative paths with forward slashes. Copy each `traceDigest` from `save --json` or `check --json` after reviewing the fixture. This example requires the [late error](test/regressions/late-error.json) in this checkout.

```dart
exitCode = await runThrowback(
  args,
  [searchScenario(guard: true)],
  reviewedRegressions: const {
    'test/regressions/late-error.json':
        'd2cf38a898d59758f3fe6ab7f407bf36aa4d94269483891bdccdee26f52c85a9',
  },
);
```

A missing, extra or replaced file prevents a pass. To renew a case, review the new JSON, regenerate any paired test with `save --dart-test` and update the committed map. To keep the same name, move the old pair aside first. Run `dart test` and `dart run throwback check` before committing. Regenerate older tests to add the digest check.

## Using a coding agent

From a package that depends on Throwback, install the
[Throwback skill](skills/throwback/SKILL.md) for Codex.

```sh
dart run throwback install-skill
```

This writes `.agents/skills/throwback/SKILL.md` in the current directory.
Append `--global` to install the skill under your home directory for all
projects. The Throwback checkout already includes the skill.

If `throwback` is on your `PATH`, run `throwback install-skill` in another
project. Repeating the command leaves a matching copy alone. Review any
local edits before adding `--force` to replace a different file.
The [shell installer](https://github.com/LeeMatthewHiggins/throwback/blob/main/tool/install.sh)
runs the same two Dart commands.

See the [CLI reference](tool/TOOL.md) for JSON reports and exit codes.
For changes to Throwback itself, see [AGENTS.md](AGENTS.md).

Try this request in Codex.

> Use $throwback to check whether a late search response can overwrite
> a newer result. Reproduce the failure, fix it, and save a regression.
> Tell me which event orders you tested and which remain untested.

## What comes from Blood?

[Blood](https://github.com/anomalyco/blood) inspired the idea of connecting exploration, shrinking, replay and regression testing. Throwback brings part of that workflow to the existing Dart and Flutter test runners. Its strongest feature is reproducing a failure you can describe. You define the rules and expose the actions Throwback can explore.

[Compare Throwback with Blood](doc/blood.md) and see why **two passing cases can miss both bugs**.

## Development

Use the [CI SDK versions and test commands](doc/development.md#run-the-tests)
for a reproducible build. CI uses Dart 3.12.2 and Flutter 3.44.4.

```sh
dart format --output=none --set-exit-if-changed lib bin tool examples example/throwback.dart test
dart analyze --fatal-infos
dart test
```

The [Flutter example](example/flutter/README.md) has its own dependencies.
The development guide covers Very Good CLI and [Dallow](https://github.com/LeeMatthewHiggins/dallow).
Dallow checks code health. Scenario tests check behavior.

## Roadmap

Read the [roadmap](doc/roadmap.md) and [package experiments](doc/reuse.md) for the design decisions behind the first preview.
