import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/core/theme/app_theme.dart';
import 'package:moebios_mobile/features/dashboard/on_grid_card.dart';

import 'support.dart';

Map<String, dynamic> _device() =>
    ((fixture('growatt_dashboard.json')['generation_devices'] as List).first
        as Map<String, dynamic>);

// The fixture sample was captured at 2026-11-26T20:46:48Z.
final _captured = DateTime.utc(2026, 11, 26, 20, 46, 48);

void main() {
  setUpAll(initPtBr);

  group('OnGridReading', () {
    test('a local sample is recent for 150 s and stale afterwards', () {
      final fresh = OnGridReading.fromDevice(
        _device(),
        now: _captured.add(const Duration(seconds: 30)),
      );
      expect(fresh.isLocal, isTrue);
      expect(fresh.isRecent, isTrue);
      expect(fresh.acPowerW, closeTo(142.7, 0.001));
      expect(fresh.pvInputPowerW, closeTo(480.9, 0.001));

      final old = OnGridReading.fromDevice(
        _device(),
        now: _captured.add(const Duration(seconds: 151)),
      );
      expect(old.isRecent, isFalse);
      expect(old.isStale, isTrue);
      expect(OnGridReading.ageText(old.ageSeconds), 'há 3 min');
    });

    test('a clock slightly behind the server still counts as recent', () {
      final reading = OnGridReading.fromDevice(
        _device(),
        now: _captured.subtract(const Duration(seconds: 30)),
      );
      expect(reading.isRecent, isTrue);
      final far = OnGridReading.fromDevice(
        _device(),
        now: _captured.subtract(const Duration(minutes: 5)),
      );
      expect(far.isRecent, isFalse);
    });

    test('a portal sample needs the portal to say it is online', () {
      final device = _device();
      final energy = Map<String, dynamic>.from(device['latest_energy'] as Map)
        ..['sample_source'] = 'shineserver'
        ..['device_updated_at'] = '2026-11-26T20:40:00+00:00'
        ..['portal_status'] = '1';
      final online = OnGridReading.fromDevice({
        ...device,
        'latest_energy': energy,
      }, now: DateTime.utc(2026, 11, 26, 20, 50));
      expect(online.isLocal, isFalse);
      expect(online.isRecent, isTrue);
      expect(online.isStale, isFalse);

      energy['portal_status'] = '-1';
      final offline = OnGridReading.fromDevice({
        ...device,
        'latest_energy': energy,
      }, now: DateTime.utc(2026, 11, 26, 20, 50));
      expect(offline.isRecent, isFalse);
      expect(offline.isStale, isTrue);
    });

    test('age wording', () {
      expect(OnGridReading.ageText(null), 'horário indisponível');
      expect(OnGridReading.ageText(40), 'agora há pouco');
      expect(OnGridReading.ageText(600), 'há 10 min');
      expect(OnGridReading.ageText(7200), 'há 2 h');
      expect(OnGridReading.ageText(86400 * 3), 'há 3 dias');
    });
  });

  group('OnGridCard, "Geração solar"', () {
    Map<String, dynamic> device(String name) =>
        ((fixture(name)['generation_devices'] as List).first
            as Map<String, dynamic>);

    Future<void> pump(
      WidgetTester tester,
      Map<String, dynamic> device, {
      DateTime? now,
      ThemeData? theme,
      double width = 360,
      double textScale = 1,
    }) async {
      useNarrowPhone(tester, width: width);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: theme ?? AppTheme.light(),
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
            child: Scaffold(
              body: SingleChildScrollView(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: OnGridCard(device: device, now: now),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
    }

    /// Every piece of text now on the screen.
    List<String> texts(WidgetTester tester) => [
      for (final text in tester.widgetList<Text>(find.byType(Text)))
        text.data ?? text.textSpan?.toPlainText() ?? '',
    ];

    // The words an owner should not meet outside "Para o instalador".
    final jargon = RegExp(
      r'on-grid|\bFV\b|\bCC\b|\bCA\b|\bAC\b|\bDC\b|String|Modbus|ShineServer|\bVA\b|\bHz\b|MPPT|registrador',
      caseSensitive: false,
    );

    group('live', () {
      testWidgets('the sentence, the big number and the animated flow', (
        tester,
      ) async {
        await pump(tester, device('growatt_dashboard_live.json'));

        expect(find.text('MIN 8000tl\u2011x'), findsOneWidget);
        expect(find.text('Growatt · MIN 8000TL\u2011X(E)'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('generation-state-live')),
          findsOneWidget,
        );
        expect(find.text('As placas estão gerando 4.428 W.'), findsOneWidget);
        expect(find.text('Hoje já geraram 18,6 kWh.'), findsOneWidget);
        expect(find.text('4.428 W'), findsOneWidget);
        expect(find.text('agora'), findsOneWidget);
        expect(find.byKey(const ValueKey('on-grid-flow')), findsOneWidget);
        expect(find.text('Placas'), findsOneWidget);
        expect(find.text('Inversor'), findsOneWidget);
        expect(find.text('Casa e rede'), findsOneWidget);
        expect(find.text('Gerado hoje'), findsOneWidget);
        expect(find.text('Última leitura 26/11 às 17:46'), findsOneWidget);
        // Nothing of an alert.
        expect(find.byKey(const ValueKey('generation-advice')), findsNothing);
        expect(find.textContaining('Sem leitura'), findsNothing);
        expect(tester.takeException(), isNull);
      });

      testWidgets('one number of energy of the day, the delivered one', (
        tester,
      ) async {
        await pump(tester, device('growatt_dashboard_live.json'));

        expect(find.text('18,6 kWh'), findsOneWidget);
        // The panels' own energy (CC) is for the installer.
        expect(find.text('Produzido pelas placas hoje'), findsNothing);
        expect(find.text('21,8 kWh'), findsNothing);
        expect(find.text('Gerado no mês'), findsNothing);
      });

      testWidgets('a late reading says so in a note', (tester) async {
        final live = device('growatt_dashboard_live.json');
        (live['freshness'] as Map<String, dynamic>)
          ..['delayed'] = true
          ..['note'] = 'A última leitura chegou há 12 min.';
        await pump(tester, live);
        expect(find.text('A última leitura chegou há 12 min.'), findsOneWidget);
      });

      testWidgets('no words of jargon outside "Para o instalador"', (
        tester,
      ) async {
        await pump(tester, device('growatt_dashboard_live.json'));
        for (final text in texts(tester)) {
          expect(text, isNot(matches(jargon)), reason: text);
        }
      });

      testWidgets('with no power yet the card says so, no number', (
        tester,
      ) async {
        final live = device('growatt_dashboard_live.json');
        (live['freshness'] as Map<String, dynamic>)
          ..['headline'] = 'As placas ainda não estão gerando.'
          ..['highlight'] = null;
        await pump(tester, live);
        expect(find.text('As placas ainda não estão gerando.'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('generation-highlight')),
          findsNothing,
        );
      });
    });

    group('night', () {
      testWidgets('it is night: the energy of the day, no flow', (
        tester,
      ) async {
        await pump(tester, device('growatt_dashboard_night.json'));

        expect(
          find.byKey(const ValueKey('generation-state-night')),
          findsOneWidget,
        );
        expect(
          find.text('É noite: as placas não geram agora.'),
          findsOneWidget,
        );
        // The big number says it: the sentence under it is not repeated.
        expect(find.text('Hoje geraram 18,6 kWh.'), findsNothing);
        expect(find.text('18,6 kWh'), findsOneWidget);
        expect(find.text('hoje'), findsOneWidget);
        expect(find.byKey(const ValueKey('on-grid-flow')), findsNothing);
        expect(find.byKey(const ValueKey('generation-advice')), findsNothing);
        expect(find.text('Última leitura 26/11 às 17:46'), findsOneWidget);
        // The other numbers say of when they are.
        expect(
          find.textContaining('na última leitura (26/11)'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      });

      testWidgets('a quiet night is not an alert: nothing red, no advice', (
        tester,
      ) async {
        await pump(tester, device('growatt_dashboard_night.json'));
        expect(find.byIcon(Icons.wifi_off_rounded), findsNothing);
        expect(find.byIcon(Icons.bedtime_rounded), findsOneWidget);
      });
    });

    group('stale', () {
      testWidgets('an alert with the sentence, what happened and what to do', (
        tester,
      ) async {
        await pump(tester, device('growatt_dashboard_stale.json'));

        expect(
          find.byKey(const ValueKey('generation-state-stale')),
          findsOneWidget,
        );
        expect(find.text('Sem leitura há 3 dias'), findsOneWidget);
        expect(find.text('A última chegou em 26/11 às 17:46.'), findsOneWidget);
        expect(find.byKey(const ValueKey('generation-advice')), findsOneWidget);
        expect(
          find.textContaining('Confira se ele está ligado e com internet'),
          findsOneWidget,
        );
        expect(find.byIcon(Icons.wifi_off_rounded), findsOneWidget);
        expect(find.byKey(const ValueKey('on-grid-flow')), findsNothing);
        expect(tester.takeException(), isNull);
      });

      testWidgets('the numbers are faded and say of when they are', (
        tester,
      ) async {
        await pump(tester, device('growatt_dashboard_stale.json'));

        final highlight = tester.widget<Opacity>(
          find.byKey(const ValueKey('generation-highlight')),
        );
        expect(highlight.opacity, lessThan(0.7));
        expect(find.text('18,6 kWh'), findsOneWidget);
        expect(
          find.text('geradas em 26/11, até a última leitura'),
          findsOneWidget,
        );
        expect(
          find.textContaining('na última leitura (26/11)'),
          findsOneWidget,
        );
        // Never "agora" or "hoje" over the numbers of three days ago.
        expect(find.text('agora'), findsNothing);
        expect(find.text('hoje'), findsNothing);
        expect(find.text('Gerado hoje'), findsNothing);
        for (final text in texts(tester)) {
          expect(
            text,
            isNot(matches(RegExp(r'\b(agora|hoje)\b'))),
            reason: text,
          );
        }
      });

      testWidgets('with the strip on the top saying what to do, the card does '
          'not say it twice', (tester) async {
        useNarrowPhone(tester);
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          app(
            SingleChildScrollView(
              child: OnGridCard(
                device: device('growatt_dashboard_stale.json'),
                adviceInBanner: true,
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Sem leitura há 3 dias'), findsOneWidget);
        expect(find.byKey(const ValueKey('generation-advice')), findsNothing);
        expect(find.textContaining('Confira se ele está ligado'), findsNothing);
      });

      testWidgets('no jargon either', (tester) async {
        await pump(tester, device('growatt_dashboard_stale.json'));
        for (final text in texts(tester)) {
          expect(text, isNot(matches(jargon)), reason: text);
        }
      });

      testWidgets('dark theme: the alert is still red, the sun is the sun', (
        tester,
      ) async {
        await pump(
          tester,
          device('growatt_dashboard_stale.json'),
          theme: AppTheme.dark(),
        );
        expect(
          find.byKey(const ValueKey('generation-state-stale')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      });
    });

    group('"Para o instalador"', () {
      testWidgets('is closed, and open it carries what is technical', (
        tester,
      ) async {
        await pump(tester, device('growatt_dashboard_live.json'));

        final installer = find.byKey(const ValueKey('generation-installer'));
        expect(installer, findsOneWidget);
        expect(find.text('Para o instalador'), findsOneWidget);
        // Closed: none of it is on the screen.
        expect(find.textContaining('Grupo de placas 1'), findsNothing);
        expect(find.text('Ver todos os dados (82 medições)'), findsNothing);

        await tester.ensureVisible(installer);
        await tester.tap(find.text('Para o instalador'));
        // The live flow never settles: let the fold open by time.
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        expect(find.text('Saída do inversor (CA), agora'), findsOneWidget);
        expect(find.text('Entrada das placas (CC), agora'), findsOneWidget);
        expect(
          find.text('Energia das placas no dia (CC), agora'),
          findsOneWidget,
        );
        expect(find.text('21,8 kWh'), findsOneWidget);
        expect(
          find.textContaining('Gerado no mês (portal Growatt, 14/10'),
          findsOneWidget,
        );
        expect(find.text('Grupo de placas 1, agora'), findsOneWidget);
        expect(find.text('382,8 V · 1,1 A · 423 W'), findsOneWidget);
        expect(find.text('Grupo de placas 2, agora'), findsOneWidget);
        expect(find.text('206,3 V · 0,2 A · 58 W'), findsOneWidget);
        expect(find.text('Rede elétrica, agora'), findsOneWidget);
        expect(find.text('220,0 V · 0,7 A · 60,05 Hz'), findsOneWidget);
        expect(
          find.textContaining('Leitura direta do inversor'),
          findsOneWidget,
        );
        expect(find.text('Ver todos os dados (82 medições)'), findsOneWidget);
      });

      testWidgets('with a stale reading every value says of when it is', (
        tester,
      ) async {
        await pump(tester, device('growatt_dashboard_stale.json'));
        await tester.ensureVisible(
          find.byKey(const ValueKey('generation-installer')),
        );
        await tester.tap(find.text('Para o instalador'));
        await tester.pumpAndSettle();

        expect(
          find.text('Saída do inversor (CA), na última leitura (26/11)'),
          findsOneWidget,
        );
        expect(
          find.text('Grupo de placas 1, na última leitura (26/11)'),
          findsOneWidget,
        );
        expect(
          find.text('Rede elétrica, na última leitura (26/11)'),
          findsOneWidget,
        );
      });

      testWidgets('the sheet of all readings opens with the date of the '
          'reading on top', (tester) async {
        await pump(tester, device('growatt_dashboard_stale.json'));
        await tester.ensureVisible(
          find.byKey(const ValueKey('generation-installer')),
        );
        await tester.tap(find.text('Para o instalador'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const ValueKey('on-grid-all-data')),
        );
        await tester.tap(find.byKey(const ValueKey('on-grid-all-data')));
        await tester.pumpAndSettle();

        expect(find.text('Todas as medições'), findsOneWidget);
        expect(
          find.text('Valores da leitura de 26/11 às 17:46'),
          findsOneWidget,
        );
        expect(
          find.textContaining('82 campos lidos do inversor'),
          findsOneWidget,
        );
        // "String" became "Grupo de placas".
        expect(find.text('Grupo de placas 1 · tensão'), findsOneWidget);
        expect(find.textContaining('String FV'), findsNothing);
        expect(find.text('Registrador 3001–3002'), findsOneWidget);
      });
    });

    group('without freshness (an older server)', () {
      testWidgets('a recent reading is live', (tester) async {
        await pump(
          tester,
          _device(),
          now: _captured.add(const Duration(seconds: 20)),
        );
        expect(
          find.byKey(const ValueKey('generation-state-live')),
          findsOneWidget,
        );
        expect(find.text('As placas estão gerando 143 W.'), findsOneWidget);
        expect(find.byKey(const ValueKey('on-grid-flow')), findsOneWidget);
        expect(find.text('Lendo agora'), findsNothing);
      });

      testWidgets('an old reading is stale: still no "agora" or "hoje", no '
          'advice it cannot know', (tester) async {
        await pump(
          tester,
          _device(),
          now: _captured.add(const Duration(minutes: 40)),
        );
        expect(
          find.byKey(const ValueKey('generation-state-stale')),
          findsOneWidget,
        );
        expect(find.text('Sem leitura recente'), findsOneWidget);
        expect(find.text('A última chegou em 26/11 às 17:46.'), findsOneWidget);
        expect(find.byKey(const ValueKey('generation-advice')), findsNothing);
        expect(find.byKey(const ValueKey('on-grid-flow')), findsNothing);
        for (final text in texts(tester)) {
          expect(
            text,
            isNot(matches(RegExp(r'\b(agora|hoje)\b'))),
            reason: text,
          );
        }
        await tester.pumpAndSettle();
        expect(tester.binding.hasScheduledFrame, isFalse);
      });

      testWidgets('never presents a battery or the house consumption', (
        tester,
      ) async {
        await pump(tester, device('growatt_dashboard_live.json'));
        expect(find.textContaining('Bateria'), findsNothing);
        expect(find.textContaining('bateria'), findsNothing);
        expect(find.text('Consumo da casa'), findsNothing);
      });
    });
  });
}
