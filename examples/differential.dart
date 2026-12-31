// Check a binary search against a small linear scan.
import 'dart:io';

import 'package:throwback/cli.dart';
import 'package:throwback/differential.dart';
import 'package:throwback/throwback.dart';

typedef _Query = ({List<int> values, int target});

int? _linear(_Query query) {
  if (query.values.length > 32) return null;
  final index = query.values.indexWhere((value) => value >= query.target);
  return index < 0 ? query.values.length : index;
}

int _binary(_Query query, {required bool fixed}) {
  var low = 0;
  var high = query.values.length;
  while (low < high) {
    final mid = (low + high) ~/ 2;
    final value = query.values[mid];
    // The broken version skips matches instead of keeping the first one.
    if (fixed ? value < query.target : value <= query.target) {
      low = mid + 1;
    } else {
      high = mid;
    }
  }
  return low;
}

_Query _decode(Replay run, Step step) {
  if (step case {
    'op': 'find',
    'values': final List<Object?> items,
    'target': final int target,
  }) {
    final values = <int>[];
    for (final item in items) {
      if (item is! int || (values.isNotEmpty && item < values.last)) {
        run.invalid('Expected sorted integers');
      }
      values.add(item);
    }
    return (values: List<int>.unmodifiable(values), target: target);
  }
  run.invalid('Expected a find action');
}

Scenario lowerBoundScenario({required int seed, required bool fixed}) =>
    Scenario(
      id: 'search.lower-bound',
      invariant: 'first-index-at-least-target',
      requireCheck: true,
      samples: SeededCases(
        seed: seed,
        build: (draw) {
          final length = draw.integer(0, 32, boundaries: true);
          int value() => draw.integer(-9, 9, boundaries: true);
          final values = List.generate(length, (_) => value())..sort();
          return [
            {'op': 'find', 'values': values, 'target': value()},
          ];
        },
      ),
      simplify: (step) sync* {
        if (step case {
          'op': 'find',
          'values': final List<Object?> values,
          'target': final int target,
        } when values.contains(target)) {
          yield {
            'op': 'find',
            'values': [target],
            'target': target,
          };
        }
      },
      run: (run) {
        for (final step in run.steps) {
          run.compare(
            _decode(run, step),
            category: 'wrong-insertion-index',
            reference: _linear,
            implementation: (query) => _binary(query, fixed: fixed),
          );
        }
      },
    );

Future<void> main(List<String> args) async {
  const seed = int.fromEnvironment('SEED', defaultValue: 42);
  const fixed = bool.fromEnvironment('FIXED');
  final scenario = lowerBoundScenario(seed: seed, fixed: fixed);
  if (args.isNotEmpty) {
    exitCode = await runThrowback(args, [scenario]);
    return;
  }
  final report = await explore(scenario, maxCases: 64);
  print('${report.outcome.name} · ${report.results.length} cases · seed $seed');
  if (report.outcome == Outcome.inconclusive) throw StateError(report.reason!);
  if (report.violations.isEmpty) return;
  final reduced = await shrink(scenario, report.violations.first);
  final failure = reduced.best;
  print('Reduced input · ${failure.trace.steps.single}');
  print('Expected index ${failure.expected}, got ${failure.actual}');
  exitCode = 1;
}
