import '../../throwback.dart';
import '../files.dart';
import '../replay_worker.dart';
import 'throwback_command.dart';

abstract base class TraceCommand extends ThrowbackCommand {
  TraceCommand(super.scenarios);

  Future<Report> replayFile(String path, {String? reviewedDigest}) async {
    final trace = loadTrace(path);
    if (reviewedDigest != null && trace.digest != reviewedDigest) {
      return {
        'status': 'inconclusive',
        'path': path,
        'message': 'The input differs from the reviewed trace.',
      };
    }
    final result = await replay(
      lookup(trace.scenario),
      trace,
      timeout: timeout,
    );
    return {
      ...result.toJson(),
      'cases': 1,
      'path': path,
      'traceDigest': trace.digest,
      'timeoutMs': timeout.inMilliseconds,
      'message':
          '${trace.scenario} · ${result.category ?? result.message}'
          '${result.step == null ? "" : " at step ${result.step}"}',
      if (result.status == Status.violation)
        'command': replayCommand(path, timeout),
    };
  }
}

final class ReplayCommand extends TraceCommand {
  ReplayCommand(super.scenarios);

  @override
  String get name => 'replay';

  @override
  String get description =>
      'Replay a concrete trace against its registered scenario.';

  @override
  String get argumentsUsage => '<trace.json>';

  @override
  Future<Report> execute() => replayFile(argResults!.rest.single);
}
