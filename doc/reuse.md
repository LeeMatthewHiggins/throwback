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

## What we tested

We ran isolated probes on macOS arm64 with Dart 3.12.2, Flutter 3.44.4 and seed 123.
All three packages below use the MIT license. The probes used synthetic data and controlled
futures. The experiment code was temporary.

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
  The exported minimum listed action names. We did not test a fresh-process replay
  of that Flutter export.
- **[hegeltest 0.12.0](https://pub.dev/packages/hegeltest/versions/0.12.0)**.
  We used the bundled native engine and `HegelRunner` to generate two booleans for
  completion order and outcome, plus an unrelated integer. Both bugs threw from one
  location. The first failure was a stale error. The saved reproduction blob replayed
  a stale success in a new process and passed with the guard.

## What this means for Throwback

The temporal packages match failures by monitor and property during shrinking.
Separate properties could distinguish these bugs. Hegel's reproduction also depends on
how the test encodes the failure. These results describe our particular probes.

Throwback matches **scenario ID, version, invariant and failure category** during reduction.
A trace stores the concrete actions and inputs. The same file can exercise a Dart
controller and a Flutter widget, then pass unchanged after a fix. The
[core tests](../test/core_test.dart) cover category preservation. Revisit an adapter
when a project needs richer input generation or temporal checks.
