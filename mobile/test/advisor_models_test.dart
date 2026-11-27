import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/features/advisor/advisor_models.dart';
import 'package:moebios_mobile/features/advisor/advisor_section.dart';

import 'support.dart';

Advisories _load(String name) => Advisories.fromJson(fixture(name));

void main() {
  test('everything fine: level ok, one card per inverter plus the sun', () {
    final advisories = _load('advisories_ok.json');
    expect(advisories.status, 'ok');
    expect(advisories.hasContent, isTrue);
    expect(advisories.summary.level, AdvisoryLevel.ok);
    expect(advisories.summary.title, 'Tudo certo');
    expect(
      advisories.summary.text,
      'Rede presente. Inversor A com bateria em 77%; '
      'Inversor B com bateria em 100%.',
    );
    expect(advisories.summary.inverterId, isNull);
    expect(advisories.inverters.map((i) => i.name), [
      'Inversor A',
      'Inversor B',
    ]);
    final a = advisories.forInverter(1)!;
    expect(a.grid, 'present');
    expect(a.outage, isNull);
    expect(a.cards.map((c) => c.code), ['high_load', 'low_sun_tomorrow']);
    expect(a.cards.first.severity, AdvisorySeverity.info);
    expect(advisories.forInverter(2)!.cards.first.code, 'all_ok');
  });

  test('a plant without battery inverter has nothing to show', () {
    final none = _load('advisories_none.json');
    expect(none.status, 'no_inverters');
    expect(none.hasContent, isFalse);
    expect(none.inverters, isEmpty);

    final unavailable = Advisories.fromJson({
      'status': 'unavailable',
      'message': 'Não foi possível montar os avisos agora.',
    });
    expect(unavailable.hasContent, isFalse);
    expect(unavailable.summary.level, AdvisoryLevel.ok);

    expect(Advisories.fromJson(const {}).hasContent, isFalse);
  });

  test('a real outage: since when, goals to reduce, generator advice', () {
    final advisories = _load('advisories_outage.json');
    expect(advisories.summary.level, AdvisoryLevel.urgent);
    expect(advisories.summary.inverterId, 2);

    final b = advisories.forInverter(2)!;
    expect(b.grid, 'absent');
    expect(b.gridSince, isNotNull);
    expect(b.outage!.startedLabel, '14:22');
    expect(b.outage!.elapsedLabel, 'há 5 h 59 min');
    expect(b.outage!.reduce.map((g) => g.goal), ['sunrise', 'double']);
    expect(b.outage!.reduce.first.targetW, 170);
    expect(b.outage!.reduce.first.untilLabel, '05:31 da madrugada');
    expect(b.outage!.reduce.last.targetW, 1520);
    expect(b.outage!.generator!.levelLabel, 'Recomendado');
    expect(b.outage!.generator!.minPowerW, 1500);
    expect(
      b.cards.map((c) => c.severity),
      containsAll([AdvisorySeverity.critical, AdvisorySeverity.warning]),
    );
  });

  test('unknown words fall back to the calm side', () {
    final advisories = Advisories.fromJson({
      'status': 'ok',
      'summary': {'level': 'whatever', 'title': 'x', 'text': ''},
      'inverters': [
        {
          'inverter_id': 5,
          'name': 'Z',
          'cards': [
            {'code': 'new_thing', 'severity': '???', 'title': 't', 'text': 'u'},
          ],
        },
      ],
    });
    expect(advisories.summary.level, AdvisoryLevel.ok);
    expect(
      advisories.inverters.single.cards.single.severity,
      AdvisorySeverity.info,
    );
    expect(advisories.inverters.single.grid, 'unknown');
  });

  group('which cards are listed', () {
    test('"Tudo certo" is the summary, not a card', () {
      final entries = advisoryEntries(_load('advisories_ok.json'));
      expect(entries.map((e) => e.card.code), isNot(contains('all_ok')));
      expect(entries.map((e) => '${e.inverter.inverterId}:${e.card.code}'), [
        '1:high_load',
        '1:low_sun_tomorrow',
        '2:low_sun_tomorrow',
      ]);
    });

    test('the card the summary repeats is not repeated', () {
      final advisories = _load('advisories_outage.json');
      final entries = advisoryEntries(advisories);
      expect(
        entries.where(
          (e) => e.inverter.inverterId == 2 && e.card.code == 'grid_down',
        ),
        isEmpty,
        reason: 'the summary already carries that sentence',
      );
      // The same card of the other inverter stays.
      expect(
        entries.where(
          (e) => e.inverter.inverterId == 1 && e.card.code == 'grid_down',
        ),
        hasLength(1),
      );
    });

    test('critical first, then warning, then info; server order kept', () {
      final entries = advisoryEntries(_load('advisories_outage.json'));
      final rank = {
        AdvisorySeverity.critical: 0,
        AdvisorySeverity.warning: 1,
        AdvisorySeverity.info: 2,
      };
      final ranks = entries.map((e) => rank[e.severity]!).toList();
      expect(ranks, [...ranks]..sort());
      expect(entries.first.card.code, 'generator');
      expect(entries.first.inverter.inverterId, 2);
    });

    test('how many are listed before "Ver mais"', () {
      final ok = advisoryEntries(_load('advisories_ok.json'));
      expect(advisoryVisibleCount(ok, AdvisoryLevel.ok), 1);

      final outage = advisoryEntries(_load('advisories_outage.json'));
      final important = outage
          .where((e) => e.severity != AdvisorySeverity.info)
          .length;
      expect(
        advisoryVisibleCount(outage, AdvisoryLevel.urgent),
        important,
        reason: 'warnings are never hidden',
      );

      final attention = advisoryEntries(_load('advisories_attention.json'));
      expect(advisoryVisibleCount(attention, AdvisoryLevel.attention), 3);
      expect(advisoryVisibleCount(const [], AdvisoryLevel.ok), 0);
    });
  });
}
