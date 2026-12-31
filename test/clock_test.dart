import 'dart:async';
import 'dart:io';

import 'package:test/test.dart';
import 'package:throwback/clock.dart';
import 'package:throwback/throwback.dart';

import '../examples/debounce.dart' show debounceScenario;

Future<ReplayResult> _simulate(
  void Function(VirtualClock clock) play, {
  int limit = 1000,
}) {
  final scenario = Scenario(
    id: 'clock',
    invariant: 'timer-order',
    run: (run) => withVirtualClock(run, play, maxCallbacks: limit),
  );
  return replay(scenario, scenario.trace([]));
}

void main() {
  const ms = Duration(milliseconds: 1);

  test('deadlines are inclusive and ties respect registration order', () async {
    final events = <String>[];
    final result = await _simulate((clock) {
      void log(String id) => events.add('$id@${clock.elapsed.inMilliseconds}');
      clock.schedule(ms * 2, () => log('last'));
      clock.schedule(ms, () {
        log('a');
        clock.schedule(Duration.zero, () => log('c'));
      });
      clock.schedule(ms, () => log('b'));
      clock.advance(Duration.zero);
      expect(events, isEmpty);
      clock.advance(ms);
      expect(events, ['a@1', 'b@1', 'c@1']);
      clock.advance(ms * 4);
      expect(clock.elapsed, ms * 5);
    });
    expect(result.status, Status.passed, reason: result.message);
    expect(events.last, 'last@2');
  });

  test('cancellation is idempotent and can stop another due timer', () async {
    var count = 0;
    final result = await _simulate((clock) {
      late void Function() cancel;
      final done = clock.schedule(ms, () {
        count++;
        cancel();
      });
      cancel = clock.schedule(ms, () => count++);
      clock.advance(ms);
      done();
      cancel();
    }, limit: 1);
    expect(result.status, Status.passed, reason: result.message);
    expect(count, 1);
  });

  test('the budget covers zero-delay cascades and all advances', () async {
    var count = 0;
    final result = await _simulate((clock) {
      void again() {
        count++;
        clock.schedule(Duration.zero, again);
      }

      clock.schedule(ms, () => count++);
      clock.advance(ms);
      clock.schedule(ms, again);
      clock.advance(ms);
    }, limit: 3);
    expect(result.status, Status.inconclusive);
    expect(result.message, contains('limit'));
    expect(count, 3);
  });

  test('unfinished, backward and recursive advances cannot pass', () async {
    for (final play in <void Function(VirtualClock)>[
      (clock) => clock.schedule(ms, () {}),
      (clock) => clock.schedule(-ms, () {}),
      (clock) => clock.advance(-ms),
      (clock) {
        clock.schedule(ms, () => clock.advance(ms));
        clock.advance(ms);
      },
    ]) {
      expect((await _simulate(play)).status, Status.inconclusive);
    }
  });

  test('callbacks cannot escape into asynchronous work', () async {
    for (final action in <FutureOr<void> Function()>[
      () async {},
      () => Timer(ms, () => fail('real timer')),
      () => Timer.periodic(ms, (_) => fail('periodic timer')),
      () => scheduleMicrotask(() => fail('external microtask')),
    ]) {
      final result = await _simulate((clock) {
        clock.schedule(ms, action);
        clock.advance(ms);
      });
      expect(result.status, Status.inconclusive);
      expect(result.message, contains('Unsupported'));
    }
  });

  test(
    'the stale retry shrinks and the same trace passes with a guard',
    () async {
      final broken = debounceScenario(guarded: false);
      final failure = (await explore(broken)).violations.single;
      expect(failure.category, 'stale-retry');
      expect(failure.trace.steps, hasLength(6));
      final reduction = await shrink(broken, failure);
      final trace = Trace.decode(
        File('examples/debounce.json').readAsStringSync(),
      );
      expect(reduction.best.trace.toJson(), trace.toJson());
      final reproduced = await replay(broken, trace);
      expect(reproduced.sameFailure(failure), isTrue);
      expect(reproduced.actual, 'dar');
      expect(reproduced.expected, 'dart');
      expect(reproduced.step, 4);
      final guarded = debounceScenario(guarded: true);
      expect((await replay(guarded, trace)).status, Status.passed);
      expect((await explore(guarded)).outcome, Outcome.passed);
    },
  );
}
