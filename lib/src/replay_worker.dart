import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../throwback.dart';
import 'child.dart';

String _entry() {
  final entry = p.relative(Platform.script.toFilePath());
  return entry.startsWith('-') ? './$entry' : entry;
}

String _shellWord(String value) => RegExp(r'^[A-Za-z0-9_./-]+$').hasMatch(value)
    ? value
    : "'${value.replaceAll("'", "'\\''")}'";

String replayCommand(String path, Duration timeout) =>
    'dart run ${_shellWord(_entry())} replay'
    '${timeout == defaultTimeout ? "" : " --timeout-ms ${timeout.inMilliseconds}"}'
    '${path.startsWith("-") ? " --" : ""} ${_shellWord(path)}';

Future<(int, String)> _worker(File trace, Duration timeout) async {
  final bytes = BytesBuilder(copy: false);
  final code = await runDartChild(
    [
      _entry(),
      'replay',
      trace.path,
      '--json',
      '--timeout-ms',
      '${timeout.inMilliseconds}',
    ],
    output: bytes,
    timeout: timeout + const Duration(seconds: 10),
  );
  try {
    return (code, utf8.decode(bytes.takeBytes()));
  } on FormatException {
    return (2, '');
  }
}

/// Restart the registered Dart entry point without inheriting in-memory state.
Future<String> confirmReplay(
  File trace,
  ReplayResult expected,
  Duration timeout,
) async {
  final (code, output) = await _worker(trace, timeout);
  return classifyReplay(
    code,
    output,
    expected.failureIdentity,
    path: trace.path,
    digest: expected.trace.digest,
  );
}

FailureIdentity? _identity(Object? value) {
  if (value
      case {
        'scenario': final String scenario,
        'scenarioVersion': final int version,
        'invariant': final String invariant,
        'category': final String category,
      }
      when version > 0 &&
          [scenario, invariant, category].every((id) => id.trim().isNotEmpty)) {
    return (
      scenario: scenario,
      scenarioVersion: version,
      invariant: invariant,
      category: category,
    );
  }
  return null;
}

bool _isReplay(Map<String, Object?> row, int code) => switch (row) {
  {
    'schemaVersion': int() && 1,
    'exitCode': final int reported,
    'cases': int() && 1,
    'steps': int() && >= 0,
    'checks': int() && >= 0,
    'coverage': List<Object?>(),
    'message': String(),
  } =>
    reported == code,
  _ => false,
};

Map<String, Object?>? _decodeReplay(
  int code,
  String output,
  String path,
  String digest,
) {
  if (code != 0 && code != 1) return null;
  try {
    final Object? row = jsonDecode(output);
    if (row is! Map<String, Object?> || !_isReplay(row, code)) return null;
    return row['path'] == path && row['traceDigest'] == digest ? row : null;
  } on FormatException {
    return null;
  }
}

/// A worker exit alone cannot distinguish a crash from a violation.
String classifyReplay(
  int code,
  String output,
  FailureIdentity? expected, {
  required String path,
  required String digest,
}) {
  final row = _decodeReplay(code, output, path, digest);
  if (expected == null || row == null) return 'inconclusive';
  if (code == 0 && row['status'] == 'passed') return 'did not reproduce';
  if (code != 1 || row['status'] != 'violation') return 'inconclusive';
  final identity = _identity(row['failureIdentity']);
  if (identity == null || identity != _identity(row)) return 'inconclusive';
  return identity == expected ? 'confirmed' : 'different failure';
}
