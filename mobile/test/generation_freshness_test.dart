import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/features/advisor/advisor_models.dart';
import 'package:moebios_mobile/features/advisor/advisor_section.dart';
import 'package:moebios_mobile/features/generation/generation_freshness.dart';

import 'support.dart';

Map<String, dynamic> _device(String state) =>
    ((fixture('growatt_dashboard_$state.json')['generation_devices'] as List)
            .first
        as Map<String, dynamic>);

// The sample of the base fixture: 2026-11-26T20:46:48Z, 17:46 in Brasília.
final _captured = DateTime.utc(2026, 11, 26, 20, 46, 48);

void main() {
  setUpAll(initPtBr);

  group('the block of the server', () {
    test('live: the sentence, the number and what the numbers are', () {
      final f = GenerationFreshness.of(_device('live'));
      expect(f.fromServer, isTrue);
      expect(f.state, GenerationState.live);
      expect(f.isLive, isTrue);
      expect(f.headline, 'As placas estão gerando 4.428 W.');
      expect(f.detail, 'Hoje já geraram 18,6 kWh.');
      expect(f.highlight!.text, '4.428 W');
      expect(f.highlight!.label, 'agora');
      expect(f.valuesLabel, 'agora');
      expect(f.lastReadingLabel, '26/11 às 17:46');
      expect(f.ageSeconds, 72);
      expect(f.delayed, isFalse);
      expect(f.advice, isNull);
      expect(f.lastReadingAt!.toUtc(), _captured);
    });

    test('night: the energy of the day, the numbers of the last reading', () {
      final f = GenerationFreshness.of(_device('night'));
      expect(f.state, GenerationState.night);
      expect(f.isLive, isFalse);
      expect(f.isStale, isFalse);
      expect(f.headline, 'É noite: as placas não geram agora.');
      expect(f.highlight!.text, '18,6 kWh');
      expect(f.highlight!.label, 'hoje');
      expect(f.valuesLabel, 'na última leitura (26/11)');
      expect(f.advice, isNull);
    });

    test('stale: what happened, what to do, never "agora" or "hoje"', () {
      final f = GenerationFreshness.of(_device('stale'));
      expect(f.state, GenerationState.stale);
      expect(f.isStale, isTrue);
      expect(f.headline, 'Sem leitura há 3 dias');
      expect(f.detail, 'A última chegou em 26/11 às 17:46.');
      expect(f.advice, contains('Confira se ele está ligado e com internet'));
      expect(f.highlight!.label, 'geradas em 26/11, até a última leitura');
      expect(f.daysWithoutReading, 3);
      expect(f.valuesLabel, 'na última leitura (26/11)');
    });

    test('a block that makes no sense is not used', () {
      for (final junk in <Object?>[
        null,
        'live',
        42,
        <String, dynamic>{},
        {'state': 'whatever', 'headline': 'x'},
        {'state': 'live'},
        {'state': 'live', 'headline': '   '},
      ]) {
        expect(GenerationFreshness.tryParse(junk), isNull, reason: '$junk');
      }
    });

    test('a highlight without a number or a unit is dropped', () {
      final base = {'state': 'live', 'headline': 'x'};
      for (final highlight in <Object?>[
        null,
        'x',
        {'unit': 'W'},
        {'value': 'abc', 'unit': 'W'},
        {'value': 1, 'unit': ''},
      ]) {
        expect(
          GenerationFreshness.tryParse({...base, 'highlight': highlight})!
              .highlight,
          isNull,
          reason: '$highlight',
        );
      }
    });

    test('the quiet plants are the ones where nothing is generating', () {
      Map<String, dynamic> dash(String state) => {
        'inverters': const [],
        'generation_devices': [_device(state)],
      };
      expect(isGenerationOnly(dash('live')), isTrue);
      expect(isGenerationQuiet(dash('live')), isFalse);
      expect(isGenerationQuiet(dash('night')), isTrue);
      expect(isGenerationQuiet(dash('stale')), isTrue);
      // Without the block the phone cannot say: not quiet.
      expect(
        isGenerationQuiet({
          'inverters': const [],
          'generation_devices': [
            {'id': 1, 'latest_energy': {}},
          ],
        }),
        isFalse,
      );
      // A plant with an inverter with battery is never "only generation".
      expect(
        isGenerationOnly({
          'inverters': [
            {'id': 1},
          ],
          'generation_devices': [_device('stale')],
        }),
        isFalse,
      );
      expect(
        isGenerationOnly({'inverters': [], 'generation_devices': []}),
        isFalse,
      );
    });
  });

  group('without the block (the reserve)', () {
    Map<String, dynamic> old() =>
        ((fixture('growatt_dashboard.json')['generation_devices'] as List).first
            as Map<String, dynamic>);

    test('a recent local sample is live', () {
      final f = GenerationFreshness.of(
        old(),
        now: _captured.add(const Duration(seconds: 30)),
      );
      expect(f.fromServer, isFalse);
      expect(f.state, GenerationState.live);
      expect(f.headline, 'As placas estão gerando 143 W.');
      expect(f.highlight!.text, '143 W');
      expect(f.valuesLabel, 'agora');
      expect(f.lastReadingLabel, '26/11 às 17:46');
    });

    test('an old one is stale, with the date and no advice it cannot know', () {
      final f = GenerationFreshness.of(
        old(),
        now: _captured.add(const Duration(minutes: 40)),
      );
      expect(f.fromServer, isFalse);
      expect(f.state, GenerationState.stale);
      expect(f.headline, 'Sem leitura recente');
      expect(f.detail, 'A última chegou em 26/11 às 17:46.');
      expect(f.advice, isNull);
      expect(f.valuesLabel, 'na última leitura (26/11)');
      expect(f.highlight!.text, '18,6 kWh');
      for (final text in [f.headline, f.detail!, f.highlight!.label]) {
        expect(text, isNot(matches(RegExp(r'\b(agora|hoje)\b'))));
      }
    });

    test('a portal sample needs the portal to say it is online', () {
      final device = old();
      final energy = Map<String, dynamic>.from(device['latest_energy'] as Map)
        ..['sample_source'] = 'shineserver'
        ..['device_updated_at'] = '2026-11-26T20:40:00+00:00'
        ..['portal_status'] = '1';
      final now = DateTime.utc(2026, 11, 26, 20, 50);
      expect(
        GenerationFreshness.of({
          ...device,
          'latest_energy': energy,
        }, now: now).state,
        GenerationState.live,
      );
      energy['portal_status'] = '-1';
      expect(
        GenerationFreshness.of({
          ...device,
          'latest_energy': energy,
        }, now: now).state,
        GenerationState.stale,
      );
    });

    test('no sample at all', () {
      final f = GenerationFreshness.of({'id': 1, 'latest_energy': {}});
      expect(f.state, GenerationState.stale);
      expect(f.headline, 'Ainda não chegou nenhuma leitura do inversor.');
      expect(f.valuesLabel, 'sem leituras');
      expect(f.lastReadingLabel, isNull);
    });

    test('the date is Brasília, whatever the phone says', () {
      expect(
        GenerationFreshness.labelOf(DateTime.utc(2026, 11, 27, 2, 5)),
        '26/11 às 23:05',
      );
      expect(
        GenerationFreshness.labelOf(DateTime.utc(2026, 11, 26, 3, 0)),
        '26/11 às 00:00',
      );
    });
  });

  group('the advisories of a plant that only generates', () {
    Advisories stale() =>
        Advisories.fromJson(fixture('advisories_generation_stale.json'));
    Advisories live() =>
        Advisories.fromJson(fixture('advisories_generation_live.json'));

    test('stale: the card, the freshness and the summary', () {
      final a = stale();
      expect(a.status, 'ok');
      expect(a.inverters, isEmpty);
      expect(a.generation, hasLength(1));
      expect(a.hasContent, isTrue);
      final device = a.generation.single;
      expect(device.deviceId, 1);
      expect(device.name, 'MIN 8000tl-x');
      expect(device.model, 'MIN 8000TL-X(E)');
      expect(device.freshness!.state, GenerationState.stale);
      final card = device.cards.single;
      expect(card.code, 'generation_stale');
      expect(card.severity, AdvisorySeverity.warning);
      expect(card.icon, 'offline');
      expect(card.title, 'Sem leitura do inversor há 3 dias');
      expect(
        card.text,
        startsWith('A última leitura chegou em 26/11 às 17:46.'),
      );
      expect(card.since, isNotNull);
      expect(a.summary.level, AdvisoryLevel.attention);
      expect(a.summary.code, 'generation_stale');
      expect(advisoryBannerShown(a), isTrue);
    });

    test('the card is the sentence of the summary: listed once', () {
      // The banner on the top already says it; the block does not repeat it.
      expect(advisoryEntries(stale()), isEmpty);
    });

    test('live: all well, no card, nothing to list, no banner', () {
      final a = live();
      expect(a.generation.single.cards, isEmpty);
      expect(a.hasContent, isTrue);
      expect(a.summary.level, AdvisoryLevel.ok);
      expect(advisoryBannerShown(a), isFalse);
      expect(advisoryEntries(a), isEmpty);
    });

    test('a card that is not the summary is listed with its device', () {
      final json = fixture('advisories_generation_stale.json');
      (json['summary'] as Map<String, dynamic>)
        ..['code'] = null
        ..['text'] = 'outra frase';
      final entries = advisoryEntries(Advisories.fromJson(json));
      expect(entries, hasLength(1));
      expect(entries.single.card.code, 'generation_stale');
      expect(entries.single.inverter.name, 'MIN 8000tl-x');
    });

    test('an answer with inverters and generation lists both', () {
      final json = fixture('advisories_attention.json');
      json['generation'] = (fixture(
        'advisories_generation_stale.json',
      )['generation']);
      final a = Advisories.fromJson(json);
      expect(a.inverters, isNotEmpty);
      expect(a.generation, hasLength(1));
      expect(a.hasContent, isTrue);
    });

    test('an old answer (no "generation") is read as before', () {
      final a = Advisories.fromJson(fixture('advisories_ok.json'));
      expect(a.generation, isEmpty);
      expect(
        Advisories.fromJson(fixture('advisories_none.json')).hasContent,
        isFalse,
      );
      expect(a.summary.code, isNull);
    });
  });
}
