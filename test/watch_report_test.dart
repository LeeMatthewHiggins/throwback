import 'package:test/test.dart';
import 'package:throwback/src/watch_report.dart';

void main() {
  const pass = {
    'status': 'passed',
    'cases': 2,
    'checks': 2,
    'exhausted': true,
    'violations': 0,
    'failures': <Object?>[],
    'missingCoverage': <String>[],
  };

  test('each contradiction independently rules out a strict pass', () {
    for (final change in [
      {'cases': -1},
      {'cases': 0},
      {'cases': 2.0},
      {'cases': 3, 'checks': 3},
      {'maxCases': 1},
      {'checks': 1},
      {'checks': '2'},
      {'exhausted': false},
      {'violations': 1},
      {
        'failures': [
          {'category': 'stale-error'},
        ],
      },
      {
        'missingCoverage': ['late-reply'],
      },
    ]) {
      expect(
        consistentExploration({...pass, ...change}, maxCases: 2, strict: true),
        isFalse,
        reason: '$change',
      );
    }
    for (final field in pass.keys) {
      expect(
        consistentExploration(
          {...pass}..remove(field),
          maxCases: 2,
          strict: true,
        ),
        isFalse,
        reason: 'Missing $field',
      );
    }
  });

  test('a direct violation can precede checks, coverage and exhaustion', () {
    expect(
      consistentExploration(
        {
          'status': 'violation',
          'cases': 1,
          'checks': 0,
          'exhausted': false,
          'violations': 1,
          'failures': [
            {'category': 'stale-error'},
          ],
          'missingCoverage': ['late-reply'],
        },
        maxCases: 2,
        strict: true,
      ),
      isTrue,
    );
  });

  test('non-strict exploration can pass without checks', () {
    expect(
      consistentExploration({...pass, 'checks': 0}, maxCases: 2, strict: false),
      isTrue,
    );
  });

  const one = {'path': 'one.json', 'status': 'passed'};
  const two = {'path': 'two.json', 'status': 'passed'};
  bool matches(List<Object?> rows, {String status = 'passed', int cases = 2}) =>
      consistentRegressions(
        {'status': status, 'cases': cases, 'results': rows},
        {'one.json', 'two.json'},
      );

  test('a check needs one passing result for each saved path to pass', () {
    expect(matches([two, one]), isTrue);
    expect(matches([one, two], cases: 1), isFalse);
    expect(matches([one], cases: 1), isFalse);
    expect(matches([one, two, one]), isFalse);
    expect(matches([one, two, null]), isFalse);
    for (final row in [
      one,
      {'path': 'two.json'},
      {...two, 'path': 2},
      {...two, 'path': 'other.json'},
      {...two, 'cases': 0},
      {...two, 'status': 'unknown'},
      {...two, 'status': 'inconclusive'},
    ]) {
      expect(matches([one, row]), isFalse, reason: '$row');
    }
  });

  test('regression status follows violation then inconclusive precedence', () {
    final incomplete = {...one, 'status': 'inconclusive'};
    final failed = {...two, 'status': 'violation'};
    expect(matches([incomplete, failed], status: 'violation'), isTrue);
    expect(matches([incomplete, two], status: 'inconclusive'), isTrue);
    expect(matches([one, two], status: 'violation'), isFalse);
  });
}
