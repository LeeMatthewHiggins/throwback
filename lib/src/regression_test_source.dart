import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'trace.dart';

/// Embed a digest of the reviewed trace without copying its input values.
/// Encode the filename as a Dart string literal, including dollar signs.
String regressionTestSource(String name, Duration timeout, Trace trace) {
  final root = Directory.current.resolveSymbolicLinksSync();
  final runner = File.fromUri(Platform.script).resolveSymbolicLinksSync();
  if (!p.isWithin(root, runner) || p.extension(runner) != '.dart') {
    throw const FormatException('Use a Dart runner within the project.');
  }
  final relative = p.posix.joinAll(p.split(p.relative(runner, from: root)));
  final literal = jsonEncode(relative).replaceAll(r'$', r'\$');
  return '''
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

void main() {
  test('$name', () async {
    final result = await Process.run(Platform.resolvedExecutable, [
      File($literal).absolute.path,
      'replay',
      'test/regressions/$name.json',
      '--timeout-ms',
      '${timeout.inMilliseconds}',
      '--json',
    ]);
    final report = jsonDecode(result.stdout as String) as Map<String, Object?>;
    expect(result.exitCode, 0, reason: report['message'] as String?);
    expect(report['schemaVersion'], 1);
    expect(report['exitCode'], 0);
    expect(report['status'], 'passed');
    expect(report['cases'], 1);
    expect(report['path'], 'test/regressions/$name.json');
    expect(
      report['traceDigest'],
      '${trace.digest}',
      reason: 'The replay input differs from the reviewed trace.',
    );
  });
}
''';
}
