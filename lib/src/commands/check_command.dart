import '../files.dart';
import 'replay_command.dart';
import 'throwback_command.dart';

final class CheckCommand extends TraceCommand {
  CheckCommand(super.scenarios);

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
    final rows = <Report>[];
    for (final path in files) {
      final row = await replayFile(path);
      rows.add({...row, 'path': path});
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
