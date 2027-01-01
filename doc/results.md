# Read a Throwback result

For a required finite search, accept only `status: passed`, `exhausted: true`
and a successful process exit. Run with `--strict` to require an invariant
check in every case. A pass covers the declared cases and scheduling points.
It says nothing about other schedules.

## Search outcomes

These version 1 reports come from the search example. To reproduce one, run
`dart run <entryPoint> explore search.latest-result --json` from the repository
root with the listed options. The files are formatted for reading. A normal
invocation writes one JSON object to stdout.

| Report | Entry point | Options | Exit | Interpretation |
| --- | --- | --- | --- | --- |
| [passed](results/passed.json) | `tool/throwback.dart` | `--strict --max-cases 4` | 0 | All four declared cases ran and covered the late reply. |
| [sampled](results/sampled.json) | `tool/throwback.dart` | `--max-cases 3` | 0 | Three cases passed. One remained. With `--strict` this still reports `sampled` and exits 2. |
| [inconclusive](results/inconclusive.json) | `tool/throwback.dart` | `--strict --max-cases 2` | 2 | Neither case exercised the required late reply. |
| [violation](results/violation.json) | `examples/buggy.dart` | `--strict --max-cases 4` | 1 | The broken implementation allowed two kinds of stale reply. |

Compare the process exit with `exitCode`. Treat a missing or malformed report,
an unsupported `schemaVersion` or a disagreement as an incomplete run.
Invalid usage or input exits 64. See the [CLI reference](../tool/TOOL.md)
for non-verification commands.

Each failure has a `failureIdentity` and paths for the original input,
reduced input and evidence report. Use the `path` for the `recommended`
input. When `recommended` is null, neither input reproduced the failure.
The violation still counts and the original is available for diagnosis.
Artifact directories vary between runs. The example omits the local revision
value. Searches without failures write no traces. A single replay reports
its input `path` and timeout, with no search budget.

## Test events

From this checkout, after resolving each package's dependencies, run either
command independently.

```sh
dart run tool/test_report.dart dart
dart run tool/test_report.dart flutter
```

The [report tool](../tool/test_report.dart) runs the [Dart regressions](../test/regression_test.dart)
or [Flutter widgets](../example/flutter/test/stale_search_test.dart).
The [Dart result](results/dart.json) links the checked-in regression to its test.
The [widget result](results/flutter.json) counts two guarded replays.
It lists the two intentionally broken examples under `demonstrations`.
They cannot satisfy required cases. A different failure category still
exits 1. Failing to reproduce a declared demo violation exits 2.

The [widget check](../tool/widget_report.dart) requires ten visible tests
exactly once each. It checks both response orders for both implementations
and both outcomes, plus the empty trace and the completion without a request.
It matches each saved replay to its test by ID, path and expected category.
Both guarded and buggy replays must report the same search rule.
The reversed orders and invalid histories need no replay marker.
A pass lists all ten names in `verifiedWidgetTests`. Keep the expected names
in sync when renaming widget tests.

To adapt this to a dedicated suite, import `package:throwback/test_events.dart`.
Call `recordReplay(result, path: path)` once per test after replay and before
the normal assertion. Use stable, synthetic IDs and paths. Pass
`expectedCategory` only for a test that deliberately demonstrates that bug.
The example suites opt in when `THROWBACK_EVENTS=1`.

Capture `dart test --reporter json` or `flutter test --no-pub --machine`.
Pass stdout lines, the runner type, its actual exit code and required trace
paths to `testReport`. The [Dart reporter protocol](https://github.com/dart-lang/test/blob/master/pkgs/test/doc/json_reporter.md)
provides the `testID` on each print event. The matching `testStart` provides
the `suiteID`. These IDs are local to one invocation. Names can repeat and
events from different tests can interleave.

The aggregate exits 0 only for a complete successful stream with every
required trace present and at least one regular replay. Skips, retries,
errors, missing markers for required paths, truncated streams and worker
crashes prevent a pass. Without an established violation, incomplete runs
exit 2. The report retains `runnerExitCode` separately. It omits arbitrary
console messages and stack traces. Run the suite directly to debug failures.

### Require a specific rule

`requiredPaths` checks which paths the tests reported. To also check the
rule exercised at a path, declare its expected scenario, version and
invariant independently of the test output. The same API works with
`TestRunner.dart` and `TestRunner.flutter`.

```dart
final report = testReport(
  lines,
  runner: TestRunner.dart,
  runnerExitCode: process.exitCode,
  requiredPaths: const [],
  requiredIdentities: const {
    'test/regressions/late-error.json': (
      scenario: 'search.latest-result',
      scenarioVersion: 1,
      invariant: 'latest-success-remains-visible',
    ),
  },
);
```

Every key in `requiredIdentities` already requires a regular replay. Use
`requiredPaths` for any additional paths where the rule can vary. A missing
replay or a conflicting marker, even from a demonstration at the same path,
makes the report inconclusive.

A different input can exercise the same rule. To detect a change to the
steps themselves, use a generated regression test or
[pin the reviewed trace digests](../README.md#keep-reviewed-inputs-fixed).
