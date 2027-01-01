# Changelog

## 0.1.0

### Upgrading from 0.0.3

**Breaking change.** Exact replay now requires every step to be consumed.
A counter starting at zero with `[dec, inc]` used to report underflow at
step 1. It now reports `inconclusive` at the first unread step, step 2.
Preserve the original and [replay a copy of the failing prefix](doc/trace.md#upgrade-an-older-trace).
Exploration and shrinking can still keep the consumed prefix of generated
inputs. The v1 trace format is unchanged.

### Changes

- Select a trusted registration with `--runner`. Use `watch` to replay recent failures, check saved traces and explore again after edits.
- Generate a Dart regression with `save --dart-test`. New tests check the reviewed input digest. Regenerate older tests to use this protection. Projects can also pin the reviewed suite with `reviewedRegressions`.
- Check a reduction in a fresh process. If it fails to reproduce, check the original independently. Only confirmed inputs get a replay recommendation. Unconfirmed failures retain a diagnostic command and still exit 1.
- Read Dart and Flutter test events with `testReport`. Skips, incomplete streams and missing required cases cannot establish a pass.
- Verify all 1,920 five-request histories in nightly CI. Check the Flutter search controls and keep validated diagnostics for unexpected results.

## 0.0.3

- Activate the CLI from pub.dev with `dart pub global activate throwback`.
- Install the bundled coding agent skill with `throwback install-skill` in a project or add `--global` for all projects. Existing edits are preserved unless you pass `--force`.
- Include an agent guide, a reusable verification skill and tested CLI examples.

## 0.0.2

- Get command-specific help with `dart run throwback explore --help` or `dart run throwback help save`, even before registering a scenario.
- Organize the four commands using Very Good CLI’s Dart template and run the Dart and Flutter suites with Very Good CLI on Linux.
- Enable Dart’s core lints and fix the remaining warnings. Show the published version, pub points and Dallow score in the README.

## 0.0.1

First public preview for Dart and Flutter.

- Explore finite cases or draw constrained inputs from a seed. Require explicit invariant checks and named events with strict CI support.
- Reduce a failure while preserving its category, confirm it in a fresh process and save the concrete trace as a regression.
- Control request completions and virtual timers. Replay the same input in a Dart controller and a Flutter widget test.
- Compare pure functions against a reference and explore finite models with explicit bounds.

Throwback only controls the events exposed by your harness. A sampled run cannot establish exhaustive coverage.
