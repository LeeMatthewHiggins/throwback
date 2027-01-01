# Throwback for agents

To verify a change in a Dart or Flutter project, start with the
[Throwback skill](skills/throwback/SKILL.md). The [CLI reference](tool/TOOL.md)
covers the JSON reports, exit codes and file writes. Run scenario commands
from the package that owns the trusted `tool/throwback.dart` entry point.
Inspect any alternate registration selected with `--runner`. Use `dart test`
for controller tests and `flutter test` for widgets.
This checkout already exposes the skill. For other projects, see
[installing the skill](README.md#using-a-coding-agent).

## Working on Throwback

- [Public API](lib/throwback.dart) exports the scenario, exploration and
  replay primitives. [Trace](lib/src/trace.dart) holds concrete inputs.
  Keep observed outcomes separate so a failing trace can pass after a fix.
- [Command runner](lib/src/command_runner.dart) registers the commands.
  [CLI output](lib/cli.dart) owns the JSON envelope and process exit codes.
  Keep machine output parseable and diagnostic text out of stdout.
- [Search demo](examples/stale_search.dart) runs the same cases against
  broken and guarded controllers. The [widget tests](example/flutter/test/stale_search_test.dart)
  replay search inputs in Flutter.
- For CLI changes, update the [README](README.md), reference and skill
  where relevant. [Agent documentation tests](test/agent_docs_test.dart)
  run the reference examples against the checkout.

## Check a change

From the repository root, run the Dart checks and the saved regressions.

```sh
dart pub get --enforce-lockfile
dart format --output=none --set-exit-if-changed lib bin tool examples example/throwback.dart test
dart analyze --fatal-infos
dart test
dart run throwback explore search.latest-result --strict
dart run throwback check
```

For changes affecting replay or Flutter, run the widget suite in
`example/flutter` with `flutter pub get --enforce-lockfile`,
`flutter analyze --no-pub --fatal-infos` and `flutter test --no-pub`.
The [development guide](doc/development.md) covers Very Good CLI and
refreshing the Dallow badge. Check packaging with
`dart pub publish --dry-run` from a clean checkout.
