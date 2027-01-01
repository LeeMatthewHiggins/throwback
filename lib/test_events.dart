/// Link a replay to its containing Dart or Flutter test without depending on
/// either test framework.
library;

import 'dart:convert';

import 'throwback.dart';

typedef _Json = Map<String, Object?>;

/// The rule a replay should exercise, declared independently of its marker.
typedef ReplayIdentity = ({
  String scenario,
  int scenarioVersion,
  String invariant,
});

enum TestRunner {
  dart('dart test'),
  flutter('flutter test');

  const TestRunner(this.command);
  final String command;
}

const _prefix = 'throwback:';

/// Print once inside a test, before asserting the outcome. The JSON reporter
/// associates the message with the running test. Use synthetic IDs and paths.
/// Reserve [expectedCategory] for a deliberately broken demonstration.
void recordReplay(
  ReplayResult result, {
  required String path,
  String? expectedCategory,
}) {
  final marker = {
    'schemaVersion': 1,
    'path': path,
    'scenario': result.trace.scenario,
    'scenarioVersion': result.trace.scenarioVersion,
    'invariant': result.trace.invariant,
    'status': result.status.name,
    'checks': result.checks,
    if (result.category != null) 'category': result.category,
    if (expectedCategory != null) 'expectedCategory': expectedCategory,
  };
  print('$_prefix${jsonEncode(marker)}');
}

/// Inspect one complete JSON reporter stream and its process exit code.
/// Apply this to dedicated suites. Any skipped or retried test makes a pass
/// inconclusive. Use [requiredPaths] to detect missing or filtered replays.
/// Each path in [requiredIdentities] also requires a regular replay. All
/// markers for that path must match its rule, including demonstrations.
/// These checks do not compare the underlying trace steps.
Map<String, Object?> testReport(
  Iterable<String> lines, {
  required TestRunner runner,
  required int runnerExitCode,
  required Iterable<String> requiredPaths,
  Map<String, ReplayIdentity> requiredIdentities = const {},
}) {
  var events = _Events(runner);
  try {
    for (final line in lines) {
      if (line.trim().isNotEmpty) events.add(jsonDecode(line));
    }
  } on FormatException {
    // Reporter output can include arbitrary console output and stack traces.
    events = _Events(runner);
  }
  return events.report(runnerExitCode, requiredPaths, requiredIdentities);
}

bool _matchesIdentities(
  Iterable<_Json> records,
  Map<String, ReplayIdentity> identities,
) {
  if (identities.isEmpty) return true;
  final missing = identities.keys.toSet();
  for (final row in records) {
    final path = row['path'];
    final expected = identities[path];
    if (expected == null) continue;
    if (row['scenario'] != expected.scenario ||
        row['scenarioVersion'] != expected.scenarioVersion ||
        row['invariant'] != expected.invariant) {
      return false;
    }
    if (row['expectedCategory'] == null) missing.remove(path);
  }
  return missing.isEmpty;
}

void _require(bool condition) {
  if (!condition) throw const FormatException('Invalid test events');
}

final class _Test {
  _Test(this.suiteID);
  final int suiteID;
  _Json? record;
  bool finished = false;
  bool skipNotified = false;
}

final class _Events {
  _Events(this.runner);
  final TestRunner runner;
  final _suites = <int>{};
  final _tests = <int, _Test>{};
  bool _started = false;
  bool _done = false;
  bool _success = false;
  bool _error = false;
  int? _suiteCount;

  void add(Object? event) {
    _require(!_done);
    if (!_started) {
      _require(event is _Json && event['type'] == 'start');
      _started = true;
      return;
    }
    // Flutter --machine interleaves its own process notifications.
    if (runner == TestRunner.flutter && event is List<Object?>) {
      if (event case [{'event': 'test.startedProcess'}]) return;
      throw const FormatException();
    }
    if (event is! _Json) throw const FormatException();
    _event(event);
  }

  void _event(_Json event) {
    switch (event['type']) {
      case 'suite':
        _require(_suites.add(_id(event['suite'], 'id')));
      case 'allSuites':
        _require(_suiteCount == null);
        _suiteCount = _id(event, 'count');
      case 'testStart':
        final id = _id(event['test'], 'id');
        final suite = _id(event['test'], 'suiteID');
        _require(_suites.contains(suite));
        _require(!_tests.containsKey(id));
        _tests[id] = _Test(suite);
      case 'print':
        _message(event);
      case 'error':
        _error = true;
      case 'testDone':
        _finish(event);
      case 'done':
        _done = true;
        _success = event['success'] == true;
      default:
        _require(event['type'] is String && event['type'] != 'start');
    }
  }

