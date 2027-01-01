# Can a fresh checkout reproduce both failures?

**Yes, for the supplied search example.** An independent coding agent
followed the [quickstart](../README.md#try-it-in-this-checkout) from a
fresh public clone of [`0d51ac1`](https://github.com/LeeMatthewHiggins/throwback/commit/0d51ac1c446a8ff7f602d3ad8591289d65f03f10).
This was an agent trial. No human participant took part.

The agent used macOS 15.6 on Apple silicon, Git 2.49.0, Dart 3.12.2
and Flutter 3.44.4 stable. Both lockfiles stayed unchanged. The sandbox
needed network access for GitHub and permission to use the installed SDK
caches. No project configuration or source edits were needed.

## Repeat the trial

Run the commands from a new directory. The checkout below selects the
tested commit independently of the current branch.

```sh
git clone https://github.com/LeeMatthewHiggins/throwback.git
cd throwback
git checkout --detach 0d51ac1c446a8ff7f602d3ad8591289d65f03f10
dart pub get --enforce-lockfile
dart run examples/stale_search.dart
dart run throwback explore search.latest-result
dart run throwback check
```

The example detected two failures in four cases on the broken controller.
The guarded controller passed all four cases with six checks. One saved
regression passed.

```sh
dart run throwback --runner examples/buggy.dart explore search.latest-result --max-cases 4 --max-shrinks 50 --timeout-ms 5000
```

This command **exits 1**. The agent saw `stale-error` and `stale-success`
at step four. Each reduction took 27 attempts, kept all four steps and
shortened `dar` and `dart` to `d` and `t`. Both reproduced in fresh workers.

In a POSIX shell without automatic exit on error, replay both generated
reductions and both original examples. The generated directory names vary.

```sh
for trace in .dart_tool/throwback/failure-*/reduced.json examples/stale-search.json examples/stale-success.json; do
  dart run throwback --runner examples/buggy.dart replay "$trace"
  dart run throwback replay "$trace"
done
dart test test/search_test.dart
(cd example/flutter && flutter pub get --enforce-lockfile && flutter test --no-pub test/stale_search_test.dart)
```

Each input reproduced its category on the broken runner (exit 1) and
passed unchanged on the guarded runner (exit 0). All 23 Dart search tests
and 10 Flutter search tests passed.

```sh
dart run throwback save examples/stale-success.json --name late-success
test ! -e test/regressions/late-success.json
dart run throwback save examples/stale-success.json --name late-success --apply
dart run throwback check
dart test
(cd example/flutter && flutter test --no-pub)
dart test --reporter expanded test/regression_test.dart
git diff --exit-code HEAD
git status --short --untracked-files=all
```

Preview wrote nothing. Applying added only `test/regressions/late-success.json`.
Both saved regressions ran. All 153 Dart tests and 12 Flutter tests passed
with that extra local file.

## Cross-platform results

The [manual workflow](https://github.com/LeeMatthewHiggins/throwback/actions/runs/53124254886) ran the same revision without the extra
local regression. Durations below cover just the ten fresh processes per
suite, including both failures and their guarded controls.

| Runner | Linux | macOS |
| --- | --- | --- |
| Dart 3.12.2 | [10/10 in 11 s](https://github.com/LeeMatthewHiggins/throwback/actions/runs/53124254886/job/164506249539) | [10/10 in 14 s](https://github.com/LeeMatthewHiggins/throwback/actions/runs/53124254886/job/164506249499) |
| Flutter 3.44.4 | [10/10 in 28 s](https://github.com/LeeMatthewHiggins/throwback/actions/runs/53124254886/job/164506249329) | [10/10 in 36 s](https://github.com/LeeMatthewHiggins/throwback/actions/runs/53124254886/job/164506249441) |

Both Dart jobs also completed the [1,920-case search](development.md#search-checks-in-ci).

## Preview decision

Ready for preview use on controlled scenarios. The trial used supplied
controllers and fake requests. It did not exercise human onboarding,
a cold SDK installation, writing a fix from scratch or arbitrary VM,
network and platform scheduling. A passing sample covers only the cases
visited. Publishing is a separate decision.
