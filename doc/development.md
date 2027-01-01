# Run the tests

[Very Good CLI](https://pub.dev/packages/very_good_cli/versions/1.4.0) is a
development tool. Throwback users can run scenarios without installing it.
The Linux jobs use version 1.4.0 with Dart 3.12.2 and Flutter 3.44.4.

From the Throwback checkout, run the Dart suite.

```sh
dart pub global activate very_good_cli 1.4.0
dart pub get --enforce-lockfile
dart pub global run very_good_cli:very_good dart test --no-optimization
```

With Flutter installed, run the widget suite separately.

```sh
cd example/flutter
flutter pub get --enforce-lockfile
dart pub global run very_good_cli:very_good test --no-optimization
```

The `--no-optimization` flag keeps the individual test files separate.
If `very_good` is on your PATH, you can use it in place of
`dart pub global run very_good_cli:very_good`.

[CI](../.github/workflows/ci.yml) also runs `dart test` and
`flutter test --no-pub` directly on macOS. Scheduled and manual runs
repeat the search tests with ten shuffled seeds on both platforms.

Both Flutter jobs also [verify the ten search tests](results.md#test-events).
After resolving both packages, run `dart tool/test_report.dart flutter` from
the repository root to reproduce this check.

## Search checks in CI

Every PR runs the ordinary Dart and Flutter tests independently on Linux and
macOS. Each Dart job replays saved regressions with `dart run throwback check`
and runs the [search checks](../tool/ci_search.sh). To repeat them locally,
resolve the locked dependencies above and use Bash and jq.
Run `bash tool/ci_search_test.sh` to check that both search modes reject
malformed reports even when the runner exits successfully.

| Command | Expected result | CI step limit |
| --- | --- | --- |
| `bash tool/ci_search.sh smoke` | All four two-request cases pass. Exit 0. | 2 minutes |
| `bash tool/ci_search.sh broken` | Both stale replies violate the rule and reproduce in new processes. Exit 1. | 2 minutes for both controls |
| `bash tool/ci_search.sh incomplete` | Two cases miss the required late reply. Exit 2. | Shared with the broken control |
| `bash tool/ci_search.sh nightly` | All 1,920 five-request cases pass. Exit 0. | 3 minutes |

At 03:17 UTC daily and on manual runs, the [longer search](../tool/nightly.dart)
tries all 120 response orders. The newest query succeeds. Each older query
can succeed or fail, giving 16 outcome combinations per order. The nightly runner
checks each completed history against that matrix. Repeating an order and
outcome combination fails the gate even if the totals match. Both searches
require full coverage of their declared cases. Each replay has two seconds.
Reduction allows 100 attempts and ten seconds per failure category.

### Reproduce a CI failure

For seven days after a failed smoke or nightly search, look for the
`search-<os>-<attempt>` artifact on the workflow run. Extract it separately
and copy the `failure-*` directories into `.dart_tool/throwback/` in a fresh
checkout of that revision. Review the commands in `result.json` before
running them from the project root.

CI keeps the synthetic original and only confirmed reductions. When a
reduction cannot reproduce, the command points to the original. The report
omits observed application state and diagnostic text. An inconclusive run
can have a report without a failing trace. A crashed process or cancelled
job may leave no report. Expected control failures stay on the runner.
Use synthetic inputs only. Trace values are copied unchanged.

## Extend the CLI

We started from `very_good create dart_cli throwback --publishable`.
The [command runner](../lib/src/command_runner.dart) registers a separate
class for each command. Add new command options there or in the relevant
[command](../lib/src/commands). A command returns a report. The shared
[entry point](../lib/cli.dart) owns the JSON schema, text output and exit
codes. Test both output modes in [the CLI suite](../test/cli_test.dart).

The standalone `install-skill` command reads the packaged skill without
loading project code. Scenario commands load a trusted entry point and
can start a fresh process for every failure category. Those processes use
Dart’s standard streams and perform no automatic update checks or shell
configuration changes.

## Refresh the Dallow badge

The README shows the root Dart package’s score. From the repository root,
run the same Dallow version as CI and commit the SVG if it changes.

```sh
dart pub global activate dallow 0.5.0
dart pub global run dallow:dallow analyze . --badge doc/dallow.svg --fail-on warning
```

CI regenerates the badge and compares it with the committed file. After
resolving the Flutter example’s dependencies, you can also check both
packages with `dart pub global run dallow:dallow analyze . -r --fail-on warning`.
