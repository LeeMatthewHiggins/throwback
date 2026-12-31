# Throwback roadmap

Throwback explores the actions a test controls, reduces failing sequences and saves concrete traces. The [quickstart](../README.md) runs through both search failures. This document tracks the scope of the [first preview](https://github.com/LeeMatthewHiggins/throwback/milestone/1).

## First preview

| Epic | What to check |
| --- | --- |
| [Choose what to reuse](https://github.com/LeeMatthewHiggins/throwback/issues/1) | [Package experiments](reuse.md) explain the choice to keep the trace format and failure identity in Throwback. |
| [Replay in Dart](https://github.com/LeeMatthewHiggins/throwback/issues/2) | [Core tests](../test/core_test.dart) check validation, fresh state, incomplete runs and identity matching. |
| [Explore and shrink](https://github.com/LeeMatthewHiggins/throwback/issues/3) | [Search tests](../test/search_test.dart) distinguish a stale success from a stale error. The CLI confirms the reduced trace in a separate process. |
| [Replay in Flutter](https://github.com/LeeMatthewHiggins/throwback/issues/4) | [Widget tests](../example/flutter/test/stale_search_test.dart) check the visible state after each response using the same two traces as Dart. |
| [Save regressions](https://github.com/LeeMatthewHiggins/throwback/issues/5) | [CLI tests](../test/cli_test.dart) cover preview, explicit save, safe paths and replay after a fix. |
| [Verify the preview](https://github.com/LeeMatthewHiggins/throwback/issues/6) | Run Dart and Flutter on Linux and macOS. Independent clean-checkout feedback remains open in [#24](https://github.com/LeeMatthewHiggins/throwback/issues/24). |

### Release checks

- Keep the ordinary tests green on each pull request. Confirm both the broken and fixed controls produce the expected outcomes.
- The [CI workflow](../.github/workflows/ci.yml) repeats both suites in ten fresh processes with shuffled test order on scheduled and manual runs. Require consistent results on both operating systems.
- Before a release, review the trace limits and diagnostics. Verify that only reviewed inputs reach version control and that real network calls, native callbacks and uncontrolled scheduling are clearly out of scope.
- Further work includes longer exploration runs, CI artifact retention, versioned report schemas and more detailed integration with test runner events. The current CLI keeps artifacts on the local machine.

## Where Dallow fits

Throwback and [Dallow](https://github.com/LeeMatthewHiggins/dallow/issues/77) have separate packages, releases and CI. Neither requires the other. A saved Throwback trace becomes an ordinary regression test when a test file loads and checks it. [Dallow’s planned regression check](https://github.com/LeeMatthewHiggins/dallow/issues/79) could run that test against two revisions. Optional [affected-test hints](https://github.com/LeeMatthewHiggins/dallow/issues/78) could help order local runs. Missing or uncertain hints must never skip required tests.

The [comparison with Blood](blood.md) shows where the preview achieves its goals and where coverage depends on the test author. Throwback stores concrete choices because [Dart can change its random stream across releases](https://api.dart.dev/dart-math/Random/Random.html).

## Verification priorities for 0.0.1

| Priority | What you can try | Issues |
| --- | --- | --- |
| P0 | [Require checks and named events](../README.md#require-evidence) and [reject partial runs in CI](../README.md#require-a-complete-run-in-ci) | [#32](https://github.com/LeeMatthewHiggins/throwback/issues/32), [#33](https://github.com/LeeMatthewHiggins/throwback/issues/33) |
| P1 | [Generate inputs](generation.md), [control pending requests](requests.md) and [advance virtual time](clock.md) | [#34](https://github.com/LeeMatthewHiggins/throwback/issues/34), [#36](https://github.com/LeeMatthewHiggins/throwback/issues/36), [#26](https://github.com/LeeMatthewHiggins/throwback/issues/26) |
| P1 | [Reproduce a real Dallow bug](dallow.md) | [#35](https://github.com/LeeMatthewHiggins/throwback/issues/35) |
| P2 | [Compare two implementations](differential.md) and [explore a finite model](model.md) | [#25](https://github.com/LeeMatthewHiggins/throwback/issues/25), [#28](https://github.com/LeeMatthewHiggins/throwback/issues/28) |
| P2 | [Follow a failure into CI](../README.md#from-a-failure-to-a-regression-test) and [repeat the package experiments](reuse.md) | [#37](https://github.com/LeeMatthewHiggins/throwback/issues/37), [#9](https://github.com/LeeMatthewHiggins/throwback/issues/9) |

## After the preview

- [Watch mode](https://github.com/LeeMatthewHiggins/throwback/issues/27) could rerun previous failures first after an edit.
- [Longer scheduled searches](https://github.com/LeeMatthewHiggins/throwback/issues/22) need explicit budgets and a policy for retaining synthetic traces.
- Explore how to generate legal action sequences from constraints. Today the author must encode those rules.
- Collect independent [clean-checkout feedback](https://github.com/LeeMatthewHiggins/throwback/issues/24) from another developer.
