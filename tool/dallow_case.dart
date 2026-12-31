// Keep Dallow out of Throwback's dependencies. Each parser gets its own
// temporary package and runs against the same copy of the saved trace.
import 'dart:convert';
import 'dart:io';

import 'package:throwback/throwback.dart';

import '../examples/dallow_baseline.dart';

const _runner = r"""
import 'package:dallow/dallow.dart';
import 'tool/dallow_case.dart' show verify;

String parse(String document) {
  try {
    Baseline.parse(document);
    return 'accepted';
  } on GateException {
    return 'GateException';
  } on TypeError {
    return 'TypeError';
  }
}

Future<void> main(List<String> args) => verify(parse, args.single == 'before');
""";

void _expect(bool ok, String message) {
  if (!ok) throw StateError(message);
}

Future<void> verify(String Function(String) parse, bool before) async {
  final scenario = baselineScenario(parse);
  final campaign = await explore(scenario);
  final failures = campaign.violations.toList();
  final label = before ? 'Before' : 'After';
  print(
    '$label · ${campaign.results.length} cases · ${failures.length} violations',
  );
  _expect(
    campaign.exhausted && campaign.results.length == 30,
    campaign.reason ?? 'Incomplete matrix',
  );
  _expect(failures.length == (before ? 25 : 0), 'Unexpected failure count');
  _expect(failures.every((f) => f.actual == 'TypeError'), 'Expected TypeError');
  final saved = Trace.decode(
    File('examples/dallow-baseline.json').readAsStringSync(),
  );
  final result = await replay(scenario, saved);
  print('$label · saved trace · ${result.status.name}');
  if (!before) {
    _expect(result.status == Status.passed, result.message);
    return;
  }
  final reduced = await shrink(scenario, failures.first);
  print(
    'Reduction · ${reduced.original.trace.steps.length} steps to ${reduced.best.trace.steps.length}',
  );
  _expect(result.sameFailure(reduced.best), 'Saved trace failed to reproduce');
  _expect(
    reduced.best.trace.encode() == saved.encode(),
    'Reduction differs from fixture',
  );
}

Future<void> _dart(Directory project, List<String> args) async {
  final child = await Process.start(
    Platform.resolvedExecutable,
    args,
    workingDirectory: project.path,
    mode: ProcessStartMode.inheritStdio,
  );
  _expect(await child.exitCode == 0, 'Failed to run dart ${args.first}');
}

Future<void> _run(
  String root,
  String dallow,
  String phase,
  bool offline,
) async {
  final project = Directory.systemTemp.createTempSync('throwback-parser-');
  try {
    File('${project.path}/pubspec.yaml').writeAsStringSync(
      jsonEncode({
        'name': 'parser_example',
        'publish_to': 'none',
        'environment': {'sdk': '^3.11.0'},
        'dependencies': {
          'throwback': {'path': root},
          'dallow': {'path': Directory(dallow).absolute.path},
        },
      }),
    );
    for (final path in [
      'tool/dallow_case.dart',
      'examples/dallow_baseline.dart',
      'examples/dallow-baseline.json',
    ]) {
      final target = File('${project.path}/$path');
      target.parent.createSync(recursive: true);
      File('$root/$path').copySync(target.path);
    }
    File('${project.path}/run.dart').writeAsStringSync(_runner);
    await _dart(project, ['pub', 'get', if (offline) '--offline']);
    await _dart(project, ['run.dart', phase]);
  } finally {
    project.deleteSync(recursive: true);
  }
}

Future<void> main(List<String> args) async {
  final offline = args.lastOrNull == '--offline';
  if (args.length != (offline ? 4 : 3)) {
    stderr.writeln(
      'Usage: dart tool/dallow_case.dart THROWBACK BEFORE AFTER [--offline]',
    );
    exitCode = 64;
    return;
  }
  final root = Directory(args.first).absolute.path;
  await _run(root, args[1], 'before', offline);
  await _run(root, args[2], 'after', offline);
}
