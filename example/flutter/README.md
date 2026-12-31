# Replay a search race in Flutter

This example shows how to reuse the Dart scenario’s JSON traces in a widget test. The test drives a fake repository and advances frames explicitly. It does not record real device timing. [See what replay controls](../../doc/blood.md#what-the-two-tools-provide).

From the Throwback checkout, run the widget tests with a Flutter SDK.

```sh
cd example/flutter
flutter pub get
flutter test
```

The [test](test/stale_search_test.dart) types `dar` (A) and then `dart` (B).
It reads the [late error](../../examples/stale-search.json) and
[late success](../../examples/stale-success.json) traces directly.
Reversing the completions gives two more cases. The separate
[debounce test](test/debounce_test.dart) uses a [virtual clock](../../doc/clock.md)
to replay an older request retrying after a newer search succeeds.

Each run starts with a fresh widget and a new instance of the same
[fake service](../../examples/search_replay.dart) the Dart example uses.
After a response arrives, the test lets the future settle, pumps a frame
and reads the visible text. Once B succeeds, the result must stay `dart`.

| Order | A returns | Broken widget | Guarded widget |
| --- | --- | --- | --- |
| A then B | Success | dar → dart | loading → dart |
| A then B | Error | error → dart | loading → dart |
| B then A | Success | dart → dar | dart → dart |
| B then A | Error | dart → error | dart → dart |

A passing suite means Throwback caught both violations in the broken
widget and the guarded widget passed every case. The tests also check
that an impossible completion is reported as inconclusive.

Flutter dependencies stay in this example. The core package works with
the Dart SDK alone.
