# How close is Throwback to Blood?

**Throwback gets closest to Blood after a test fails.** It can shorten a failing sequence, replay it in a fresh process and save it for a regression test. It can also generate inputs and explore a finite model. The largest gap is control over scheduling. Throwback can vary only the choices that your test exposes.

The original comparison covered [Throwback’s first preview](https://github.com/LeeMatthewHiggins/throwback/tree/ea08e0af0d7586f1fb4e4134b250735b01148cf3) and [Blood at `dc3735e`](https://github.com/anomalyco/blood/tree/dc3735e35d25b3339aa3eaf8be991cc98073883e). The Throwback column and examples below describe the current checkout. We reviewed Blood’s [test runner](https://github.com/anomalyco/blood/blob/dc3735e35d25b3339aa3eaf8be991cc98073883e/docs/guide/testing.md) and its optional [verification library](https://github.com/anomalyco/blood/blob/dc3735e35d25b3339aa3eaf8be991cc98073883e/pkg/verify/README.md) from source. We did not run a head-to-head benchmark.

## A passing run that misses both bugs

Two searches start in order. The second succeeds. A late reply from the first request can replace the result with stale data or an error. The [Dart scenario](../examples/stale_search.dart) supplies two completion orders and two outcomes for the first request.

The first preview accepted the first two cases as a successful sample. The current example requires a `late-reply` event. Run each command separately after `dart pub get`. The first two commands intentionally exit 2 and 1.

```sh
dart run examples/buggy.dart explore search.latest-result --max-cases 2 --json
dart run examples/buggy.dart explore search.latest-result --max-cases 4 --json
dart run throwback explore search.latest-result --max-cases 4 --json
```

| Controller | Cases tried | Result | Violations | Exit |
| --- | ---: | --- | ---: | ---: |
| Broken | 2 | `inconclusive` (missing `late-reply`) | 0 | 2 |
| Broken | 4 | `violation` | 2 | 1 |
| Guarded | 4 | `passed` | 0 | 0 |

**The first two cases both finish in request order.** Throwback tries cases in the order you provide. It does not randomly sample them or prioritise unusual event orders. Declaring the missing order as required coverage prevents a green result here. Without a declaration a partial run can still exit 0.

The four-case run exercises the late replies. It still says nothing about cancellation, a failed second request or a third search. Use `explore --strict` in CI to require checks and a complete run over a finite list. In a separate test, check that the generator actually covers the intended combinations, as the [search tests](../test/search_test.dart) do.

## What the two tools provide

| Capability | Blood | Throwback today |
| --- | --- | --- |
| Finding cases | The [runner](https://github.com/anomalyco/blood/blob/dc3735e35d25b3339aa3eaf8be991cc98073883e/docs/guide/testing.md#L30-L43) can sweep seeds and fuzz VM tests. [`pkg/verify`](https://github.com/anomalyco/blood/blob/dc3735e35d25b3339aa3eaf8be991cc98073883e/docs/guide/testing.md#L44-L73) provides typed draws and differential checks. | Supply a case list or [seeded draws](generation.md). [Compare a pure function](differential.md) with a reference. You still define the inputs, boundaries and valid actions. |
| Controlling time and order | Blood supplies [test clocks and simulated services](https://github.com/anomalyco/blood/blob/dc3735e35d25b3339aa3eaf8be991cc98073883e/docs/guide/testing.md#L17-L29). With the same runnable fibres, the [VM can reproduce scheduling choices](https://github.com/anomalyco/blood/blob/dc3735e35d25b3339aa3eaf8be991cc98073883e/pkg/verify/README.md#L156-L180). Reseeding alone does not rewind time or recreate other live tasks. | You control the events you expose. Use [controlled requests](requests.md), [virtual timers](clock.md) and [explicit widget frames](../example/flutter/test/stale_search_test.dart). The Dart VM scheduler, real I/O and isolates remain outside that control. |
| Shrinking a failure | [Blood’s simulation test](https://github.com/anomalyco/blood/blob/dc3735e35d25b3339aa3eaf8be991cc98073883e/pkg/verify/reach_tests.blood#L290-L311) keeps the primary bug while recording a second bug encountered during reduction. | The [reducer](../lib/src/explore.dart) deletes blocks and tries simpler inputs supplied by the author. A candidate must preserve the scenario ID, version, invariant and category. The CLI reduces the first failure per category. |
| Replay and regressions | [Runner replay tokens and library replay APIs](https://github.com/anomalyco/blood/blob/dc3735e35d25b3339aa3eaf8be991cc98073883e/pkg/verify/README.md#L156-L180) have different entry points. Runner replay requires the matching seeded test. | A [JSON trace](../examples/stale-search.json) stores concrete values and actions. Both Dart and Flutter can interpret it if their scenario implementations agree. The CLI attempts to confirm each reduction once in a new process. You review the file and register it with your tests. |
| Strength of evidence | [Verification results](https://github.com/anomalyco/blood/blob/dc3735e35d25b3339aa3eaf8be991cc98073883e/pkg/verify/README.md#L22-L34) distinguish proof over a model, a bounded search, sampling, violations and uncertainty. Blood also offers reachability checks, liveness and linearizability analysis. | [Exploration](../lib/src/explore.dart) reports a pass, sample, violation or inconclusive run. Scenarios can require checks and named events. A separate [bounded search](model.md) visits states in a declared model. Only counterexamples are replayed against the implementation. A complete model search cannot establish correctness of the app. |

## Where the approach pays off

In the broken controller, a late success and a late error violate the same rule. A fix in a success handler can leave a separate error handler broken. Our [reduction test](../test/search_test.dart) removes an unrelated search, shrinks two query strings to one character each and preserves which path failed. The same trace passes on the guarded controller.

The quality of that result depends on the labels you choose. If you give both failures the category `wrong-view`, a reduction could silently switch from one bug to the other. The [package comparison](reuse.md) explains why this distinction matters.

### A parser bug outside the demo

The [reproducible case study](dallow.md) checks Dallow’s baseline parser. We tested six fields against an integer, a decimal, a boolean, a list and an object. The rule was that malformed fields should raise the library’s documented `GateException`. The adapter explicitly classifies a `TypeError` or an accepted malformed field as a violation. An exception escaping a Throwback scenario would count as inconclusive.

On Dallow [`db67d37`](https://github.com/LeeMatthewHiggins/dallow/tree/db67d37), 25 of the 30 combinations raised a type error. Throwback reduced the first failure from three actions to one, setting `kind` to `7`. The same trace passed against [the fix](https://github.com/LeeMatthewHiggins/dallow/pull/112), and all 30 cases then produced the expected result.

The useful part was the small reproducer. The five optional fields shared a bug, but our harness gave them one category, so the CLI kept one example. We still needed the full matrix to verify the fix across every field.

## What would narrow the gap?

- **Coverage.** A single late reply meets the example’s requirement. Requiring a late error and a late success separately would catch a generator that forgot one path.
- **Discovery.** Seeded draws cover constrained values. Authors still need to encode which action sequences are legal, and the runner does not use code coverage to direct the next draw.
- **Scheduling.** The [debounce example](clock.md) injects a clock and controls retries. Real I/O and work scheduled outside that clock can still make a test flaky.
- **Evidence.** A finite search depends on the state key, transitions and invariant you wrote. A missing transition can make the model pass while the app still fails.

See the [roadmap](roadmap.md#after-the-preview) for the next experiments.
