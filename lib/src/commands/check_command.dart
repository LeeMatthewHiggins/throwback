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
      'message': first == null
          ? '${countLabel(rows.length, 'regression')} passed'
          : '${first['path']} · ${first['message']}',
      if (first?['command'] != null) 'command': first!['command'],
    };
  }
}
