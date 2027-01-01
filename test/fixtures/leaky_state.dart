import 'dart:io';

import 'package:throwback/cli.dart';
import 'package:throwback/throwback.dart';

// Intentionally wrong. Only a previous case can warm this process.
bool _warm = false;

Future<void> main(List<String> args) async {
  exitCode = await runThrowback(args, [
    Scenario(
      id: 'cache',
      invariant: 'isolated',
      cases: () => [
        [
          {'op': 'warm'},
        ],
        for (final onCold in ['pass', 'different', 'invalid'])
          [
            {'op': 'padding'},
            {'op': 'read', 'cold': onCold},
          ],
      ],
      run: (run) {
        for (final step in run.steps) {
          switch (step) {
            case {'op': 'warm'}:
              _warm = true;
            case {'op': 'padding'}:
              continue;
            case {'op': 'read', 'cold': final String cold}:
              if (_warm) run.violate('leaked-$cold');
              if (cold == 'different') run.violate('cold-read');
              if (cold == 'invalid') run.invalid('Missing setup');
              run.check(true, 'cold-read');
            default:
              run.invalid('Unknown action');
          }
        }
      },
    ),
  ]);
}
