# Replay a late retry with a virtual clock

A user types `dar`, pauses long enough for the search to start, then types
`dart`. Cancelling the debounce timer prevents a request that hasn't started
yet. A request already in flight can still retry and replace the newer result.

From the checkout, run the [Dart demo](../examples/debounce.dart) and the
[widget test](../example/flutter/test/debounce_test.dart).

```sh
dart pub get
dart run examples/debounce.dart
dart test test/clock_test.dart
cd example/flutter
flutter pub get
flutter test test/debounce_test.dart
```

The demo removes an unnecessary keystroke and an intermediate clock advance.
Both tests replay the same [four-step trace](../examples/debounce.json).
The first advance moves the clock by 300 ms. The second moves it by 550 ms.

| Elapsed | Event |
| --- | --- |
| 0 ms | Type `dar`. |
| 300 ms | The debounce timer fires. Type `dart` after that first request starts. |
| 350 ms | The first request fails and schedules a retry in 450 ms. |
| 600 ms | The second request starts. |
| 650 ms | The second request returns `dart`. |
| 800 ms | The first request retries. |
| 850 ms | The retry returns `dar`. The broken controller displays it. The guarded one keeps `dart`. |

The widget test enters text and pumps a frame after each advance. It inspects
the rendered text at those checkpoints. It cannot see intermediate updates
between them.

## Using the clock

Import `package:throwback/clock.dart` and wrap a scenario's `run` body in
`withVirtualClock`. Inject the clock into the code under test. Here is a
one-step example for a trace containing `{"op":"advance","ms":300}`.

```dart
run: (run) => withVirtualClock(run, (clock) {
  var visible = false;
  final cancel = clock.schedule(const Duration(milliseconds: 300), () {
    visible = true;
  });
  for (final step in run.steps) {
    switch (step) {
      case {'op': 'advance', 'ms': final int ms} when ms >= 0 && ms <= 60000:
        clock.advance(Duration(milliseconds: ms));
        run.check(visible == (clock.elapsed.inMilliseconds >= 300), 'timer');
      default:
        run.invalid('Unknown action');
    }
  }
  cancel();
}),
```

- Each replay starts at zero. Advancing runs all due callbacks, including
  those exactly at the target. Ties follow registration order. A timer
  scheduled inside a callback uses that callback's deadline as its start.
- Cancellation is idempotent and only affects pending timers. A zero-delay
  timer runs on the next advance or during the current advance.
- Negative durations, recursive advances and leftover timers make a replay
  inconclusive. The default `maxCallbacks` limit is 1,000 per replay, shared
  across advances. It bounds chains of zero-delay timers.
- Timer callbacks must run synchronously. Returning a future, scheduling a
  microtask or starting a Dart timer inside a callback is unsupported and
  makes the replay inconclusive. The outer scenario can still await widget
  pumps and other explicit harness work.

Only timers registered with this clock are controlled. It cannot intercept
arbitrary external work, real I/O, native callbacks, isolates, or calls to
`DateTime.now()`. Keep those outside the scenario or replace them with fakes.
