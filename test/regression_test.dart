import 'dart:io';

import 'package:test/test.dart';
import 'package:throwback/cli.dart' show loadTrace, regressionFiles;
import 'package:throwback/throwback.dart';
import 'package:throwback/test_events.dart';

import '../examples/stale_search.dart';

void main() {
  final guarded = searchScenario(guard: true);
  final files = regressionFiles();
  test('saved regressions are present', () => expect(files, isNotEmpty));
  for (final path in files) {
    test(path, () async {
      final result = await replay(guarded, loadTrace(path));
      if (Platform.environment['THROWBACK_EVENTS'] == '1') {
        recordReplay(result, path: path);
      }
      expect(
        result.status,
        Status.passed,
        reason: result.category ?? result.message,
      );
    });
  }
}
