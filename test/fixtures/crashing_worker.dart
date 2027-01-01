import 'dart:io';

import 'package:throwback/cli.dart';
import 'package:throwback/throwback.dart';

Future<void> main(List<String> args) async {
  if (args.first == 'replay') throw StateError('private worker setup');
  exitCode = await runThrowback(args, [
    Scenario(
      id: 'counter',
      invariant: 'never-negative',
      cases: () => [
        [
          {'op': 'reset'},
          {'op': 'decrement'},
        ],
      ],
      run: (run) {
        for (final step in run.steps) {
          if (step['op'] == 'decrement') {
            run.violate(
              'underflow',
              expected: 'private goal',
              actual: 'private state',
            );
          }
        }
      },
    ),
  ]);
}
