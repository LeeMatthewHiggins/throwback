import 'dart:io';

Future<void> main(List<String> args) async {
  final mode = args.first;
  if (mode == 'helper') {
    // Close both inherited pipes on test teardown, with a finite fallback.
    final clock = Stopwatch()..start();
    final root = Directory(args[1]);
    while (root.existsSync() && clock.elapsed.inSeconds < 10) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    return;
  }
  if (mode != 'control') {
    await Process.start(Platform.resolvedExecutable, [
      Platform.script.toFilePath(),
      'helper',
      args[1],
    ], mode: ProcessStartMode.inheritStdio);
  }
  stderr.writeln('diagnostic');
  await stderr.flush();
  stdout.write(args.last);
  await stdout.flush();
  if (mode == 'hang') await Future<void>.delayed(const Duration(seconds: 12));
  exit(1);
}
