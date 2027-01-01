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
