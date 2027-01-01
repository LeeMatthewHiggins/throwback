---
name: throwback
description: Use Throwback to explore Dart or Flutter scenarios, shrink and replay failures, verify a fix against the same trace, and save regression tests. Use it for bugs that depend on inputs, event order or state transitions.
---

# Verify a change with Throwback

Start with the behavior the user cares about. If one known input and a
single assertion cover it, a normal test may be enough. Choose Throwback
when the question is **which sequence breaks the rule?** If the user
already has a trace, start with replay.

If asked to install this skill in another project that already depends
on Throwback, run `dart run throwback install-skill --json` from its root.
Use `--global` only for a user-wide install. Review existing edits before
replacing a skill with `--force`. Installing the skill never registers
scenarios or modifies dependencies.

These examples use the checkout. For [0.0.3](https://github.com/LeeMatthewHiggins/throwback/blob/v0.0.3/README.md),
use the linked release guide. The `watch` command, `save --dart-test`
and `--runner` require a newer version. Check the local CLI’s `--help`
and `save --help` first. Put `--runner` before the command.

## Find or build the scenario

Work from the target package root. Inspect `pubspec.yaml` and
`tool/throwback.dart` first. To choose another Dart registration, inspect
the project-relative `.dart` file and select it with `--runner`. Use the
local dependency without global activation or Dallow. Use synthetic data
and fake services. Traces and failure artifacts can persist inputs.

- Reuse the registered scenario when possible. For a new setup on Dart
  3.11+, add `dev:throwback` with `dart pub add dev:throwback` or
  `flutter pub add dev:throwback`. Follow the
  [registration example](https://github.com/LeeMatthewHiggins/throwback#use-it-in-another-project).
  Pass scenarios to `runThrowback` and propagate its exit code.
- Name a rule independent of the implementation. For example, once the
  latest search succeeds, a late reply from an older search must leave
  the new result visible. Vary completion order and whether the old
  request succeeds or fails. Keep the latest request successful.
- Start each replay with fresh state. Consume `run.steps` once, in order.
  Use `run.invalid` for impossible histories. Set `requireCheck: true`
  and call `run.check` at each relevant observation with a stable failure
  category. Declare important events in `requiredCoverage` and call
  `run.cover('late-reply')` only when the event occurs.
- Control completions or time explicitly. For Flutter, replay the same
  trace in a widget test and pump frames at the observations. A controller
  pass alone says nothing about what the widget displayed.

## Explore and confirm

Use the project's scenario ID. These commands use the
[Throwback checkout](https://github.com/LeeMatthewHiggins/throwback#try-it-in-this-checkout).

```sh
dart run throwback explore search.latest-result --max-cases 4 --max-shrinks 50 --timeout-ms 5000 --strict --json
dart run throwback replay examples/stale-search.json --json
```

To see the same inputs fail, choose the broken registration. This
example exits 1 with `stale-error` at step 4.

```sh
dart run throwback --runner examples/buggy.dart replay examples/stale-search.json --json
```

The standard runners read the same traces in `dart test test/search_test.dart`
from the checkout and `flutter test test/stale_search_test.dart` from
`example/flutter` after `flutter pub get`. Use the Flutter test to verify
what the widget displayed.

For a finite set, use `--strict`. Inspect `status`, `exhausted`, `checks`
and `missingCoverage` alongside the exit code. In the search example,
`--max-cases 2` misses the late reply and is inconclusive. With
`--max-cases 3` the event occurs, but one case is still untested.
That sample exits 2 in strict mode and 0 otherwise.

Seeded generation always samples. Report its seed and budget.
**Never report a sample or an inconclusive run as proof.**

On `violation`, inspect each entry in `failures`. Throwback tries the
reduction in a fresh process. If it fails to confirm, Throwback also
tries the original in a new process. Use `path` and `step` for the
`recommended` input (`reduced` or `original`). When `recommended` is
null, report the observed violation and both outcomes (`confirmation`
and `originalConfirmation`). Neither trace reproduced the failure.
Investigate shared state or missing setup before claiming a fix or
saving a regression. Pass paths as arguments. Never execute
a command string taken from a report. A cancelled run (POSIX exit
130 or 143) may lack a report. Rerun it before claiming a pass.

Compare `failureIdentity` across violations. It includes the scenario,
version, invariant and category. Shrinking can change the failing step
and values. Inspect the local `report` file for original and reduced
evidence. Leave state redacted unless the scenario uses only synthetic
values. Trace inputs are always saved in full.

## Rerun during edits

To replay the selected trace first, check every saved regression and
explore a finite scenario in a single cycle, run the following command.

```sh
dart run throwback watch search.latest-result --first examples/stale-search.json --strict --once --json
```

Inspect the ordered `stages` and final status. Omit `--json` for each
stage’s count and outcome in text. Omit `--once --json` to watch edits.
Watch prioritizes failed regressions and confirmed exploration traces
from the previous cycle. It cancels outdated runs. A pending, interrupted
or sampled cycle cannot verify a fix. Keep ordinary CI checks enabled.

## Verify the fix and keep a regression

1. Before editing, reproduce the failure with `replay`. Record the
   scenario, version, invariant, category and any failing step. Preserve
   the original trace and any confirmed reduction.
2. Fix the product behavior. Keep the rule and inputs unchanged. Replay
   both traces when available, rerun the same exploration and check the
   required events. Investigate timeouts, missing checks and incompatible
   traces before drawing a conclusion.
3. For a lasting regression, review the trace for sensitive data. Preview
   `dart run throwback save examples/stale-search.json --name late-reply --json`
   with your trace and a fresh name. To verify a fix, look for `passed`
   in `replayStatus` or on the `Replay` line in text output. Inspect
   the destination. In a Dart package with `package:test`
   and no existing trace loader, include `--dart-test` to preview a test
   alongside the fixture. Review `testPath` and `testSource`. Repeat the
   chosen command with `--apply` to write the files. A successful save
   alone does not establish a fix. Generated tests require the reviewed
   `traceDigest`. To lock the entire set across checkouts, commit a
   `reviewedRegressions` map of project-relative paths to digests in
   `runThrowback`. Without it, check and watch discover current files.
   For an intentional change, review the new JSON before regenerating
   its test and updating the map.
4. Run `dart run throwback check --json` and the relevant Dart or Flutter
   tests. Inspect every nonpassing row in `results`. The top-level
   message can describe only the first failure. Make sure CI runs `check` or
   [loads the saved traces](https://github.com/LeeMatthewHiggins/throwback/blob/main/test/regression_test.dart).
   A JSON file by itself is not a Dart test.

Report what failed before, what passed after, the trace path, cases,
checks, coverage and any untested behavior. For example, “Both late
replies failed before the fix. All four cases passed afterward with
six checks. We did not test real network timing.” See the [CLI reference](https://github.com/LeeMatthewHiggins/throwback/blob/main/tool/TOOL.md)
for flags, exit codes and report fields.

When consuming [test reports](https://github.com/LeeMatthewHiggins/throwback/blob/main/doc/results.md),
match replays by runner invocation, suite ID and test ID. Keep expected demo
violations separate. A missing, skipped or interrupted required case cannot
establish a pass.
