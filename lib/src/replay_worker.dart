import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../throwback.dart';

String _entry() => p.relative(Platform.script.toFilePath());

String _shellWord(String value) => RegExp(r'^[A-Za-z0-9_./-]+$').hasMatch(value)
    ? value
    : "'${value.replaceAll("'", "'\\''")}'";

String replayCommand(String path, Duration timeout) =>
    'dart run ${_shellWord(_entry())} replay ${_shellWord(path)}'
    '${timeout == defaultTimeout ? "" : " --timeout-ms ${timeout.inMilliseconds}"}';

/// Restart the registered Dart entry point without inheriting in-memory state.
Future<String> confirmReplay(
  File trace,
  ReplayResult expected,
  Duration timeout,
) async {
  final child = await Process.start(Platform.resolvedExecutable, [
    _entry(),
    'replay',
    trace.path,
    '--json',
    '--timeout-ms',
    '${timeout.inMilliseconds}',
  ]);
  final stream = child.stdout.transform(utf8.decoder).join();
  final errors = child.stderr.drain<void>();
  final code = await child.exitCode.timeout(
    timeout + const Duration(seconds: 10),
    onTimeout: () {
      child.kill(ProcessSignal.sigkill);
      return -1;
    },
  );
  await errors;
  final output = await stream;
  if (code == 0) return 'did not reproduce';
  if (code != 1) return 'inconclusive';
  try {
    final Object? row = jsonDecode(output);
    if (row is! Map<String, Object?> || row['status'] != 'violation') {
      return 'inconclusive';
    }
    return row['scenario'] == expected.trace.scenario &&
            row['scenarioVersion'] == expected.trace.scenarioVersion &&
            row['invariant'] == expected.trace.invariant &&
            row['category'] == expected.category
        ? 'confirmed'
        : 'different failure';
  } on FormatException {
    return 'inconclusive';
  }
}
