import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/core/theme/app_theme.dart';
import 'package:moebios_mobile/features/live/live_situation.dart';
import 'package:moebios_mobile/shared/energy_summary.dart';

import 'support.dart';

Map<String, dynamic> _inverter(String fixtureName, int index) =>
    ((fixture(fixtureName)['inverters'] as List)[index]
        as Map<String, dynamic>);

double _serverTime(String fixtureName) =>
    (fixture(fixtureName)['server_time'] as num).toDouble();

/// Words an owner should never meet in the live card.
const _jargon = [
  'SoC',
  'BMS',
  'bypass',
  'Bypass',
  'PV',
  'kWp',
  'SUB',
  'MPPT',
  'registro',
];

void _plain(LiveSituation situation) {
  for (final word in _jargon) {
    expect(situation.spoken, isNot(contains(word)), reason: word);
  }
}

void main() {
  setUpAll(initPtBr);

  test(
    'on the grid: charging battery, load now and what a fall would mean',
    () {
      final situation = LiveSituation.fromInverter(
        _inverter('live_dashboard_grid.json', 0),
        serverTime: _serverTime('live_dashboard_grid.json'),
      );
      expect(situation.status, LiveStatus.live);
      expect(situation.tone, LiveTone.onGrid);
      expect(situation.lead, 'A casa está na rede.');
      expect(
        situation.rest,
        'A bateria está carregando (77%). Consumo de 2.128 W agora.',
      );
      expect(
        situation.sub,
        'Se a rede cair, a bateria dura cerca de 2 h 59 min no consumo de '
        'agora (até ~14:26).',
      );
      _plain(situation);
    },
  );

  test('the second inverter speaks for itself: full battery, beyond 36 h', () {
    final situation = LiveSituation.fromInverter(
      _inverter('live_dashboard_grid.json', 1),
      serverTime: _serverTime('live_dashboard_grid.json'),
    );
    expect(situation.lead, 'A casa está na rede.');
    expect(
      situation.rest,
      'A bateria está cheia (100%). Consumo de 96 W agora.',
    );
    expect(
      situation.sub,
      'Se a rede cair, a bateria dura mais de 36 h no consumo de agora.',
    );
    _plain(situation);
  });

  test('sun is mentioned only when the panels really give something', () {
    final inverter = _inverter('live_dashboard_grid.json', 0);
    final time = _serverTime('live_dashboard_grid.json');
    inverter['pv_power'] = 3;
    expect(
      LiveSituation.fromInverter(inverter, serverTime: time).rest,
      isNot(contains('placas')),
    );
    inverter['pv_power'] = 1480;
    expect(
      LiveSituation.fromInverter(inverter, serverTime: time).rest,
      contains('As placas estão gerando 1.480 W.'),
    );
  });

  test('no grid: since when, battery, how long it lasts', () {
    final inverter = _inverter('hybrid_dashboard.json', 0);
    final time = _serverTime('hybrid_dashboard.json');
    final situation = LiveSituation.fromInverter(
      inverter,
      serverTime: time,
      noGridSince: 1795713757,
    );
    expect(situation.tone, LiveTone.noGrid);
    expect(
      situation.lead,
      'Sem rede desde 14:22: a casa está na bateria (32%).',
    );
    expect(
      situation.rest,
      'No consumo de agora dura cerca de 3 h 35 min, até ~03:22 da '
      'madrugada. Consumo de 731 W agora.',
    );
    expect(situation.sub, isEmpty);
    _plain(situation);

    // Without a known start the sentence does not invent one.
    expect(
      LiveSituation.fromInverter(inverter, serverTime: time).lead,
      'Sem rede: a casa está na bateria (32%).',
    );
  });

  test('battery with the grid present is said as it is', () {
    final inverter = _inverter('live_dashboard_grid.json', 0);
    inverter['working_mode'] = 'BATTERY';
    inverter['flow']['battery_direction'] = 'discharging';
    final situation = LiveSituation.fromInverter(
      inverter,
      serverTime: _serverTime('live_dashboard_grid.json'),
    );
    expect(situation.tone, LiveTone.onBattery);
    expect(
      situation.lead,
      'A casa está usando a bateria (77%), mesmo com a rede disponível.',
    );
  });

  test('exporting to the grid and a disconnected battery', () {
    final inverter = _inverter('live_dashboard_grid.json', 0);
    final time = _serverTime('live_dashboard_grid.json');
    inverter['flow']['grid_direction'] = 'exporting';
    expect(
      LiveSituation.fromInverter(inverter, serverTime: time).lead,
      'O sistema está enviando energia para a rede.',
    );
    inverter['flow']['battery_connected'] = false;
    final off = LiveSituation.fromInverter(inverter, serverTime: time);
    expect(off.rest, startsWith('A bateria não está conectada.'));
    expect(off.sub, isEmpty);
  });

  test('an old reading is called old, a silent inverter is silent', () {
    final inverter = _inverter('live_dashboard_grid.json', 0);
    final reading = (inverter['timestamp'] as num).toDouble();

    final stale = LiveSituation.fromInverter(
      inverter,
      serverTime: reading + 150,
    );
    expect(stale.status, LiveStatus.stale);
    expect(stale.tone, LiveTone.attention);
    expect(stale.lead, 'Sem atualização há 2 min.');
    expect(
      stale.rest,
      'Estes são os últimos valores recebidos, não os de agora.',
    );
    expect(stale.sub, isEmpty);

    final silent = LiveSituation.fromInverter(
      inverter,
      serverTime: reading + 3900,
    );
    expect(silent.status, LiveStatus.offline);
    expect(silent.lead, 'Sem comunicação com este inversor.');
    expect(silent.rest, contains('Última leitura há 1 h 5 min.'));

    inverter['online'] = false;
    expect(
      LiveSituation.fromInverter(inverter, serverTime: reading + 5).status,
      LiveStatus.offline,
    );

    inverter['timestamp'] = null;
    final never = LiveSituation.fromInverter(inverter, serverTime: reading);
    expect(never.status, LiveStatus.noReadings);
    expect(never.lead, 'Este inversor ainda não enviou leituras.');
    _plain(stale);
    _plain(silent);
    _plain(never);
  });

  test('a fault is reported plainly', () {
    final inverter = _inverter('live_dashboard_grid.json', 0);
    inverter['working_mode'] = 'FAULT';
    final situation = LiveSituation.fromInverter(
      inverter,
      serverTime: _serverTime('live_dashboard_grid.json'),
    );
    expect(situation.lead, 'O inversor informou uma falha.');
    expect(situation.rest, 'Veja mais em Sistema.');
  });

  test('"há quanto tempo" in words', () {
    expect(LiveSituation.span(8), '8 s');
    expect(LiveSituation.span(150), '2 min');
    expect(LiveSituation.span(3900), '1 h 5 min');
    expect(LiveSituation.span(8 * 3600 + 600), '8 h');
    expect(LiveSituation.span(3 * 86400), '3 dia(s)');
  });

  for (final dark in [false, true]) {
    testWidgets(
      'the block is readable in the ${dark ? 'dark' : 'light'} theme',
      (tester) async {
        useNarrowPhone(tester);
        addTearDown(tester.view.reset);
        final inverter = _inverter('hybrid_dashboard.json', 0);
        final situation = LiveSituation.fromInverter(
          inverter,
          serverTime: _serverTime('hybrid_dashboard.json'),
          noGridSince: 1795713757,
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: dark ? AppTheme.dark() : AppTheme.light(),
            home: Scaffold(body: LiveSituationBlock(situation: situation)),
          ),
        );
        expect(find.text('AO VIVO · SEM REDE'), findsOneWidget);
        expect(
          find.textContaining('Sem rede desde 14:22: a casa está na bateria'),
          findsOneWidget,
        );
        // Said out loud as one sentence, not only colored.
        expect(
          tester
              .getSemantics(find.byKey(const ValueKey('live-situation')))
              .label,
          startsWith('Ao vivo. Sem rede desde 14:22'),
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  group('the opening sentence with the sun', () {
    /// Inverter A of the grid fixture (grid in use, battery charging, night)
    /// with what the test changes: the grid direction and the panels.
    Map<String, dynamic> make({
      String gridDirection = 'importing',
      double pv = 0,
      bool? gridAvailable,
    }) {
      final inverter = _inverter('live_dashboard_grid.json', 0);
      (inverter['flow'] as Map<String, dynamic>)
        ..['grid_direction'] = gridDirection
        ..['pv_generating'] = pv > 5;
      if (gridAvailable != null) {
        (inverter['flow'] as Map<String, dynamic>)['grid_available'] =
            gridAvailable;
      }
      inverter['pv_power'] = pv;
      return inverter;
    }

    LiveSituation say(Map<String, dynamic> inverter) =>
        LiveSituation.fromInverter(
          inverter,
          serverTime: _serverTime('live_dashboard_grid.json'),
        );

    test(
      'grid there but not used, sun generating: the sun feeds the house',
      () {
        final inverter = make(gridDirection: 'idle', pv: 2400);
        final situation = say(inverter);
        expect(situation.lead, 'O sol está alimentando a casa.');
        expect(situation.tone, LiveTone.onGrid);
        expect(situation.status, LiveStatus.live);
        // The rest of the sentence is what it was.
        expect(
          situation.rest,
          'A bateria está carregando (77%). As placas estão gerando 2.400 W. '
          'Consumo de 2.128 W agora.',
        );
        expect(situation.sub, startsWith('Se a rede cair, a bateria dura'));
        _plain(situation);

        // It is the state of the "Rede elétrica" tile: available, not used.
        final tile = EnergySummary.fromInverter(inverter).gridTile!;
        expect(tile.value, 'Disponível');
        expect(tile.hint, 'Não está sendo usada agora');
      },
    );

    test(
      'grid in use and sun generating: the grid, with help from the sun',
      () {
        final inverter = make(pv: 1480);
        final situation = say(inverter);
        expect(situation.lead, 'A casa está na rede, com ajuda do sol.');
        expect(situation.tone, LiveTone.onGrid);
        expect(
          situation.rest,
          'A bateria está carregando (77%). As placas estão gerando 1.480 W. '
          'Consumo de 2.128 W agora.',
        );
        expect(EnergySummary.fromInverter(inverter).gridTile!.value, 'Em uso');
        _plain(situation);
      },
    );

    test('the limit is the one of "As placas estão gerando": over 5 W', () {
      for (final direction in ['importing', 'idle']) {
        for (final pv in [0.0, 3.0, 5.0]) {
          final situation = say(make(gridDirection: direction, pv: pv));
          expect(
            situation.lead,
            'A casa está na rede.',
            reason: '$direction, $pv W',
          );
          expect(situation.rest, isNot(contains('placas')));
        }
        final situation = say(make(gridDirection: direction, pv: 6));
        expect(situation.rest, contains('As placas estão gerando 6 W.'));
        expect(
          situation.lead,
          isNot('A casa está na rede.'),
          reason: direction,
        );
      }
    });

    test('night on the grid, as it always was', () {
      final used = say(make());
      expect(used.lead, 'A casa está na rede.');
      expect(
        used.rest,
        'A bateria está carregando (77%). Consumo de 2.128 W agora.',
      );
      // Grid there, not used, but no sun: the old sentence still.
      expect(say(make(gridDirection: 'idle')).lead, 'A casa está na rede.');
    });

    test('exporting to the grid keeps its sentence, sun or not', () {
      for (final pv in [0.0, 3200.0]) {
        expect(
          say(make(gridDirection: 'exporting', pv: pv)).lead,
          'O sistema está enviando energia para a rede.',
          reason: '$pv W',
        );
      }
    });

    test('on the battery the sentences do not change', () {
      final inverter = make(gridDirection: 'idle', pv: 2400)
        ..['working_mode'] = 'BATTERY';
      (inverter['flow'] as Map<String, dynamic>)['battery_direction'] =
          'discharging';
      expect(
        say(inverter).lead,
        'A casa está usando a bateria (77%), mesmo com a rede disponível.',
      );
      expect(say(inverter).tone, LiveTone.onBattery);

      // And with the grid gone.
      final out = _inverter('hybrid_dashboard.json', 0)..['pv_power'] = 900;
      final situation = LiveSituation.fromInverter(
        out,
        serverTime: _serverTime('hybrid_dashboard.json'),
        noGridSince: 1795713757,
      );
      expect(
        situation.lead,
        'Sem rede desde 14:22: a casa está na bateria (32%) e no sol.',
      );
      expect(situation.tone, LiveTone.noGrid);
    });

    test('anything else is as it was: no grid reading, grid not there', () {
      // The grid is not reported there and nobody uses it: old sentence.
      final gone = make(gridDirection: 'idle', pv: 2400, gridAvailable: false);
      expect(say(gone).lead, 'A casa está na rede.');
      final unknown = make(gridDirection: 'idle', pv: 2400)
        ..['grid_voltage'] = null;
      (unknown['flow'] as Map<String, dynamic>).remove('grid_available');
      expect(say(unknown).lead, 'A casa está na rede.');
    });

    test('stale or silent readings say what they said', () {
      final inverter = make(gridDirection: 'idle', pv: 2400);
      final reading = (inverter['timestamp'] as num).toDouble();
      expect(
        LiveSituation.fromInverter(inverter, serverTime: reading + 150).lead,
        'Sem atualização há 2 min.',
      );
      expect(
        LiveSituation.fromInverter(inverter, serverTime: reading + 3900).lead,
        'Sem comunicação com este inversor.',
      );
    });

    testWidgets('the card says it next to the grid tile', (tester) async {
      useNarrowPhone(tester);
      addTearDown(tester.view.reset);
      final inverter = make(gridDirection: 'idle', pv: 2400);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(body: LiveSituationBlock(situation: say(inverter))),
        ),
      );
      expect(find.text('AO VIVO'), findsOneWidget);
      expect(
        find.textContaining('O sol está alimentando a casa.'),
        findsOneWidget,
      );
      expect(find.textContaining('A casa está na rede.'), findsNothing);
      expect(
        tester.getSemantics(find.byKey(const ValueKey('live-situation'))).label,
        startsWith('Ao vivo. O sol está alimentando a casa.'),
      );
    });
  });
}
