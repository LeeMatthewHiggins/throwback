# Choose when a request finishes

Use `ControlledRequests` when a test needs two outstanding requests and you
want to choose which one completes first. The application receives ordinary
Dart futures. The scenario supplies the responses.

Create a new helper inside each `Scenario.run`. For example, these two
requests start in order. The second succeeds before the first fails.

```dart
import 'package:throwback/requests.dart';
import 'package:throwback/throwback.dart';

Future<void> responses(Replay run) async {
  final requests = ControlledRequests<String, String>(run);
  final first = requests.start('A').onError<StateError>((_, _) => 'error');
  final second = requests.start('B');

  requests.complete('B', 'dart');
  run.check(await second == 'dart', 'wrong-response');

  requests.fail('A', StateError('Simulated failure'));
  run.check(await first == 'error', 'missing-error');
  requests.finish();
}
```

This small example fixes the order in code. To explore other orders, let
`run.steps` choose which ID to complete or fail, as the [search example](../examples/search_replay.dart)
does. Give each attempt its own ID, including retries. You can use
`isPending(id)` to check that an action really started a request.

Call `finish()` after the last step on the normal path. An unfinished
request, a reused ID or a response without a pending request makes the run
inconclusive. A simulated failure delivers an error to the application.
Your own check decides whether the application handled it correctly.

After each completion, wait for the application to update before reading
the result. The [Dart controller](../examples/stale_search.dart) awaits its
response handler. The [widget test](../example/flutter/test/stale_search_test.dart)
settles the futures and pumps a frame. The helper only controls the
requests you route through it.
