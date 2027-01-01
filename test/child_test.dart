import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:throwback/src/child.dart';
import 'package:throwback/src/replay_worker.dart';
import 'package:throwback/throwback.dart';

void main() {
  late ReplayResult failure;
  late String report;
  setUpAll(() async {
    final scenario = Scenario(
      id: 'search',
      invariant: 'latest-wins',
      run: (run) => run.violate('stale-error'),
    );
    failure = await replay(scenario, scenario.trace([]));
    report = jsonEncode({
      'schemaVersion': 1,
      ...failure.toJson(),
      'path': 'case.json',
      'traceDigest': failure.trace.digest,
      'cases': 1,
      'exitCode': 1,
    });
  });
  late Directory root;
  late BytesBuilder bytes;

  setUp(() {
    root = Directory('.dart_tool').createTempSync('child ');
    bytes = BytesBuilder();
  });
  tearDown(() => root.deleteSync());

  Future<int> run(
    String mode, {
    Duration? timeout,
    Stream<ProcessSignal>? cancellation,
  }) => runDartChild(
    ['test/fixtures/inherited_streams.dart', mode, root.path, report],
    output: bytes,
    timeout: timeout,
    cancellation: cancellation,
  ).timeout(const Duration(seconds: 6)); // Helper holds both pipes for 10s.

  String confirmation(int code) {
    final text = utf8.decode(bytes.takeBytes());
    expect(text, report);
    return classifyReplay(
      code,
      text,
      failure.failureIdentity,
      path: 'case.json',
      digest: failure.trace.digest,
    );
  }

  test('normal shutdown delivers the complete worker report', () async {
    final code = await run('control', timeout: const Duration(seconds: 5));
    expect(confirmation(code), 'confirmed');
  });

  test('a timeout rejects output without waiting for the helper', () async {
    final code = await run('hang', timeout: const Duration(seconds: 3));
    expect(confirmation(code), 'inconclusive');
  });

  test('a worker exit alone cannot confirm undrained output', () async {
    final code = await run('exit');
    expect(confirmation(code), 'inconclusive');
  });

  test('cancellation interrupts draining after the worker exits', () async {
    final signals = StreamController<ProcessSignal>();
    addTearDown(signals.close);
    final pending = run('exit', cancellation: signals.stream);
    final clock = Stopwatch()..start();
    while (bytes.isEmpty && clock.elapsed.inSeconds < 4) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(bytes.isNotEmpty, isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    signals.add(ProcessSignal.sigint);
    await expectLater(
      pending,
      throwsA(isA<Interrupted>().having((e) => e.exitCode, 'code', 130)),
    );
    expect(signals.hasListener, isFalse);
  });
}
