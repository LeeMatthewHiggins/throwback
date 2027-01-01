import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'child.dart';
import 'commands/throwback_command.dart';

typedef _Verify =
    Future<Report> Function(
      Stream<ProcessSignal>?,
      Stopwatch,
      void Function(String),
    );
typedef _Stamp = (FileSystemEntityType, DateTime, DateTime, int);

_Stamp _stamp(String path) {
  final info = FileStat.statSync(path);
  return (info.type, info.changed, info.modified, info.size);
}

// Recursive Directory.watch is unavailable on Linux. Poll metadata instead,
// skipping generated artifacts so writing a failure never retriggers a run.
Iterable<String> _sources(Directory root) sync* {
  for (final entry in root.listSync(followLinks: false)) {
    if (entry is Directory) {
      final name = p.basename(entry.path);
      if (name.startsWith('.') || name == 'build' || name == 'node_modules') {
        continue;
      }
      yield* _sources(entry);
    } else if (p.extension(entry.path) == '.dart' ||
        p.isWithin('test/regressions', entry.path)) {
      yield p.relative(entry.path);
    }
  }
}

Map<String, _Stamp> _snapshot() {
  final files = {'pubspec.yaml', 'pubspec.lock'};
  try {
    files.addAll(_sources(Directory.current));
    return {for (final path in files) path: _stamp(path)};
  } on FileSystemException {
    // A rename during the scan must invalidate the current result.
    return {};
  }
}

bool _same(Map<String, _Stamp> a, Map<String, _Stamp> b) =>
    a.length == b.length && a.keys.every((key) => a[key] == b[key]);

/// A new edit invalidates all pending output, even during process startup
/// or the grace period while an obsolete registration is shutting down.
final class WatchLoop {
  WatchLoop(this.files);

  final Iterable<String> Function() files;
  final _queue = StreamController<int>();
  final _cancel = StreamController<ProcessSignal>.broadcast(sync: true);
  final _elapsed = Stopwatch();
  int _revision = 0;
  ProcessSignal? _interrupted;
  Timer? _debounce;
  late Map<String, _Stamp> _previous;
  late Map<String, _Stamp> _priority;

  Map<String, _Stamp> _traces() => {
    for (final path in files()) path: _stamp(path),
  };

  void _edit() {
    final current = _snapshot();
    final traces = _traces();
    if (_same(current, _previous) && _same(traces, _priority)) return;
    _previous = current;
    _priority = traces;
    _revision++;
    _elapsed.reset();
    _cancel.add(ProcessSignal.sigterm);
    if (_debounce == null) stdout.writeln('Watch · changed · pending');
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 200), () {
      _debounce = null;
      _queue.add(_revision);
    });
  }

  void _stop(ProcessSignal signal) {
    _interrupted ??= signal;
    _cancel.add(signal);
    _queue.add(_revision);
  }

  Future<Report> once(_Verify verify) async {
    final initial = _snapshot();
    final traces = _traces();
    final result = await verify(null, Stopwatch()..start(), (_) {});
    if (initial.isEmpty ||
        !_same(initial, _snapshot()) ||
        !_same(traces, _traces())) {
      return {
        'status': 'inconclusive',
        'message': 'Project changed or could not be scanned. Repeat the run.',
      };
    }
    return result;
  }

  Future<Never> run(_Verify verify, void Function(Report) remember) async {
    _previous = _snapshot();
    _priority = _traces();
    final poll = Timer.periodic(
      const Duration(milliseconds: 150),
      (_) => _edit(),
    );
    final listeners = [
      ProcessSignal.sigint.watch().listen(_stop),
      if (!Platform.isWindows) ProcessSignal.sigterm.watch().listen(_stop),
    ];
    _elapsed.start();
    _queue.add(_revision);
    try {
      await for (final revision in _queue.stream) {
        if (_interrupted case final signal?) throw Interrupted(signal);
        if (revision != _revision) continue;
        bool current() {
          _edit();
          return revision == _revision && _interrupted == null;
        }

        void notify(String message) {
          if (!current()) throw Interrupted(ProcessSignal.sigterm);
          stdout.writeln('Watch · $message');
        }

        try {
          if (_previous.isEmpty) {
            stdout.writeln('Watch · inconclusive · unable to scan the project');
            continue;
          }
          notify('running');
          final result = await verify(_cancel.stream, _elapsed, notify);
          if (!current()) continue;
          remember(result);
          _priority = {
            for (final path in files()) path: _priority[path] ?? _stamp(path),
          };
          stdout.writeln("Watch · ${result['status']} · ${result['message']}");
        } on Interrupted {
          // Wait for the debounced edit or the signal queued by _stop.
        }
      }
      throw StateError('Watch queue closed');
    } finally {
      poll.cancel();
      _debounce?.cancel();
      for (final listener in listeners) {
        await listener.cancel();
      }
      await _queue.close();
      await _cancel.close();
    }
  }
}
