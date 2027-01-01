import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

/// Stop the whole command, even when the interrupted child was confirming
/// just one of several failures.
final class Interrupted implements Exception {
  Interrupted(ProcessSignal signal) : exitCode = 128 + signal.signalNumber;

  final int exitCode;
}

/// Forward terminal and CI cancellation through the launcher and any fresh
/// replay, including signals arriving while Process.start is still pending.
Future<int> runDartChild(
  List<String> arguments, {
  BytesBuilder? output,
  Duration? timeout,
  Stream<ProcessSignal>? cancellation,
}) async {
  Process? started;
  ProcessSignal? interrupted;
  Timer? force;

  void stop(ProcessSignal signal) {
    interrupted ??= signal;
    final child = started;
    if (child == null) return;
    child.kill(signal);
    // The launcher gives watch time to stop a registration, which gives
    // the registration time to stop its own replay worker.
    final grace = Duration(
      seconds: output == null
          ? 3
          : timeout == null
          ? 2
          : 1,
    );
    force ??= Timer(grace, () => child.kill(ProcessSignal.sigkill));
  }

  final signals = [
    ProcessSignal.sigint,
    if (!Platform.isWindows) ProcessSignal.sigterm,
  ];
  final listeners = [
    if (cancellation != null)
      cancellation.listen(stop)
    else
      for (final signal in signals) signal.watch().listen(stop),
  ];
  try {
    final child = await Process.start(
      Platform.resolvedExecutable,
      arguments,
      mode: output == null
          ? ProcessStartMode.inheritStdio
          : ProcessStartMode.normal,
    );
    started = child;
    if (interrupted case final signal?) stop(signal);
    final code = await _wait(child, output, timeout);
    if (interrupted case final signal?) throw Interrupted(signal);
    return code < 0 ? 128 - code : code;
  } finally {
    force?.cancel();
    for (final listener in listeners) {
      await listener.cancel();
    }
  }
}

Future<int> _wait(
  Process child,
  BytesBuilder? output,
  Duration? timeout,
) async {
  if (output == null) return child.exitCode;
  final stream = child.stdout.forEach(output.add);
  final errors = child.stderr.drain<void>();
  final timer = timeout == null
      ? null
      : Timer(timeout, () => child.kill(ProcessSignal.sigkill));
  try {
    final code = await child.exitCode;
    await stream;
    await errors;
    return code;
  } finally {
    timer?.cancel();
  }
}
