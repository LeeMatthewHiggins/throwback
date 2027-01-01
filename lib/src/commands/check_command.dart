import 'package:path/path.dart' as p;

import '../files.dart';
import 'replay_command.dart';
import 'throwback_command.dart';

final class CheckCommand extends TraceCommand {
  CheckCommand(super.scenarios, this._reviewed);

  final Map<String, String>? _reviewed;

  String _portable(String path) => p.posix.joinAll(p.split(path));

  @override
  String get name => 'check';

  @override
  String get description => 'Replay saved JSON traces in test/regressions/.';

  @override
  String get argumentsUsage => '';

  @override
  bool get takesArguments => false;

  @override
  Future<Report> execute() async {
    final files = regressionFiles();
    if (files.isEmpty) {
      return {
        'status': 'inconclusive',
        'cases': 0,
        'message': 'No regression traces in test/regressions/',
      };
    }
    final reviewed = _reviewed;
    if (reviewed != null &&
        (files.length != reviewed.length ||
            !files.map(_portable).every(reviewed.containsKey))) {
      return {
        'status': 'inconclusive',
        'cases': 0,
        'message': 'Expected exactly the reviewed files in test/regressions/.',
      };
    }
    final rows = <Report>[];
    for (final path in files) {
      rows.add(
        await replayFile(path, reviewedDigest: reviewed?[_portable(path)]),
      );
    }
    final first =
        rows.where((r) => r['status'] == 'violation').firstOrNull ??
        rows.where((r) => r['status'] == 'inconclusive').firstOrNull;
    return {
      'status': first?['status'] ?? 'passed',
      'cases': rows.length,
      'results': rows,
      'message': _summary(rows, first),
      if (first?['command'] != null) 'command': first!['command'],
    };
  }

  String _summary(List<Report> rows, Report? first) {
    final total = countLabel(rows.length, 'regression');
    if (first == null) return '$total passed';
    if (globalResults!.flag('json')) {
      return "${first['path']} · ${first['message']}";
    }
    final problems = rows.where((row) => row['status'] != 'passed').toList();
    final failed = problems.where((row) => row['status'] == 'violation').length;
    return [
      '$total · $failed failed · ${problems.length - failed} inconclusive',
      for (final row in problems)
        "  ${row['path']} · ${row['status']} · ${_detail(row)}",
    ].join('\n');
  }

  String _detail(Report row) {
    // A reviewed input mismatch is reported before running the scenario.
    if (!row.containsKey('traceDigest')) {
      return 'input differs from the reviewed trace';
    }
    // A scenario can include private inputs in its invalid-history reason.
    final reason = row['category'] ?? 'replay stopped';
    final step = row['step'];
    return step == null ? '$reason before step 1' : '$reason at step $step';
  }
}
