import 'dart:convert';

import 'package:throwback/throwback.dart';

const _entry = {
  'fingerprint': 'example',
  'kind': 'dead-code',
  'package': 'sample',
  'file': 'lib/sample.dart',
  'symbol': 'unused',
  'message': 'Unused symbol',
};

Iterable<List<Step>> _cases() sync* {
  for (final field in _entry.keys) {
    for (final value in const [
      7,
      2.4,
      true,
      <Object?>[],
      <String, Object?>{},
    ]) {
      yield [
        {'op': 'check-valid'},
        {'op': 'replace', 'field': field, 'value': value},
        {'op': 'check-valid'},
      ];
    }
  }
}

String _document(Map<String, Object?> entry) => jsonEncode({
  'version': 1,
  'findings': [entry],
});

/// The adapter classifies Dallow's response. Unexpected exceptions still
/// escape to Throwback, which reports an inconclusive case.
Scenario baselineScenario(String Function(String) parse) => Scenario(
  id: 'baseline-schema',
  invariant: 'malformed-data-raises-gate-exception',
  cases: _cases,
  requireCheck: true,
  run: (run) {
    for (final step in run.steps) {
      switch (step) {
        case {'op': 'check-valid'}:
          if (parse(_document(_entry)) != 'accepted') {
            run.invalid('The unmodified baseline must parse');
          }
        case {
          'op': 'replace',
          'field': final String field,
          'value': final value,
        }:
          if (!_entry.containsKey(field) || value is String || value == null) {
            run.invalid('Expected a non-string value in a known field');
          }
          final actual = parse(_document({..._entry, field: value}));
          run.check(
            actual == 'GateException',
            'unexpected-parser-result',
            expected: 'GateException',
            actual: actual,
          );
        default:
          run.invalid('Unknown baseline action');
      }
    }
  },
);
