import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'regression_test_source.dart';
import 'trace.dart';

/// Resolve the operator's choice before launching a Dart process. An absolute
/// script argument also prevents a leading dash from selecting a VM flag.
String projectRegistration(String path) {
  const error = FormatException(
    'Choose a trusted project-relative .dart runner from the package root '
    '(default tool/throwback.dart).',
  );
  final file = File(path);
  if (!p.isRelative(path) ||
      p.split(path).contains('..') ||
      p.extension(path) != '.dart' ||
      !file.existsSync()) {
    throw error;
  }
  final root = Directory.current.resolveSymbolicLinksSync();
  final target = file.resolveSymbolicLinksSync();
  if (!p.isWithin(root, target)) throw error;
  return file.absolute.path;
}

/// A watch cycle can re-enter its registration for individual commands.
/// The outer CLI must never select its own launcher as that registration.
String projectEntry(String path, Uri launcher) {
  final entry = projectRegistration(path);
  if (launcher.scheme == 'file' &&
      FileSystemEntity.identicalSync(
        File(entry).resolveSymbolicLinksSync(),
        File.fromUri(launcher).resolveSymbolicLinksSync(),
      )) {
    throw const FormatException(
      'Choose a registration other than the CLI itself.',
    );
  }
  return entry;
}

/// Only a CLI argument or a discovered test file may select an input file.
Trace loadTrace(String path) {
  final file = File(path);
  if (FileSystemEntity.typeSync(path, followLinks: false) !=
          FileSystemEntityType.file ||
      file.lengthSync() > maxTraceBytes) {
    throw const FormatException('Expected a regular trace file up to 1 MiB');
  }
  return Trace.decode(file.readAsStringSync());
}

void _prepare(String path, {required bool create}) {
  final type = FileSystemEntity.typeSync(path, followLinks: false);
  if (type == FileSystemEntityType.notFound) {
    if (create) Directory(path).createSync();
  } else if (type != FileSystemEntityType.directory) {
    throw const FormatException('Expected a directory without symlinks');
  }
}

String _dir(String parent, String name, {required bool create}) {
  _prepare(parent, create: create);
  final path = p.join(parent, name);
  _prepare(path, create: create);
  return path;
}

File _write(String path, Trace trace) {
  final file = File(path)..createSync(exclusive: true);
  file.writeAsStringSync(trace.encode(), flush: true);
  return file;
}

/// Check each segment before descending, including the skill directory.
File skillDestination(String root) {
  var directory = root;
  for (final name in ['.agents', 'skills', 'throwback']) {
    directory = _dir(directory, name, create: true);
  }
  return File(p.join(directory, 'SKILL.md'));
}

Directory artifactDirectory() {
  final base = _dir('.dart_tool', 'throwback', create: true);
  return Directory(base).createTempSync('failure-');
}

File writeTrace(Directory dir, String file, Trace trace) =>
    _write(p.join(dir.path, file), trace);

/// Preview by default. Never derive paths from the contents of a trace.
({String path, String? testPath, String? testSource}) saveRegression(
  String name,
  Trace trace, {
  required bool apply,
  required bool dartTest,
  required Duration timeout,
}) {
  if (!RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}$').hasMatch(name)) {
    throw const FormatException(
      'Use a short name with letters, digits, underscores or hyphens',
    );
  }
  final source = dartTest ? regressionTestSource(name, timeout, trace) : null;
  final root = _dir('test', 'regressions', create: apply);
  final path = p.join(root, '$name.json');
  final testPath = dartTest ? p.join(root, '${name}_test.dart') : null;
  final files = {path: trace.encode(), if (testPath != null) testPath: source!};
  for (final file in files.keys) {
    if (FileSystemEntity.typeSync(file, followLinks: false) !=
        FileSystemEntityType.notFound) {
      throw const FormatException('A regression with this name already exists');
    }
  }
  if (apply) _writeRegression(files);
  return (path: path, testPath: testPath, testSource: source);
}

// Reserve both names exclusively before writing either one. Only remove
// files created by this invocation if an I/O error interrupts the pair.
void _writeRegression(Map<String, String> files) {
  final created = <File>[];
  try {
    for (final path in files.keys) {
      created.add(File(path)..createSync(exclusive: true));
    }
    for (final file in created) {
      file.writeAsStringSync(files[file.path]!, flush: true);
    }
  } on FileSystemException {
    for (final file in created) {
      if (file.existsSync()) file.deleteSync();
    }
    rethrow;
  }
}

List<String> regressionFiles() {
  final root = _dir('test', 'regressions', create: false);
  if (!Directory(root).existsSync()) return [];
  return Directory(root)
      .listSync(followLinks: false)
      .map((f) => f.path)
      .where((path) => p.extension(path) == '.json')
      .toList()
    ..sort();
}

String writeReport(Directory dir, Map<String, Object?> report) {
  final file = File(p.join(dir.path, 'report.json'))
    ..createSync(exclusive: true);
  file.writeAsStringSync(jsonEncode(report));
  return file.path;
}