  int _id(Object? data, String key) {
    if (data is _Json) {
      if (data[key] case final int id) return id;
    }
    throw const FormatException();
  }

  _Test _active(_Json event) {
    final test = _tests[_id(event, 'testID')];
    if (test == null || test.finished) throw const FormatException();
    return test;
  }

  void _message(_Json event) {
    if (event['messageType'] == 'skip') {
      _active(event).skipNotified = true;
      return;
    }
    final message = event['message'];
    if (message is! String || !message.startsWith(_prefix)) return;
    final test = _active(event);
    _require(event['messageType'] == 'print' && test.record == null);
    final Object? marker = jsonDecode(message.substring(_prefix.length));
    test.record = _record(marker, test.suiteID, event['testID']);
  }

  _Json _record(Object? marker, int suiteID, Object? testID) {
    if (marker is! _Json) throw const FormatException();
    if (marker case {
      'schemaVersion': int() && 1,
      'scenario': final String scenario,
      'scenarioVersion': final int version,
      'invariant': final String invariant,
      'status': 'passed' || 'violation' || 'inconclusive',
      'path': final String path,
      'checks': final int checks,
    }) {
      _require(version > 0);
      _require([scenario, invariant, path].every((id) => id.trim().isNotEmpty));
      final identity = {
        'scenario': scenario,
        'scenarioVersion': version,
        'invariant': invariant,
      };
      final category = marker['category'];
      if (marker['status'] == 'violation') {
        _require(category is String && category.isNotEmpty);
      } else {
        _require(category == null);
      }
      final expected = marker['expectedCategory'];
      _require(expected == null || expected is String);
      _require(checks >= 0);
      return {
        ...identity,
        'suiteID': suiteID,
        'testID': testID,
        'path': path,
        'status': marker['status'],
        'checks': checks,
        if (marker['status'] == 'violation')
          'failureIdentity': {...identity, 'category': category},
        if (expected != null) 'expectedCategory': expected,
      };
    }
    throw const FormatException();
  }

  void _finish(_Json event) {
    final test = _active(event)..finished = true;
    if (event['result'] != 'success') _error = true;
    if (test.skipNotified ||
        event['skipped'] != false ||
        event['retried'] == true ||
        event['result'] == 'error' ||
        (event['hidden'] != false && test.record != null)) {
      // A runner can report success for a skipped test. Neither a skip nor
      // an infrastructure error establishes a property failure.
      test.record = null;
      _error = true;
    }
  }

  _Json report(
    int code,
    Iterable<String> requiredPaths,
    Map<String, ReplayIdentity> requiredIdentities,
  ) {
    final records = _tests.values.map((t) => t.record).nonNulls;
    final results = records
        .where((r) => r['expectedCategory'] == null)
        .toList();
    final demos = records.where((r) => r['expectedCategory'] != null).toList();
    final complete =
        _complete(code) && _matchesIdentities(records, requiredIdentities);
    var status = Status.inconclusive;
    if (complete && records.any(_unexpectedViolation)) {
      status = Status.violation;
    } else if (complete && _passed(code, results, demos, requiredPaths)) {
      status = Status.passed;
    }
    return {
      'schemaVersion': 1,
      'runner': runner.command,
      'runnerExitCode': code,
      'status': status.name,
      'cases': results.length,
      'results': results,
      'demonstrations': demos,
      'exitCode': switch (status) {
        Status.passed => 0,
        Status.violation => 1,
        Status.inconclusive => 2,
      },
    };
  }

  bool _unexpectedViolation(_Json row) =>
      row['status'] == 'violation' &&
      (row['failureIdentity'] as _Json)['category'] != row['expectedCategory'];

  // A test assertion can legitimately exit 1. Other worker failures cannot
  // establish a property violation, even if a marker reached stdout.
  bool _complete(int code) =>
      _done &&
      (code == 0 || code == 1) &&
      _suiteCount == _suites.length &&
      _tests.values.every((t) => t.finished);

  bool _passed(
    int code,
    List<_Json> results,
    List<_Json> demos,
    Iterable<String> requiredPaths,
  ) {
    if (code != 0 || !_success || _error || results.isEmpty) return false;
    final paths = results.map((r) => r['path']).toSet();
    return paths.containsAll(requiredPaths) &&
        results.every((r) => r['status'] == 'passed') &&
        demos.every((r) => r['status'] == 'violation');
  }
}
