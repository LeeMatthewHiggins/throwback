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
  final interruptedDrain = Completer<void>();

  void stop(ProcessSignal signal) {
    interrupted ??= signal;
    final child = started;
    if (child == null) return;
    if (!interruptedDrain.isCompleted) interruptedDrain.complete();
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
    final code = await _wait(child, output, timeout, interruptedDrain);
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
  Completer<void> interruptedDrain,
) async {
  if (output == null) return child.exitCode;
  final pipes = [child.stdout.listen(output.add), child.stderr.listen(null)];
  final drained = Future.wait([
    for (final pipe in pipes) pipe.asFuture<void>(),
  ]).then((_) => true, onError: (Object _) => false);
  final timer = timeout == null
      ? null
      : Timer(timeout, () {
          if (!interruptedDrain.isCompleted) interruptedDrain.complete();
          child.kill(ProcessSignal.sigkill);
        });
  try {
    final code = await child.exitCode;
    // A helper can inherit either pipe and keep it open after the worker
    // exits. Allow buffered bytes to arrive, but never trust a partial report.
    final complete = await Future.any([
      drained,
      interruptedDrain.future.then((_) => false),
    ]).timeout(const Duration(seconds: 1), onTimeout: () => false);
    if (interruptedDrain.isCompleted) {
      return -ProcessSignal.sigkill.signalNumber;
    }
    return complete ? code : 2;
  } finally {
    timer?.cancel();
    await Future.wait([for (final pipe in pipes) pipe.cancel()]);
  }
}
