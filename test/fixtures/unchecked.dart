import 'dart:io';

import 'package:throwback/cli.dart';
import 'package:throwback/throwback.dart';

// The counter can become negative without ever evaluating its invariant.
Future<void> main(List<String> args) async {
  exitCode = await runThrowback(args, [
    Scenario(
      id: 'counter',
      invariant: 'never-negative',
      cases: () => [
        [
          {'op': 'decrement'},
        ],
      ],
      run: (run) {
        var value = 0;
        for (final step in run.steps) {
          if (step['op'] == 'decrement') value--;
        }
        print('Final value: $value');
      },
    ),
  ]);
}
