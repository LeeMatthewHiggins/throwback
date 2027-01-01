import 'commands/throwback_command.dart';

bool _matchesCount(Map<Object?, Object?> report, String field, int count) =>
    !report.containsKey(field) ||
    (report[field] is int && report[field] == count);

/// Check the evidence behind a pass or sample. A violation can stop a
/// campaign before it reaches every check or required event.
bool consistentExploration(
  Report result, {
  required int maxCases,
  required bool strict,
}) {
  final cases = result['cases'];
  if (cases is! int || cases <= 0 || cases > maxCases) return false;
  if (result['status'] == 'violation') return true;
  if (!_matchesCount(result, 'maxCases', maxCases)) return false;
  return _consistentChecks(result, minimum: strict ? cases : 0);
}

bool _consistentChecks(Report result, {required int minimum}) {
  if (result case {
    'status': 'passed' || 'sampled',
    'checks': final int checks,
    'violations': final int violations,
    'failures': [],
    'missingCoverage': [],
    'exhausted': final bool exhausted,
  }) {
    return checks >= minimum &&
        violations == 0 &&
        exhausted == (result['status'] == 'passed');
  }
  return false;
}

/// Each file must have exactly one result, with the same verdict precedence
/// as the check command.
bool consistentRegressions(Report result, Set<String> files) {
  if (result case {
    'status': final String status,
    'results': final List<Object?> rows,
    'cases': final int cases,
  } when cases > 0 && rows.length == cases && files.length == cases) {
    return _regressionStatus(rows, files) == status;
  }
  return false;
}

String? _regressionStatus(List<Object?> rows, Set<String> files) {
  const priority = ['violation', 'inconclusive', 'passed'];
  final remaining = files.toSet();
  final statuses = <String>{};
  for (final row in rows) {
    if (row case {'path': final String path, 'status': final String status}
        when remaining.remove(path) &&
            priority.contains(status) &&
            _matchesCount(row, 'cases', 1)) {
      statuses.add(status);
    } else {
      return null;
    }
  }
  return priority.firstWhere(statuses.contains);
}
