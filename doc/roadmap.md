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
| [Verify the preview](https://github.com/LeeMatthewHiggins/throwback/issues/6) | Run Dart and Flutter on Linux and macOS. Obtain a second developer’s clean-checkout reproduction before release. |

### Release checks

- Keep the ordinary tests green on each pull request. Confirm both the broken and fixed controls produce the expected outcomes.
- The [CI workflow](../.github/workflows/ci.yml) repeats both suites in ten fresh processes with shuffled test order on scheduled and manual runs. Require consistent results on both operating systems.
- Before a release, review the trace limits and diagnostics. Verify that only reviewed inputs reach version control and that real network calls, native callbacks and uncontrolled scheduling are clearly out of scope.
- Further work includes longer exploration runs, CI artifact retention, versioned report schemas and more detailed integration with test runner events. The current CLI keeps artifacts on the local machine.

## Where Dallow fits

Throwback and [Dallow](https://github.com/LeeMatthewHiggins/dallow/issues/77) have separate packages, releases and CI. Neither requires the other. A saved Throwback case is an ordinary regression test. [Dallow’s planned regression check](https://github.com/LeeMatthewHiggins/dallow/issues/79) could run that test against two revisions. Optional [affected-test hints](https://github.com/LeeMatthewHiggins/dallow/issues/78) could help order local runs. Missing or uncertain hints must never skip required tests.

The [Blood testing guide](https://github.com/anomalyco/blood/blob/dev/docs/guide/testing.md) and [verification library](https://github.com/anomalyco/blood/blob/dev/pkg/verify/README.md) inspired this workflow. Throwback stores concrete choices because [Dart can change its random stream across releases](https://api.dart.dev/dart-math/Random/Random.html).

## After the preview

The [next set of experiments](https://github.com/LeeMatthewHiggins/throwback/issues/7) builds on the same trace format.

- Add property generators, input fuzzing and differential checks against a reference implementation. Run previously failing examples first in watch mode.
- Extend scheduling to virtual timers, cancellation and retries. Try a debounce race in a real Flutter application before expanding the API.
- Explore finite state machines with explicit state and depth limits. Claim exhaustive coverage only for a fully enumerated declared model.
