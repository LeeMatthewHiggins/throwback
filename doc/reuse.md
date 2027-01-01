# Why Throwback owns replay

**Decision for the first preview.** Keep a small, pure Dart layer for recording concrete inputs,
replaying them and reducing failures. Use the existing Dart and Flutter test runners.
Allow generators from other packages to supply cases without requiring those packages
to replay a saved regression.

## The question

What happens when two bugs break the same invariant? In the search example, request B
finishes first. If A finishes late, it can [hide B behind an error](../examples/stale-search.json)
or [replace B with stale data](../examples/stale-success.json). A shorter trace that switches
between these failures can point a developer at the wrong fix.

## What to build and what to reuse

A recipe using two ordinary tests is enough when both inputs are already
known. We also want to discover a failing order, reduce it without switching
bugs and use the same file after a fix. In [these probes](#what-we-observed),
all three integrations could reproduce a failure, but the reduced or replayed
case could change category. An adapter would still have to preserve that
identity and translate the recorded choices for each runner.

| Boundary | Decision |
| --- | --- |
| Pure Dart | Register a `Scenario`, supply ordered steps in a `Trace` and call `replay`. Add `explore` and `shrink` only for discovery. A saved case needs no generator, seed or native engine. |
| Flutter | Use [WidgetTester](../example/flutter/test/stale_search_test.dart) and a fake service. Keep frame advances in the harness and Flutter dependencies in the example. |
| Developer tools | Keep process isolation, files and reports in the CLI. The [package](../pubspec.yaml) depends on `args` and `path`. Ordinary Dart tests use `package:test` and need neither a global CLI nor Dallow. |

This narrows the downstream work to a portable [trace](../lib/src/trace.dart),
category-preserving reduction and small runner integrations. We ruled out a
new test runner, a general scheduler and mandatory generator adapters. Keep
the [probe packages](../tool/probes) isolated so their SDK and platform
constraints apply only when repeating the comparison.

## Reproduce the comparison

From the Throwback checkout, use Bash and Dart 3.11 or later. We ran these
probes on macOS arm64 with Dart 3.12.2, Flutter 3.44.4 and seed 123.

```sh
bash tool/probes/run.sh temporal
bash tool/probes/run.sh flutter
bash tool/probes/run.sh hegel
```

The [runner](../tool/probes/run.sh) creates separate temporary packages from
the [probe sources](../tool/probes). It prints their location and leaves the
generated lockfiles and counterexamples there for inspection. Run
`bash tool/probes/run.sh all --offline` if the SDKs and dependencies are
already cached. The three packages use the MIT license. None is required
to use Throwback.

The Flutter probe needs Flutter 3.38.1 or later. The Hegel probe runs a
native engine supplied by hegeltest. Its bundled targets include Apple
silicon and Linux x64 and arm64. The Bash script has only been tested on
macOS. Skip individual probes if a required runtime is unavailable.

## What we observed

These are checks of specific synthetic examples. The runner exits successfully
when the bugs, category changes and guarded controls match the observations
below. A printed `RunStatus.failed` is expected for broken Hegel runs.

For both temporal packages we supplied action sequences for the two completion orders
and both possible outcomes of A. Each sequence included an irrelevant action. A separate
action made A fail. We used one monitor and one property, with the failure category in
the reason. Before shrinking, each runner found both bugs and passed the other two cases.
With a request guard, all four passed.

- **[temporal_prop 0.1.4](https://pub.dev/packages/temporal_prop/versions/0.1.4)**.
  We used `runTemporalGenerator` and `AsyncFuzzController`. Shrinking removed the
  action that made A fail. The 11 recorded steps, including yields, became four actions.
  The exported JSON included action names, indices and seeds. In a new Dart process,
  `replayCounterexample` reproduced the stale success and passed with the guard.
- **[temporal_prop_flutter 0.1.3](https://pub.dev/packages/temporal_prop_flutter/versions/0.1.3)**.
  We ran the same controller with `runWidgetPropertyTest` and `WidgetTester.pump`.
  Shrinking changed the stale error to a stale success in four actions, down from six.
  The original experiment stopped at export. The checked-in probe also starts a
  second `flutter test` process and supplies the exported `minimalSteps` action
  names as an initial prefix. It reproduced the stale success and passed with
  the guard. This tests our prefix adapter and controller. We did not test a
  complete scheduler recording or rendered widget state here.
- **[hegeltest 0.12.0](https://pub.dev/packages/hegeltest/versions/0.12.0)**.
  We used the bundled native engine and `HegelRunner` to generate two booleans for
  completion order and outcome, plus an unrelated integer. We completed two
  futures explicitly and represented the error as a string. Both bugs threw
  from one location. The first failure was a stale error. The saved reproduction
  blob replayed a stale success in a new process and passed with the guard.
  We tested the native runner directly and did not export its choices as a
  Throwback trace.

## What this means for Throwback

The temporal packages match failures by monitor and property during shrinking.
Separate properties could distinguish these bugs. Hegel's reproduction also depends on
how the test encodes the failure. These results describe our particular probes.

Throwback matches **scenario ID, version, invariant and failure category** during reduction.
A trace stores the concrete actions and inputs. The same file can exercise a Dart
controller and a Flutter widget, then pass unchanged after a fix. The
[core tests](../test/core_test.dart) cover category preservation. Revisit an adapter
when a project needs richer input generation or temporal checks.
