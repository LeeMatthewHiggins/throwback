import 'dart:convert';

import 'package:test/test.dart';

import '../tool/widget_report.dart';

const _error = '../../examples/stale-search.json';
const _success = '../../examples/stale-success.json';

final _names = [
  for (final outcome in ['error', 'success'])
    for (final widget in ['guarded', 'buggy'])
      for (final order in ['BA', 'AB'])
        '$widget, order $order, A returns $outcome',
  'an empty search trace is inconclusive',
  'a completion without a request is inconclusive',
];

String _marker(int id, String name) {
  final outcome = name.split(' ').last;
  final broken = name.startsWith('buggy');
  final replay = {
    'schemaVersion': 1,
    'scenario': 'search.latest-result',
    'scenarioVersion': 1,
    'invariant': 'latest-success-remains-visible',
    'checks': 2,
    'path': outcome == 'error' ? _error : _success,
    'status': broken ? 'violation' : 'passed',
    if (broken) 'category': 'stale-$outcome',
    if (broken) 'expectedCategory': 'stale-$outcome',
  };
  return jsonEncode({
    'type': 'print',
    'testID': id,
    'messageType': 'print',
    'message': 'throwback:${jsonEncode(replay)}',
  });
}

List<String> _stream(Iterable<String> names, {String? skip}) => [
  '{"type":"start"}',
  '{"type":"suite","suite":{"id":0}}',
  '{"type":"allSuites","count":1}',
  for (final (id, name) in names.indexed) ...[
    '{"type":"testStart","test":{"id":$id,"suiteID":0,"name":"$name"}}',
    if (name.contains('order BA') && name != skip) _marker(id, name),
    '{"type":"testDone","testID":$id,"result":"success",'
        '"skipped":${name == skip},"hidden":false}',
  ],
  '{"type":"done","success":true}',
];

void main() {
  test('all ten controls pass in any order and only guarded replays count', () {
    final report = widgetReport(_stream(_names.reversed), 0);
    expect(report['exitCode'], 0);
    expect(report['cases'], 2);
    expect(report['demonstrations'], hasLength(2));
    expect(report['verifiedWidgetTests'], unorderedEquals(_names));
  });

  test('missing, skipped or duplicate controls are inconclusive', () {
    for (final name in _names) {
      for (final lines in [
        _stream(_names.where((n) => n != name)),
        _stream(_names, skip: name),
        _stream([..._names, name]),
      ]) {
        expect(widgetReport(lines, 0)['exitCode'], 2, reason: name);
      }
    }
  });

  test('both guarded and demo replays must exercise the search rule', () {
    final lines = _stream(_names);
    for (final (index, line) in lines.indexed) {
      if (!line.contains('throwback:')) continue;
      final changed = [...lines]
        ..[index] = line.replaceFirst('search.latest-result', 'other');
      expect(widgetReport(changed, 0)['exitCode'], 2);
    }
  });

  test('both demos must report the correct saved path and category', () {
    final lines = _stream(_names);
    final demo = lines.indexWhere((line) => line.contains('stale-error'));
    for (final changed in [
      [...lines]..removeAt(demo),
      [...lines]..[demo] = lines[demo].replaceAll(_error, _success),
      [...lines]
        ..[demo] = lines[demo].replaceAll('stale-error', 'stale-success'),
    ]) {
      expect(widgetReport(changed, 0)['exitCode'], 2);
    }
  });
}
