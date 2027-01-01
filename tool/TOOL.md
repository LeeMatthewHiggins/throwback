---
name: throwback
description: Explore Dart scenarios, replay concrete failures and save regression traces in Dart and Flutter packages.
---

# Throwback CLI reference

Use Dart 3.11 or later. Run `dart run throwback` from the package root
after adding the [local dependency](../README.md#install). Global
activation and Dallow are optional. Inspect the selected Dart registration
before running any scenario commands.
Help and skill installation work without an entry point.
See the [skill](../skills/throwback/SKILL.md) for scenario design and
[registration](../README.md#use-it-in-another-project) for a minimal project.

These examples use the checkout. For [0.0.3](https://github.com/LeeMatthewHiggins/throwback/blob/v0.0.3/README.md),
use the linked release guide. The `watch` command, `save --dart-test`
and `--runner` require a newer version. Check the local CLI’s `--help`
and `save --help` first. Put `--runner` before the command.

## Commands

| Command | What it does |
| --- | --- |
| `explore <scenario>` | Run generated cases and reduce the first violation per category. |
| `replay <file>` | Run one trace with its registered scenario, version and invariant. |
| `save <file> --name <case> [--dart-test]` | Preview a fixture and optional test. Add `--apply` to write the files. |
| `watch <scenario>` | Replay previous failures, check every regression and explore one scenario after each edit. |
| `check` | Replay the JSON files directly under `test/regressions/` in filename order. An empty set is inconclusive. |
| `install-skill` | Install the bundled agent skill in `.agents/skills/throwback/SKILL.md` under the current directory. |

In a project that depends on Throwback, install the skill with the
following command. The Throwback checkout already provides the skill
through a symlink.

```sh
dart run throwback install-skill --json
```

Try these examples in the Throwback checkout after `dart pub get`. They
use the guarded search controller and leave the regression suite unchanged.

```sh
dart run throwback explore search.latest-result --max-cases 4 --max-shrinks 50 --timeout-ms 5000 --strict --json
dart run throwback replay examples/stale-search.json --json
dart run throwback save examples/stale-success.json --name preview-late-success --dart-test --json
dart run throwback check --json
dart run throwback watch search.latest-result --first examples/stale-search.json --strict --once --json
```

Switch to the deliberately broken registration with the same trace.
This command reports `stale-error` at step 4 and exits 1.

```sh
dart run throwback --runner examples/buggy.dart replay examples/stale-search.json --json
```

For the same traces under the standard test runners, use
`dart test test/search_test.dart` in the checkout and
`flutter test test/stale_search_test.dart` in `example/flutter` after
`flutter pub get`. The widget tests pump frames and read the visible text.

## Options

| Option | Scope | Meaning |
| --- | --- | --- |
| `--help` or `-h` | All | Show usage without a project entry point. Try `dart run throwback help save`. |
| `--json` | All | Emit one report on stdout. Keep stderr separate. |
| `--runner` | Scenarios | Trusted project-relative `.dart` registration, default `tool/throwback.dart`. Absolute paths, parent traversal and symlinks outside the project are rejected. |
| `--timeout-ms` | Scenarios | Asynchronous timeout per case, default 5000. It cannot stop synchronous loops or cancel external work. |
| `--first` | Watch | Replay a saved file first on each cycle. Repeat the flag for more paths. |
| `--once` | Watch | Exit after one cycle. Required with `--json`. |
| `--strict` | Explore, watch | Require a check in every case and reject partial exploration. |
| `--max-cases` | Explore, watch | Case limit, default 100. |
| `--max-shrinks` | Explore, watch | Reduction attempts per category, default 100. Use 0 to skip attempts. |
| `--name` | Save | Required basename without extension. Start with a letter or digit and use up to 80 ASCII letters, digits, underscores or hyphens. |
| `--dart-test` | Save | Include `test/regressions/<case>_test.dart` for `dart test`. Requires `package:test` and a project-local Dart runner. |
| `--apply` | Save | Write `test/regressions/<case>.json` and any requested test. Refuse existing destinations. |
| `--global` | Install-skill | Use your home directory as the base for `.agents/skills/`. |
| `--force` | Install-skill | Replace an edited skill file. Symlinks and directories are never replaced. |

## Watch mode

Omit `--once --json` from the watch example for continuous feedback.
Every cycle starts with any `--first` paths, then replays failed
regressions and confirmed exploration traces from the last completed
cycle. Watch refreshes these failures even when there are no saved
regressions. A cancelled cycle leaves them intact. Watch skips unconfirmed
exploration inputs unless you request one explicitly with `--first`.
Watch then runs the full `check` and the named scenario’s bounded
`explore`. Each stage starts a fresh Dart process using the selected
registration. Run your ordinary Dart or Flutter tests separately.

An empty regression suite or inconsistent stage report makes the cycle
inconclusive unless a stage finds a violation. A passing
`check` needs one passing result for each saved trace. A strict exploration
must finish within its case limit, report at least as many checks as cases,
cover every required event and report no violations or failures.

Watch polls local file metadata every 150 ms. It follows Dart files
in the project, `pubspec.yaml`, `pubspec.lock`, the registration,
`test/regressions/` and priority traces. It skips hidden directories,
`build/`, `node_modules/` and linked directories during traversal.
For other inputs or dependencies outside the project, restart watch.
An edit cancels obsolete work and starts another cycle after 200 ms
without changes. Restore a deleted required regression or restart
watch to accept a smaller suite. Ctrl+C interrupts the run.

An edit during `--once` makes the result inconclusive. For a stable cycle,
text output lists each requested replay path, then `check` and `explore`.
Each line shows the outcome and count. A missing count appears as
`count unavailable`. The final verdict shows the time to the first violation
if a stage failed a rule.

With `--once --json`, the report includes ordered `stages`, total `elapsedMs` and
`firstFailureMs` when a stage reports a violation. Timing starts at
the last detected edit (including debounce) or the first cycle’s start,
and includes child process startup. A stage pass only covers that stage.
Treat only a completed cycle as current. Use `--strict` for finite
exploration and rerun required checks in CI without watch or Dallow.

## Read a report

Check both the process exit code and the JSON fields `schemaVersion`
(currently 1), `status`, `exitCode` and `message`. Help prints text.
A missing entry point exits 64. Treat cancelled runs and missing or
malformed reports as incomplete.

| Exit | Meaning |
| --- | --- |
| `0` | `passed`, a non-strict `sampled` run, `preview`, `saved`, `installed`, `unchanged` or help. |
| `1` | `violation`. At least one invariant failed. |
| `2` | `inconclusive` or a strict run that returned `sampled`. |
| `64` | Usage or input error, such as an unknown scenario or malformed trace. The JSON status is `inconclusive` when a report is available. |
| `130` | Launcher interrupted by SIGINT on POSIX. A report may be absent. |
| `143` | Launcher terminated by SIGTERM on POSIX. A report may be absent. |

- **Install-skill** reports the destination `path` and returns
  `unchanged` if the skill already matches this CLI. A different file
  requires `--force` and otherwise exits 64.
- **Explore** reports `cases`, `checks`, `coverage`, `missingCoverage`,
  `exhausted`, `violations` and `failures`. A finite run can pass only
  within its declared cases. Seeded runs always sample. A violation
  takes precedence over missing coverage.
- **Failures** include `category`, `original`, `reduced` and `report`.
  Each category gets a directory under `.dart_tool/throwback/` with
  both traces and `report.json`. Use `recommended` to identify a
  confirmed replay. The printed command invokes the selected registration
  directly and quotes paths for a POSIX shell. For automation, pass
  each argument separately, including filenames containing spaces. Keep
  these artifacts local until reviewed.
- **Replay** reports `scenario`, `scenarioVersion`, `invariant`, `steps`
  and `checks`. A trace must be a regular file up to 1 MiB with at most
  4,096 steps. A single replay can cover a subset of required events.
- **Save** reports `path`, `steps`, `traceDigest` and `replayStatus`. With `--dart-test`
  it also returns `testPath` and, on preview, `testSource`. The test replays
  one trace with the same project runner and timeout. Review inputs in the
  source file and omit `--apply` to cancel. Text output gives the replay
  verdict on a separate line with the failure category and step when
  available. A successful preview or write exits 0 even for a violation.
  An incomplete replay exits 2 and writes nothing.
- **Check** reports a case count and per-file `results` for a completed
  run. Text output gives a one-line summary when all regressions pass.
  Otherwise it counts failures and inconclusive cases and lists each
  affected file with its category or where replay stopped. A violation
  takes precedence over an inconclusive case. A malformed file stops
  the command.

Replay, save and completed check rows include `traceDigest`, the lowercase
SHA-256 of the UTF-8 trace JSON encoded by Dart after recursively sorting
object keys. It covers the rule and ordered inputs independently of the
replay result. Newly generated tests require the reviewed digest.

To [require an exact set](../README.md#keep-reviewed-inputs-fixed), pass
`reviewedRegressions` to `runThrowback`. Both check and watch then require
those paths and digests. A missing, extra or changed case makes the check
inconclusive unless another replay establishes a violation. Omit the map
to discover the current files. Test event markers alone do not verify file
contents.

[Versioned result examples](../doc/results.md) show each exploration outcome
and the linked Dart and Flutter test reports. CLI reports identify the
`runner` as `dart` and include `entryPoint` when run from a project-local Dart
source file. Each replay row includes its trace `path` and `timeoutMs`.

### Match a failure

Only violations have a `failureIdentity`. Compare its `scenario`,
`scenarioVersion`, `invariant` and `category`. A changed payload, step
number or stack line can still reproduce the same failure. A worker
crash, timeout or setup exception cannot confirm a reduction.

Throwback replays the reduction in a fresh Dart process and records
`confirmation`. If it fails to confirm, another fresh process replays
the original against its own failure identity. `originalConfirmation`
records that result and is null when the reduction reproduced the failure.
A clean pass means `did not reproduce`. A different identity means
`different failure`.
An invalid history, crash or unfinished worker means `inconclusive`.

| `recommended` | What to replay |
| --- | --- |
| `reduced` | The reduction reproduced the failure. Use its `command`. |
| `original` | Only the original reproduced the failure. Its `command` keeps the original setup. |
| `null` | Neither trace reproduced the failure. The original’s `diagnosticCommand` is unconfirmed. There is no `command`. |

`path`, `step` and `steps` describe the selected input, or the original
for diagnosis. A failure before the first action has no `step`. Compare
`originalStep` and `reducedStep` for the two observations, and
`originalSteps` and `reducedSteps` for their lengths. A violation still
exits 1 even if neither trace confirms. Check for shared caches or
missing setup before saving a regression. The [leaky cache fixture](../test/fixtures/leaky_state.dart)
exercises these outcomes.

Each exploration failure's `report` path points to `report.json`. It
records the Dart version, Flutter version from pub’s package configuration
and Git HEAD revision, with `null` for unavailable metadata. It includes
the case count, exhaustion, limits, reduction attempts and seed when used.
The `evidence.original` and `evidence.reduced` entries each give the first
failing `step` (one-based, or `null` before the first action).

State is redacted by default. For synthetic data only, set
`recordSyntheticState: true` on the scenario to save `expected` and
`actual` locally. Both must be null, booleans, finite numbers or strings
up to 256 UTF-16 code units. Otherwise the pair stays redacted. These
observations stay out of stdout and the replay traces. Use public labels
for IDs and categories and review concrete input values before sharing.
