import 'dart:convert';

import 'package:crypto/crypto.dart';

/// A data-only action. Each scenario validates its own operations and arguments.
typedef Step = Map<String, Object?>;

const maxTraceBytes = 1024 * 1024;
const maxTraceSteps = 4096;
const _maxDepth = 16;

bool _identifier(Object? value) =>
    value is String && value.trim().isNotEmpty && value.length <= 256;

bool _isJsonScalar(Object? value) =>
    value == null ||
    value is bool ||
    value is String ||
    (value is num && value.isFinite);

Object? _freeze(Object? value, int depth) {
  if (depth > _maxDepth) throw const FormatException('Trace nesting too deep');
  if (value is Map<Object?, Object?>) {
    if (value.keys.any((key) => key is! String)) {
      throw const FormatException('Trace keys must be strings');
    }
    return Map<String, Object?>.unmodifiable({
      for (final entry in value.entries)
        entry.key as String: _freeze(entry.value, depth + 1),
    });
  }
  if (value is List<Object?>) {
    return List<Object?>.unmodifiable(
      value.map((item) => _freeze(item, depth + 1)),
    );
  }
  if (_isJsonScalar(value)) return value;
  throw const FormatException('Trace arguments must be finite JSON data');
}

List<Step> _copy(List<Object?> source) {
  if (source.length > maxTraceSteps) {
    throw const FormatException('Too many steps');
  }
  final steps = <Step>[];
  for (final (index, step) in source.indexed) {
    if (step is! Step || !_identifier(step['op'])) {
      throw FormatException('Step ${index + 1} needs an op');
    }
    try {
      steps.add(_freeze(step, 0)! as Step);
    } on FormatException catch (error) {
      throw FormatException('Step ${index + 1}: ${error.message}');
    }
  }
  return List.unmodifiable(steps);
}

Object? _canonical(Object? value) => switch (value) {
  final Map<String, Object?> map => {
    for (final key in map.keys.toList()..sort()) key: _canonical(map[key]),
  },
  final List<Object?> list => list.map(_canonical).toList(),
  _ => value,
};

/// A fixed sequence of inputs, independent of the generator and test result.
final class Trace {
  factory Trace({
    required String scenario,
    int scenarioVersion = 1,
    required String invariant,
    required List<Step> steps,
  }) => Trace._(scenario, scenarioVersion, invariant, steps);

  Trace._(
    this.scenario,
    this.scenarioVersion,
    this.invariant,
    List<Object?> source,
  ) : steps = _copy(source) {
    if (!_identifier(scenario) ||
        !_identifier(invariant) ||
        scenarioVersion < 1) {
      throw const FormatException('Invalid scenario, version or invariant');
    }
    if (utf8.encode(encode()).length > maxTraceBytes) {
      throw const FormatException('Trace exceeds 1 MiB');
    }
  }

  factory Trace.decode(String text) {
    if (text.length > maxTraceBytes ||
        utf8.encode(text).length > maxTraceBytes) {
      throw const FormatException('Trace exceeds 1 MiB');
    }
    final Object? data = jsonDecode(text);
    if (data
        case {
          'schemaVersion': 1,
          'scenario': final String id,
          'scenarioVersion': final int version,
          'invariant': final String invariant,
          'steps': final List<Object?> steps,
        }
        when data is Map<String, Object?> &&
            data.length == 5 &&
            data['schemaVersion'] is int) {
      return Trace._(id, version, invariant, steps);
    }
    throw const FormatException('Expected a complete Throwback v1 trace');
  }

  final String scenario;
  final int scenarioVersion;
  final String invariant;
  final List<Step> steps;

  /// SHA-256 of the UTF-8 trace JSON with recursively sorted object keys.
  /// Includes the rule and ordered inputs, independent of the replay outcome.
  late final String digest = sha256
      .convert(utf8.encode(jsonEncode(_canonical(toJson()))))
      .toString();

  Trace withSteps(List<Step> replacement) =>
      Trace._(scenario, scenarioVersion, invariant, replacement);

  Map<String, Object?> toJson() => {
    'schemaVersion': 1,
    'scenario': scenario,
    'scenarioVersion': scenarioVersion,
    'invariant': invariant,
    'steps': steps,
  };

  String encode() => jsonEncode(toJson());
}
