# Throwback

[![pub.dev version](https://img.shields.io/pub/v/throwback.svg)](https://pub.dev/packages/throwback)
[![pub points](https://img.shields.io/pub/points/throwback.svg)](https://pub.dev/packages/throwback/score)
[![Dallow score](doc/dallow.svg)](https://pub.dev/packages/dallow)

Throwback is a Dart testing library and CLI for turning a failure into a small, repeatable regression test. It is most useful when **the order of events matters**. For example, an old search response might replace a newer result only when the requests finish out of order.

You write a **scenario** that supplies possible inputs or event orders and checks a rule that should always hold. Throwback runs those cases. When a rule fails, the CLI tries to simplify the first failing case in each category and saves its steps as a JSON **trace**. Replay that file against the fix with the same scenario. A Flutter widget test can use it too.

**Early preview.** Throwback needs an explicit test harness. It cannot record a live app, infer a property from your code or force the Dart VM to repeat arbitrary scheduling decisions. For a known input and a single expected result, a plain unit test is usually simpler.

## Install

With Dart 3.11 or later, add Throwback to the package you want to test.
Use `flutter pub add dev:throwback` for a Flutter package.

```sh
dart pub add dev:throwback
dart run throwback --help
```

**Check your version.** If pub installs [0.0.3](https://github.com/LeeMatthewHiggins/throwback/blob/v0.0.3/README.md),
follow that version’s instructions. The examples below use the checkout.
`watch`, `save --dart-test` and `--runner` require code newer than 0.0.3.
Check `dart run throwback --help` and `dart run throwback save --help`
before using them.

All scenario commands run from the project root without global activation
or Dallow. For a standalone launcher, optionally run
`dart pub global activate throwback` and use `throwback --help` or
`dart pub global run throwback --help`.

[Register your first scenario](#use-it-in-another-project) or try the [standalone Dart example](example/throwback.dart). For the search and Flutter demos, use the [repository checkout](https://github.com/LeeMatthewHiggins/throwback).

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

## From a failure to a regression test

```text
Write a scenario and a rule
           |
        Explore ── incomplete or sampled ── inspect coverage and limits
           |
       Violation ── shrink ── confirm in a fresh process
                                   |
                         Review the JSON trace
                                   |
                    Fix the code and replay the trace
                                   |
                      Save it and run it in CI
```

If the shorter trace fails to reproduce, Throwback tries the original in another fresh process. It recommends only a trace that reproduces the same failure. If neither does, the violation still counts. Check for shared state or missing setup before saving a regression. A complete pass only covers the declared cases.

## Try it in this checkout

Use Dart 3.11 or later. The [clean-checkout trial](doc/quickstart-trial.md)
used Dart 3.12.2 and Flutter 3.44.4. Only the widget tests need Flutter.
Run these commands from the root of a fresh Throwback clone.

```sh
dart pub get --enforce-lockfile
dart run examples/stale_search.dart
dart run throwback explore search.latest-result
dart run throwback check
```

The example starts two searches, first `dar` and then `dart`. The second search succeeds. What if the older request finishes last? A broken controller overwrites the new result with stale data or an error. The guarded version ignores both late replies.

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

Choose a trusted Dart registration with `--runner` and set the limits
for cases, reduction attempts and time per case. The default registration
is `tool/throwback.dart`.

```sh
dart run throwback --runner examples/buggy.dart explore search.latest-result --max-cases 4 --max-shrinks 50 --timeout-ms 5000
```

This deliberately broken runner exits **1**. It finds both failures, reduces each one and starts a fresh Dart process to check that the same failure still occurs. Each failure lists the rule, step and recommended trace path. The printed replay command runs the selected registration directly from the project root. To compare the two controllers with a checked-in trace, run the following commands.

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

## Use it in another project

After [installing Throwback](#install), create `tool/throwback.dart` in your package. Here is a small example with a deliberately broken counter.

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

Run `dart run throwback explore counter`. The reduced trace should contain only `decrement`. Guard the decrement with `if (value > 0)` and replay the same file. For async operations, see how the [search example](examples/stale_search.dart) uses a [fake service](examples/search_replay.dart) to complete requests in trace order.

### Add a test in a Dart package

Generating a test requires the checkout or a version newer than 0.0.3.

If your test suite already [loads saved traces](test/regression_test.dart), save just the JSON as above. Otherwise, add `dev:test` to the project and use `--dart-test` to create a test alongside the fixture. Replace `case.json` with the trace you reviewed.

```sh
dart pub add dev:test
dart run throwback save case.json --name counter_underflow --dart-test
dart run throwback save case.json --name counter_underflow --dart-test --apply
dart test test/regressions/counter_underflow_test.dart
```

Preview shows both paths and the proposed test. Review the original inputs locally. Stop here to cancel. With `--apply`, Throwback creates both files and refuses to overwrite either. Commit them together. The test replays only this case through the same project runner, so it can fail before the fix and pass afterward. [See the clean-package test](test/save_test.dart).

To remove the case, delete both files. To replace it, preview and save under a new name, verify the new test and remove the old pair. For Flutter UI behavior, use the JSON directly in a [widget test](example/flutter/README.md).

### Keep reviewed inputs fixed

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

Upgrading from 0.0.3? Exact replay now rejects unread steps. [Check an older trace and preserve its original inputs](doc/trace.md#upgrade-an-older-trace).

- A [v1 trace](examples/stale-search.json) contains the scenario ID and version, invariant ID and concrete steps. Keep the invariant stable when fixing a bug. Increment the scenario version when changing the meaning of its inputs.
- Each call must start with fresh state. Consume `run.steps` in order. Call `run.invalid` for impossible histories and `run.violate` for genuine failures. Unexpected exceptions are inconclusive.
- The reducer tries deleting blocks of steps and then calls your optional `simplify` function for shorter inputs. It keeps a candidate only if its `failureIdentity` matches the original scenario, version, invariant and failure category. Step numbers, payloads and source locations can change. It may find a smaller case without finding the absolute minimum.
- The CLI saves `original.json`, `reduced.json` and `report.json` under `.dart_tool/throwback/`. Each failure’s `recommended` field identifies the confirmed input. A null value means neither trace reproduced the failure. The original remains available for diagnosis.
- Use only trusted project code and synthetic inputs. Traces are data, with a 1 MiB limit, up to 4,096 steps and [nesting up to depth 16](doc/trace.md). Async timeouts cannot cancel external work or stop a synchronous loop.

The [search scenario](examples/stale_search.dart) sets `recordSyntheticState: true` so you can compare the original and reduced views in `report.json`. The report also records the first failing step for each trace, SDK versions, Git revision when available and exploration limits. Expected and actual values are redacted by default and always omitted from CLI stdout. Trace inputs remain intact, so review them before sharing.

## Development

The CLI follows [Very Good CLI’s Dart template](https://cli.vgv.dev/docs/templates/dart_cli). Each command owns its flags and returns a report for the shared text and JSON output. The [development guide](doc/development.md) explains how to run both test suites with Very Good CLI.

For the same formatting as CI, use [Dart 3.12.2](doc/development.md#run-the-tests).
The Flutter example uses Flutter 3.44.4.

```sh
dart format --output=none --set-exit-if-changed lib bin tool examples example/throwback.dart test
dart analyze --fatal-infos
dart test
```

The [Flutter example](example/flutter/README.md) has its own dependencies and tests. The main package uses the Dart SDK alone.

For an optional static analysis of both packages, install [Dallow](https://github.com/LeeMatthewHiggins/dallow), run `flutter pub get` in `example/flutter`, then run `dallow analyze . -r --fail-on never` from the repository root. Dallow reports complexity and code health separately for each package. Use the scenario tests to check which event orders ran.

## Roadmap

See the [roadmap](doc/roadmap.md) for what is still planned, the [Blood comparison](doc/blood.md) for the limits of the current approach and [the package experiments](doc/reuse.md) for why Throwback has its own replay format.
