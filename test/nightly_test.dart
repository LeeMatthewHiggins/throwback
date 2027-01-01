import 'dart:convert';

import 'package:test/test.dart';
import 'package:throwback/throwback.dart';

import '../tool/nightly.dart';

void main() {
  test('the registered runner completes the matrix', () async {
    final campaign = await explore(nightlyScenario(), maxCases: 1920);
    expect(campaign.outcome, Outcome.passed);
    expect(campaign.results, hasLength(1920));
    expect(campaign.checks, 5760);
  });

  test('repeating two cases cannot pass with identical totals', () async {
    final scenario = nightlyScenario(
      cases: () => [
        ...List.filled(960, nightlyCases().first),
        ...List.filled(960, nightlyCases().last),
      ],
    );
    final campaign = await explore(scenario, maxCases: 1920);
    expect(campaign.results, hasLength(1920));
    expect(campaign.checks, 5760);
    expect(campaign.outcome, Outcome.inconclusive);
    expect(campaign.reason, 'Completed cases failed verification');
  });

  test('a different search query cannot replace an expected history', () async {
    final cases = nightlyCases().toList();
    cases.first[0] = {...cases.first.first, 'query': 'different'};
    final campaign = await explore(
      nightlyScenario(cases: () => cases),
      maxCases: 1920,
    );
    expect(campaign.results, hasLength(1920));
    expect(campaign.checks, 5760);
    expect(campaign.outcome, Outcome.inconclusive);
  });

  test('an exhausted subset fails and a budget stop remains sampled', () async {
    final scenario = nightlyScenario(cases: () => nightlyCases().take(2));
    expect((await explore(scenario)).outcome, Outcome.inconclusive);
    expect((await explore(scenario, maxCases: 1)).exhausted, isFalse);
  });

  test('five searches cover 120 orders and 16 stale outcomes each', () {
    final orders = <String, Set<String>>{};
    for (final steps in nightlyCases()) {
      final order = jsonEncode(steps.skip(5).map((s) => s['id']).toList());
      final outcomes = steps.skip(5).map((s) => s['outcome']).toList();
      expect((orders[order] ??= {}).add(jsonEncode(outcomes)), isTrue);
      expect(
        steps.singleWhere(
          (s) => s['id'] == 'darts' && s['op'] == 'complete',
        )['outcome'],
        'success',
      );
    }
    expect(orders, hasLength(120));
    expect(orders.values, everyElement(hasLength(16)));
  });
}
