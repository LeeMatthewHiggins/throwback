# A verification tool for Dart and Flutter

**Project plan.** `dart-verification` is the repository name. The package and command names are open. Only the [search example](examples/stale_search.dart) is executable today.

The goal is to take a bug that appears once in hundreds of runs and turn it into a small, reliable regression test. A developer describes what must stay true. The tool tries inputs and event orders, reduces a failing case, then saves enough information for another developer to replay it.

## Where the projects meet

| Question | Owner |
| --- | --- |
| Which tests might a change affect? Would those tests catch a mutation or fail on the original bug? | [Dallow’s Fallow roadmap](https://github.com/LeeMatthewHiggins/dallow/issues/77) |
| Which inputs or event orders break this property? Can I replay the smallest case we found? | This project |
| Who discovers tests, runs assertions and reports the result? | `dart test` or `flutter test` |

Keep separate packages, releases and CI. Neither project requires the other. The projects work together through ordinary regression tests. Once a developer commits the trace and test, [Dallow’s planned regression check](https://github.com/LeeMatthewHiggins/dallow/issues/79) can run them against both revisions. Later, optional [affected-test hints](https://github.com/LeeMatthewHiggins/dallow/issues/78) can help order local runs. Missing or uncertain hints must never skip required tests.

## First milestone — the last search wins

Type `dar` (A), then `dart` (B). B succeeds. A may succeed or fail. Once B has succeeded, the screen must keep showing B, even when A finishes late.

Run this example from the project directory with a Dart 3 SDK. It uses two controlled futures, with no network calls or sleeps.

```sh
dart examples/stale_search.dart
```

| First to finish | A’s outcome | Buggy final view | With request guard |
| --- | --- | --- | --- |
| A | Success | dart | dart |
| A | Error | dart | dart |
| B | Success | dar | dart |
| B | Error | Error | dart |

The [saved case](examples/stale-search.json) is the last row. The fix checks the request number before updating the view on either completion path. The example exits successfully only if it reproduces the expected bug and verifies the fix. Its four cases are hand-written. The first release must discover both failures, save them and replay each through the standard test runners.

## Roadmap

Start with [the first preview](https://github.com/LeeMatthewHiggins/dart-verification/milestone/1). Each epic below has linked sub-issues and acceptance criteria. Dart and Flutter work can proceed in parallel once the replay format is settled.

1. **[Check what we can reuse](https://github.com/LeeMatthewHiggins/dart-verification/issues/1).** Try this example with [temporal_prop](https://pub.dev/packages/temporal_prop) and [its Flutter adapter](https://pub.dev/packages/temporal_prop_flutter). Compare [hegeltest](https://pub.dev/packages/hegeltest) for input generation and shrinking. Record which options can export concrete steps, preserve the same failure during reduction and replay in a fresh process. Prefer an adapter. If an existing package covers the whole workflow, publish a recipe and avoid maintaining another engine.
2. **[Replay a known failure in Dart](https://github.com/LeeMatthewHiggins/dart-verification/issues/2).** Register a named scenario in `package:test`. Give each run a fresh controller and a fake repository. Save a second trace for the late success. Replay both failures from disk. Check that the fixed implementation passes both. A corrupt trace, missing registration or unconsumed event must fail the run with a clear reason.
3. **[Discover and shrink](https://github.com/LeeMatthewHiggins/dart-verification/issues/3).** Enumerate the four cases. Then add an unrelated input and reduce the failing run by deleting actions and simplifying values. Accept a reduction only when it is a valid execution that fails the same invariant for the same reason. Keep the original trace if reduction times out. Recheck the result in a new process.
4. **[Replay in Flutter](https://github.com/LeeMatthewHiggins/dart-verification/issues/4).** Use the same trace in a widget test. Drive text input, complete each fake request and [pump a frame](https://api.flutter.dev/flutter/flutter_test/WidgetTester/pump.html) explicitly. Assert visible text after each completion. Both implementations must match the table. The Dart library must remain usable without a Flutter SDK.
5. **[Make it a regression test](https://github.com/LeeMatthewHiggins/dart-verification/issues/5).** Provide a small CLI for exploration, replay and saving a reviewed case under `test/regressions/`. Show the exact local replay command on failure. A clean checkout must run saved cases with its usual test command and no global install.

## Replay contract

Borrow [Blood’s testing workflow](https://github.com/anomalyco/blood/blob/dev/docs/guide/testing.md) and its [failure identity and replay design](https://github.com/anomalyco/blood/blob/dev/pkg/verify/README.md). Use a small, inspectable JSON format for Dart.

- **Trace.** Record the schema version, scenario ID and version, invariant ID, concrete inputs, completion order and any logical clock advances. A seed helps exploration, but [Dart may change its random stream between releases](https://api.dart.dev/dart-math/Random/Random.html). Replay consumes recorded decisions without drawing new ones.
- **Evidence.** Store expected and observed state, failure category, failing step, SDK versions, revision, seed, budget and reduction statistics separately. The same trace should pass after the fix. Never use a saved bad result as the expected value.
- **Control.** Only registered actions, injected clocks, controlled futures and explicit widget frames are in scope. Reject unknown versions, duplicate completions and impossible event orders. A timeout, mismatch or uncontrolled operation makes a run inconclusive. Real network traffic, native callbacks and arbitrary isolate scheduling are outside the first release.
- **Privacy.** Keep traces local, bounded and data-only. Never execute commands or load files named by a trace. Use synthetic values and require review before committing a case. Strip sensitive values from reports.

## CI and release criteria

The [preview release epic](https://github.com/LeeMatthewHiggins/dart-verification/issues/6) tracks the checks below.

On every PR, replay saved cases and run a small fixed exploration budget. Keep the existing unit and widget suites. Run larger campaigns nightly, retaining a reduced trace and JSON report on failure. Use the [Dart test event stream](https://github.com/dart-lang/test/blob/master/pkgs/test/doc/json_reporter.md) to link failures to tests.

Report each result as **violation**, **all listed cases passed**, **sample passed**, or **inconclusive**. Always show the scenario, bounds and case count. Fail CI on violations and on any required run that could not finish. A successful sample says nothing about untried schedules.

Before tagging a preview, replay both failures in fresh Dart and Flutter processes on Linux and macOS. Require identical outcomes across ten repeats, no live services, no sleeps and a test for each invalid-trace case. Confirm that a second developer can reproduce a failure from a clean checkout with the trace and pinned dependencies.

## After the first release

The [next set of experiments](https://github.com/LeeMatthewHiggins/dart-verification/issues/7) builds on the same trace format.

- Add property generators, input fuzzing and differential checks against a reference implementation. Prioritise previously failing examples in watch mode.
- Extend scheduling to virtual timers, cancellation and retries. Try a debounce race in a real Flutter application before expanding the API.
- Explore finite state machines with explicit state and depth limits. Report exhaustive results only for a fully enumerated declared model. Keep sampled and budget-limited runs distinct.
