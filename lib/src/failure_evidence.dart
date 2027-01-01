import 'dart:convert';
import 'dart:io';

import 'replay.dart';
import 'trace.dart';

final _commit = RegExp(r'^[0-9a-f]{40}(?:[0-9a-f]{24})?$');
final _version = RegExp(r'^\d+\.\d+\.\d+(?:[-+][0-9a-zA-Z.+-]{1,48})?$');

/// Read only the optional SDK version recorded by pub. A Dart-only project
/// need not have Flutter installed or accessible on PATH.
String? _flutterVersion() {
  final file = File('.dart_tool/package_config.json');
  try {
    if (FileSystemEntity.typeSync(file.path, followLinks: false) !=
            FileSystemEntityType.file ||
        file.lengthSync() > maxTraceBytes) {
      return null;
    }
    final Object? config = jsonDecode(file.readAsStringSync());
    if (config case {
      'flutterVersion': final String version,
    } when _version.hasMatch(version)) {
      return version;
    }
  } on FileSystemException {
    return null;
  } on FormatException {
    return null;
  }
  return null;
}

Future<String?> _revision() async {
  try {
    final result = await Process.run('git', [
      'rev-parse',
      '--verify',
      'HEAD',
    ], stderrEncoding: null);
    final revision = (result.stdout as String).trim();
    if (result.exitCode == 0 && _commit.hasMatch(revision)) return revision;
  } on ProcessException {
    return null;
  } on FormatException {
    return null;
  }
  return null;
}

Future<Map<String, Object?>> failureEnvironment() async => {
  'dart': Platform.version.split(' ').first,
  'flutter': _flutterVersion(),
  'revision': await _revision(),
};

// Never invoke application toJson or toString methods to collect evidence.
bool _scalar(Object? value) => switch (value) {
  null || bool() => true,
  num() => value.isFinite,
  String() => value.length <= 256,
  _ => false,
};

Map<String, Object?> observation(Scenario scenario, ReplayResult result) {
  final include =
      scenario.recordSyntheticState &&
      _scalar(result.expected) &&
      _scalar(result.actual);
  return {
    'step': result.step,
    'redacted': !include,
    if (include) ...{'expected': result.expected, 'actual': result.actual},
  };
}
