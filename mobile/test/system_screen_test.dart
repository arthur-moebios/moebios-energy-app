import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/core/theme/app_theme.dart';
import 'package:moebios_mobile/features/system/equipment_facts.dart';
import 'package:moebios_mobile/features/system/equipment_tab.dart';
import 'package:moebios_mobile/features/system/settings_words.dart';
import 'package:moebios_mobile/features/system/system_format.dart';
import 'package:moebios_mobile/features/system/system_screen.dart';
import 'package:moebios_mobile/features/system/system_style.dart';

import 'support.dart';
import 'system_support.dart';

/// "Sistema" in its three parts: what is on screen, in which words, and that
/// it fits a phone 360 px wide in both themes. What the screen sends is in
/// system_characterization_test.dart.

const _stale = systemServerTime - 3600;

Map<String, dynamic> _second({bool live = false}) => systemInverter(
  id: 2,
  name: 'Inversor 2',
  nickname: 'Casa 220 V',
  model: 'FELICITY IVEM6048',
  bank: 'B',
  soc: 31,
  acPower: 4,
  loadPercent: 1,
  timestamp: live ? null : _stale,
  online: live,
);

Map<String, dynamic> _stalePair() => systemDashboard([
  systemInverter(
    timestamp: _stale,
    online: false,
    loadPercent: 14,
    acPower: 596,
  ),
  _second(),
]);

Map<String, dynamic> _livePair() => systemDashboard([
  systemInverter(
    pvPower: 1240,
    loadPercent: 17,
    direction: 'charging',
    soc: 87,
    acPower: 820,
    source: 'solar',
  ),
  _second(live: true),
]);

Map<String, dynamic> _gridOnly() => systemDashboard(
  const [],
  generation: [systemGridDevice(capturedAt: '2026-11-26T02:26:00+00:00')],
);

Map<String, dynamic> _missing() => systemDashboard([
  systemInverter(
    timestamp: _stale,
    online: false,
    model: null,
    battery: false,
    panels: false,
  ),
  systemInverter(
    id: 2,
    name: 'Inversor 2',
    nickname: 'Casa 220 V',
    model: 'FELICITY IVEM6048',
    bank: 'B',
    timestamp: _stale,
    online: false,
    panels: false,
    topologyStatus: 'invalid',
  ),
]);

const _longName =
    'Inversor da casa de praia dos fundos, o do quintal grande de cima';
const _longModel =
    'FELICITY IVEM5048-LV EDIÇÃO ESPECIAL COM NOME MUITO COMPRIDO';

Map<String, dynamic> _longNames() => systemDashboard([
  systemInverter(
    nickname: _longName,
    model: _longModel,
    timestamp: _stale,
    online: false,
  ),
  _second(),
]);

Future<FakeSystemApi> _show(
  WidgetTester tester,
  Map<String, dynamic> dashboard, {
  double width = 390,
  bool dark = false,
  String? tab,
  VoidCallback? onOpenReports,
  Map<String, dynamic>? diagram,
  Map<int, List<Map<String, dynamic>>>? commands,
}) async {
  useSystemPhone(tester, width: width, height: 6000);
  final api = FakeSystemApi(
    dashboardData: dashboard,
    diagramData: diagram ?? systemDiagram(),
    commands: commands,
  );
  await tester.pumpWidget(
    systemApp(
      api,
      theme: dark ? AppTheme.dark() : AppTheme.light(),
      child: SystemScreen(onOpenReports: onOpenReports),
    ),
  );
  await settleSystem(tester);
  if (tab != null) {
    await openTab(tester, tab);
    await settleSystem(tester);
  }
  return api;
}

String _clock(num epoch) {
  final at = DateTime.fromMillisecondsSinceEpoch(
    (epoch * 1000).round(),
    isUtc: true,
  ).toLocal();
  return '${at.hour.toString().padLeft(2, '0')}:'
      '${at.minute.toString().padLeft(2, '0')}';
}

/// What a lay person should never meet on this screen.
final _jargon = RegExp(
  r'\b(SoC|SOC|BMS|bypass|DC|AC|PV|FV|kWp|Wp|MPPT|strings?|arranjos?|'
  r'topologia|DoD|CC|CA)\b',
  caseSensitive: false,
);

void main() {
  setUpAll(initPtBr);

  group('three parts, with "Equipamentos" first', () {
    testWidgets('the tabs have the names of the site, in its order', (
      tester,
    ) async {
      await _show(tester, _stalePair());
      final labels = ['Equipamentos', 'Diagrama', 'Detalhes'];
      final at = [
        for (final label in labels) tester.getCenter(find.text(label)),
      ];
      expect(at[0].dx, lessThan(at[1].dx));
      expect(at[1].dx, lessThan(at[2].dx));
      expect(find.text('SISTEMA'), findsOneWidget);
      expect(find.text('Como está seu sistema.'), findsOneWidget);
      await disposeScreen(tester);
    });

    testWidgets('it opens on Equipamentos, and asks nothing to control', (
      tester,
    ) async {
      final api = await _show(tester, _stalePair());
      expect(find.byKey(const ValueKey('system-equipment')), findsOneWidget);
      expect(find.text('Diagrama elétrico'), findsNothing);
      expect(find.text('Leituras atuais'), findsNothing);
      // The same reads as before: the dashboard, the diagram and the commands
      // of the first inverter, and no write of any kind.
      expect(api.count('dashboard'), 1);
      expect(api.count('diagram'), 1);
      expect(api.calls, contains('commands 1/1'));
      expect(api.count('commands'), 1);
      expect(api.count('setting'), 0);
      expect(api.count('save'), 0);
      await disposeScreen(tester);
    });

    testWidgets('each tab shows its own part', (tester) async {
      await _show(tester, _stalePair());
      await openTab(tester, 'Diagrama');
      expect(find.text('Diagrama elétrico'), findsOneWidget);
      expect(find.byKey(const ValueKey('system-equipment')), findsNothing);
      await openTab(tester, 'Detalhes');
      expect(find.text('Leituras atuais'), findsOneWidget);
      expect(find.text('Configurações do inversor'), findsOneWidget);
      expect(find.text('Diagrama elétrico'), findsNothing);
      await openTab(tester, 'Equipamentos');
      expect(find.byKey(const ValueKey('system-equipment')), findsOneWidget);
      await disposeScreen(tester);
    });

    testWidgets('the inverter chosen in one tab is the one of the other', (
      tester,
    ) async {
      final api = await _show(tester, _stalePair(), tab: 'Diagrama');
      expect(find.text('Quadro da casa'), findsOneWidget);
      final other = find.text('Casa 220 V');
      if (other.evaluate().isNotEmpty) {
        await tester.tap(other.first);
      } else {
        await tester.tap(find.byType(DropdownButtonFormField<int>).first);
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(find.text('Casa 220 V').last);
      }
      await settleSystem(tester);
      expect(find.text('Quadro da oficina'), findsOneWidget);
      await openTab(tester, 'Detalhes');
      expect(api.calls, contains('commands 1/2'));
      await disposeScreen(tester);
    });

    testWidgets('with one inverter there is nothing to choose', (tester) async {
      await _show(
        tester,
        systemDashboard([systemInverter(timestamp: _stale, online: false)]),
        tab: 'Detalhes',
      );
      expect(find.byType(DropdownButtonFormField<int>), findsNothing);
      expect(find.text('Casa 220 V'), findsNothing);
      await disposeScreen(tester);
    });

    testWidgets('a command being applied is followed from any part', (
      tester,
    ) async {
      final api = await _show(
        tester,
        _stalePair(),
        commands: {
          1: [
            systemCommand(id: 5, key: 'max_charge_current', status: 'pending'),
          ],
        },
      );
      // Looking at Equipamentos, the screen keeps asking about the command.
      await pumpFor(tester, const Duration(seconds: 8));
      await settleSystem(tester);
      expect(api.count('commands'), 2);
      api.commands[1] = [
        systemCommand(
          id: 5,
          key: 'max_charge_current',
          status: 'applied',
          completedAt: DateTime.now().toUtc().toIso8601String(),
        ),
      ];
      await pumpFor(tester, const Duration(seconds: 8));
      await settleSystem(tester);
      // It was applied: the dashboard is read again for the new value.
      expect(api.count('dashboard'), 2);
      await disposeScreen(tester);
    });

    testWidgets('"Ver relatórios" goes to the reports', (tester) async {
      var opened = 0;
      await _show(tester, _stalePair(), onOpenReports: () => opened++);
      expect(find.text('Ver relatórios'), findsNWidgets(2));
      await tester.tap(find.text('Ver relatórios').first);
      expect(opened, 1);
      await disposeScreen(tester);
    });
  });

  group('how many are connected', () {
    testWidgets('none, one, all', (tester) async {
      await _show(tester, _stalePair());
      expect(find.text('0 de 2 equipamentos conectados.'), findsOneWidget);
      await disposeScreen(tester);

      await _show(
        tester,
        systemDashboard([
          systemInverter(),
          systemInverter(
            id: 2,
            nickname: 'Casa 220 V',
            timestamp: _stale,
            online: false,
          ),
        ]),
      );
      expect(find.text('1 de 2 equipamentos conectados.'), findsOneWidget);
      await disposeScreen(tester);

      await _show(tester, _livePair());
      expect(
        find.text('Todos os equipamentos estão conectados.'),
        findsOneWidget,
      );
      await disposeScreen(tester);
    });

    testWidgets('a fault and a high load are said by name', (tester) async {
      await _show(
        tester,
        systemDashboard([
          systemInverter(workingMode: 'FAULT'),
          systemInverter(id: 2, nickname: 'Casa 220 V', loadPercent: 90),
        ]),
      );
      expect(
        find.text(
          'Todos os equipamentos estão conectados. '
          'Atenção: Casa 127 V informou uma falha. '
          'Consumo alto em: Casa 220 V.',
        ),
        findsOneWidget,
      );
      expect(find.text('O equipamento informou uma falha'), findsOneWidget);
      await disposeScreen(tester);
    });

    testWidgets('no equipment at all', (tester) async {
      await _show(tester, systemDashboard(const []));
      expect(
        find.text('Nenhum equipamento vinculado à sua instalação.'),
        findsOneWidget,
      );
      expect(find.text('Nenhum equipamento ainda'), findsOneWidget);
      await disposeScreen(tester);
    });
  });

  group('the chain of an inverter, with the numbers of the answer', () {
    testWidgets('Placas → Inversor → Bateria → Casa, per inverter', (
      tester,
    ) async {
      await _show(tester, _stalePair());
      for (final label in ['PLACAS', 'INVERSOR', 'BATERIA', 'CASA']) {
        expect(find.text(label), findsNWidgets(2));
      }
      // The name (nickname first) and the model.
      expect(find.text('Casa 127 V'), findsOneWidget);
      expect(find.text('FELICITY IVEM5048-LV'), findsWidgets);
      expect(find.text('Casa 220 V'), findsOneWidget);

      // Placas: 2 strings of 4 modules of 460 W, 3,68 kW.
      expect(find.text('8 placas'), findsNWidgets(2));
      expect(find.text('Telhado principal'), findsNWidgets(2));
      expect(find.text('de 460 W cada'), findsNWidgets(2));
      expect(find.text('3,68 kW de placas'), findsNWidgets(2));
      expect(find.text('Na última leitura: 0 W'), findsNWidgets(2));

      // Inversor: how much of it is used.
      expect(
        find.text('Na última leitura: usando 14% da capacidade'),
        findsOneWidget,
      );
      expect(
        find.text('Na última leitura: usando 1% da capacidade'),
        findsOneWidget,
      );

      // Bateria: 51,2 V × 100 Ah × 2 = 10,24 kWh, per bank.
      expect(find.text('10,24 kWh'), findsNWidgets(2));
      expect(find.text('2 baterias FLA48100 · Banco A'), findsOneWidget);
      expect(find.text('2 baterias FLA48100 · Banco B'), findsOneWidget);
      expect(find.text('9,73 kWh aproveitáveis'), findsNWidgets(2));
      expect(find.text('32% de carga · Descarregando'), findsOneWidget);
      expect(find.text('31% de carga · Descarregando'), findsOneWidget);

      // Casa: what the house used, in each one.
      expect(find.text('596 W'), findsOneWidget);
      expect(find.text('4 W'), findsOneWidget);
      expect(find.text('consumo da casa na última leitura'), findsNWidgets(2));
      await disposeScreen(tester);
    });

    testWidgets('the state of the reading and of the registration', (
      tester,
    ) async {
      await _show(tester, _stalePair());
      expect(
        find.text('Sem leitura desde hoje às ${_clock(_stale)}'),
        findsNWidgets(2),
      );
      expect(find.text('Tudo cadastrado'), findsNWidgets(2));
      await disposeScreen(tester);
    });

    testWidgets('live: "Agora", where the energy comes from, charging', (
      tester,
    ) async {
      await _show(tester, _livePair());
      expect(find.text('Atualizado agora'), findsNWidgets(2));
      expect(find.text('Agora: 1.240 W'), findsOneWidget);
      expect(find.text('Agora: usando 17% da capacidade'), findsOneWidget);
      expect(find.text('Energia vinda de: Solar'), findsOneWidget);
      expect(find.text('87% de carga · Carregando'), findsOneWidget);
      expect(find.text('consumo da casa agora'), findsNWidgets(2));
      expect(find.textContaining('Na última leitura'), findsNothing);
      await disposeScreen(tester);
    });

    testWidgets('a charge told by the person is called an estimate', (
      tester,
    ) async {
      await _show(
        tester,
        systemDashboard([
          systemInverter(
            soc: 50,
            socSource: 'operator_estimate',
            socIsEstimate: true,
            direction: 'idle',
            timestamp: _stale,
            online: false,
          ),
        ]),
      );
      expect(
        find.text('~50% de carga (estimativa) · Em espera'),
        findsOneWidget,
      );
      await disposeScreen(tester);
    });

    testWidgets('a name is never cut, a long model neither', (tester) async {
      await _show(tester, _longNames(), width: 360);
      expect(find.text(_longName), findsOneWidget);
      expect(find.text(_longModel), findsWidgets);
      final name = tester.widget<Text>(find.text(_longName));
      expect(name.maxLines, isNull);
      expect(name.overflow, isNull);
      expect(tester.takeException(), isNull);
      await disposeScreen(tester);
    });

    testWidgets('an answer from before the registrations still draws', (
      tester,
    ) async {
      // The first fixtures of the app have no panels, battery or settings.
      final data = fixture('hybrid_dashboard.json');
      await _show(tester, data);
      expect(find.text('Falta cadastrar: placas e bateria'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
      await disposeScreen(tester);
    });
  });

  group('what is still to register', () {
    testWidgets('names what is missing, with the words of the site', (
      tester,
    ) async {
      await _show(tester, _missing());
      expect(
        find.text('Falta cadastrar: placas, bateria e modelo'),
        findsOneWidget,
      );
      expect(find.text('Falta cadastrar: placas'), findsOneWidget);
      expect(find.text('Modelo não informado'), findsOneWidget);
      expect(find.text('Falta informar o modelo'), findsOneWidget);
      // Placas twice and the battery of the first one.
      expect(find.text('Falta cadastrar'), findsNWidgets(3));
      expect(
        find.text(
          'Cadastre as placas deste inversor para ver a previsão de sol.',
        ),
        findsNWidgets(2),
      );
      // The empty battery of the first gives no battery sentence.
      expect(find.text('Tudo cadastrado'), findsNothing);
      await disposeScreen(tester);
    });

    testWidgets('a battery wired wrong is said apart', (tester) async {
      await _show(tester, _missing());
      expect(
        find.text(
          'Ligação das baterias com problema. '
          'A tensão das baterias fica fora da faixa do inversor.',
        ),
        findsOneWidget,
      );
      await disposeScreen(tester);
      await _show(
        tester,
        systemDashboard([
          systemInverter(
            timestamp: _stale,
            online: false,
            topologyStatus: 'invalid',
          ),
        ]),
      );
      expect(find.text('Revise a ligação das baterias'), findsOneWidget);
      expect(find.text('Tudo cadastrado'), findsNothing);
      await disposeScreen(tester);
    });
  });

  group('a plant on the grid, with no battery', () {
    testWidgets('has no battery step and no battery sentence', (tester) async {
      await _show(tester, _gridOnly());
      expect(find.text('Inversor da rede'), findsOneWidget);
      expect(find.text('Growatt · MIN 8000TL-X(E)'), findsOneWidget);
      expect(find.text('Ligado à rede, sem bateria'), findsOneWidget);
      expect(find.text('PLACAS'), findsOneWidget);
      expect(find.text('INVERSOR'), findsOneWidget);
      expect(find.text('REDE ELÉTRICA'), findsOneWidget);
      expect(find.text('BATERIA'), findsNothing);
      expect(find.text('CASA'), findsNothing);
      expect(find.textContaining('carga'), findsNothing);
      expect(find.textContaining('aproveitáveis'), findsNothing);
      expect(find.text('Falta cadastrar'), findsNothing);
      // No "N de M conectados" for them.
      expect(find.byKey(const ValueKey('system-health')), findsNothing);
      await disposeScreen(tester);
    });

    testWidgets('says what it generated and of when, no portal jargon', (
      tester,
    ) async {
      await _show(tester, _gridOnly());
      // An old reading: the number is not "Hoje", it says of when it is.
      expect(find.text('Hoje'), findsNothing);
      expect(find.textContaining('Gerado na última leitura ('), findsOneWidget);
      expect(find.text('18,6 kWh'), findsOneWidget);
      expect(find.text('Total gerado'), findsOneWidget);
      expect(find.text('38.711,4 kWh'), findsOneWidget);
      // "No mês" came from the portal of the maker: not in the owner's view.
      expect(find.text('No mês'), findsNothing);
      expect(find.text('342,4 kWh'), findsNothing);
      expect(find.textContaining('ShineServer'), findsNothing);
      expect(find.textContaining('portal'), findsNothing);
      expect(
        find.textContaining('Leitura feita direto no equipamento ontem às'),
        findsOneWidget,
      );
      await disposeScreen(tester);
    });

    group('with the freshness of the server', () {
      Map<String, dynamic> withFreshness(String state) {
        final device =
            (fixture('growatt_dashboard_$state.json')['generation_devices']
                        as List)
                    .first
                as Map<String, dynamic>;
        return systemDashboard(const [], generation: [device]);
      }

      testWidgets('stale: "Sem leitura desde 26/11 às 17:46", the number says '
          'of when', (tester) async {
        await _show(tester, withFreshness('stale'));
        expect(find.text('Sem leitura desde 26/11 às 17:46'), findsOneWidget);
        expect(find.text('Hoje'), findsNothing);
        expect(find.text('Gerado na última leitura (26/11)'), findsOneWidget);
        expect(find.text('18,6 kWh'), findsOneWidget);
        expect(find.textContaining('ShineServer'), findsNothing);
        await disposeScreen(tester);
      });

      testWidgets('night: not a fault, "Noite · última leitura …"', (
        tester,
      ) async {
        await _show(tester, withFreshness('night'));
        expect(
          find.text('Noite · última leitura 26/11 às 17:46'),
          findsOneWidget,
        );
        expect(find.textContaining('Sem leitura desde'), findsNothing);
        await disposeScreen(tester);
      });

      testWidgets('live: "Atualizado agora" and "Hoje", as the overview '
          'says', (tester) async {
        await _show(tester, withFreshness('live'));
        expect(find.text('Atualizado agora'), findsOneWidget);
        expect(find.text('Hoje'), findsOneWidget);
        expect(find.text('18,6 kWh'), findsOneWidget);
        await disposeScreen(tester);
      });

      testWidgets('the overview and this tab use the same source: the '
          'server says live even with an old stamp, and this tab agrees', (
        tester,
      ) async {
        // 5 minutes old by the phone's count (120 s before, 150 s on the
        // overview), but the server says live.
        final dashboard = withFreshness('live');
        final device =
            (dashboard['generation_devices'] as List).first
                as Map<String, dynamic>;
        (device['latest_energy'] as Map<String, dynamic>)['captured_at'] =
            '2026-11-26T02:26:00+00:00';
        await _show(tester, dashboard);
        expect(find.text('Atualizado agora'), findsOneWidget);
        await disposeScreen(tester);
      });
    });

    testWidgets('the other tabs make sense too', (tester) async {
      await _show(tester, _gridOnly(), tab: 'Diagrama');
      expect(
        find.text('Ainda não há diagrama para esta planta'),
        findsOneWidget,
      );
      expect(find.textContaining('sem bateria'), findsOneWidget);
      await openTab(tester, 'Detalhes');
      expect(find.text('Inversor ligado à rede'), findsOneWidget);
      expect(find.text('18,6 kWh'), findsOneWidget);
      expect(find.text('342,4 kWh'), findsNothing);
      expect(find.text('Configurações do inversor'), findsNothing);
      await disposeScreen(tester);
    });

    testWidgets('next to a hybrid one, both are shown', (tester) async {
      final data = _stalePair();
      data['generation_devices'] = [systemGridDevice()];
      await _show(tester, data);
      expect(find.text('BATERIA'), findsNWidgets(2));
      expect(find.text('Inversor da rede'), findsOneWidget);
      expect(find.text('0 de 2 equipamentos conectados.'), findsOneWidget);
      await disposeScreen(tester);
    });
  });

  group('the colors of always', () {
    Color meterColor(WidgetTester tester) =>
        tester.widget<ChargeMeter>(find.byType(ChargeMeter).first).color;

    testWidgets('battery giving energy is red, taking it is green', (
      tester,
    ) async {
      await _show(tester, _stalePair());
      expect(meterColor(tester), const Color(0xFFE53935));
      expect(
        tester
            .widgetList<ChainLink>(find.byType(ChainLink))
            .map((link) => link.color),
        contains(const Color(0xFFE53935)),
      );
      await disposeScreen(tester);

      await _show(tester, _livePair());
      expect(meterColor(tester), const Color(0xFF00A651));
      expect(
        tester
            .widgetList<ChainLink>(find.byType(ChainLink))
            .map((link) => link.color),
        contains(const Color(0xFF00A651)),
      );
      await disposeScreen(tester);
    });

    testWidgets('sun gold, house slate, grid green, alert red', (tester) async {
      await _show(tester, _missing());
      // The wiring alert is the dark red of an alert.
      final alert = tester.widget<MarkedText>(
        find.byWidgetPredicate(
          (w) =>
              w is MarkedText &&
              w.text.startsWith('**Ligação das baterias com problema.'),
        ),
      );
      expect(alert.style?.color, const Color(0xFFA33529));
      await disposeScreen(tester);

      await _show(tester, _stalePair());
      expect(
        tester
            .widget<Icon>(find.byIcon(Icons.solar_power_outlined).first)
            .color,
        const Color(0xFFC9962B),
      );
      expect(
        tester.widget<Icon>(find.byIcon(Icons.home_outlined).first).color,
        const Color(0xFF5E7165),
      );
      await disposeScreen(tester);

      await _show(tester, _gridOnly());
      expect(
        tester
            .widget<Icon>(find.byIcon(Icons.electrical_services_outlined).last)
            .color,
        const Color(0xFF609341),
      );
      await disposeScreen(tester);
    });

    testWidgets('the dark theme lightens them', (tester) async {
      await _show(tester, _stalePair(), dark: true);
      expect(meterColor(tester), const Color(0xFFEF5350));
      await disposeScreen(tester);
      await _show(tester, _livePair(), dark: true);
      expect(meterColor(tester), const Color(0xFF2ECF79));
      await disposeScreen(tester);
    });
  });

  group('no jargon', () {
    for (final tab in ['Equipamentos', 'Diagrama', 'Detalhes']) {
      for (final (name, data) in [
        ('with battery', _stalePair()),
        ('live', _livePair()),
        ('on the grid', _gridOnly()),
        ('to register', _missing()),
      ]) {
        testWidgets('$tab, $name', (tester) async {
          await _show(tester, data, tab: tab);
          final found = [
            for (final text in allTexts(tester))
              if (_jargon.hasMatch(text)) text,
          ];
          expect(found, isEmpty, reason: 'jargon in: $found');
          await disposeScreen(tester);
        });
      }
    }

    testWidgets('the sheets of a node and of the circuits either', (
      tester,
    ) async {
      await _show(tester, _stalePair(), tab: 'Diagrama');
      await tester.tap(find.text('2 × FLA48100'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      var found = [
        for (final text in allTexts(tester))
          if (_jargon.hasMatch(text)) text,
      ];
      expect(found, isEmpty, reason: 'jargon in: $found');
      await disposeScreen(tester);

      await _show(tester, _stalePair(), tab: 'Diagrama');
      await tester.tap(find.text('Editar circuitos'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      found = [
        for (final text in allTexts(tester))
          if (_jargon.hasMatch(text)) text,
      ];
      expect(found, isEmpty, reason: 'jargon in: $found');
      await disposeScreen(tester);
    });

    test('a mode is said in words, with the code the inverter shows', () {
      final priority = plainSettingValue({
        'key': 'output_priority',
        'value': 2,
        'display': 'FV > Bateria > Rede (SBU)',
      });
      expect(priority.value, 'Solar, depois bateria, depois rede');
      expect(priority.tag, 'no inversor: SBU');
      final charging = plainSettingValue({
        'key': 'charging_priority',
        'value': 1,
        'display': 'FV e rede (SNU)',
      });
      expect(charging.value, 'Solar e rede');
      expect(charging.tag, 'no inversor: SNU');
      // What it does not know is written as the server says, without jargon.
      final other = plainSettingValue({
        'key': 'cutoff',
        'value': 20,
        'display': 'Abaixo de 20 % de SOC',
      });
      expect(other.value, 'Abaixo de 20 % de carga');
      expect(other.tag, isNull);
      expect(
        plainApiText('Só tem efeito quando a prioridade está em SBU.'),
        'Só tem efeito quando a prioridade está em '
        'solar, depois bateria, depois rede (no inversor: SBU).',
      );
    });

    testWidgets(
      'what is registered is shown, and said to be changed in Equipamentos',
      (tester) async {
        await _show(tester, _stalePair(), tab: 'Detalhes');
        expect(find.text('O que está cadastrado'), findsOneWidget);
        expect(find.text('Telhado principal'), findsOneWidget);
        expect(find.text('8 placas de 460 W'), findsOneWidget);
        expect(
          find.text(
            '2 fileiras de 4 placas · direção 0° · inclinação 20° · '
            '4,5 h de sol forte por dia',
          ),
          findsOneWidget,
        );
        expect(find.text('Total das placas'), findsOneWidget);
        expect(find.text('3,68 kW'), findsOneWidget);
        expect(find.text('2 × FLA48100'), findsOneWidget);
        expect(find.text('Banco'), findsOneWidget);
        expect(find.text('51,2 V · 100 Ah'), findsOneWidget);
        expect(find.text('10,24 kWh'), findsOneWidget);
        expect(find.text('9,73 kWh'), findsOneWidget);
        expect(find.text('Lítio-ferro-fosfato'), findsOneWidget);
        expect(find.text('44,8–57,6 V'), findsOneWidget);
        expect(find.text('6,00 kW'), findsOneWidget);
        expect(find.text('4,00 kW'), findsOneWidget);
        expect(find.textContaining('abra a aba Equipamentos'), findsOneWidget);
        expect(find.textContaining('use o site'), findsNothing);
        // Nothing to change here: no field and no button of registration.
        expect(find.textContaining('Editar placas'), findsNothing);
        expect(find.textContaining('Cadastrar'), findsNothing);
        await disposeScreen(tester);
      },
    );

    testWidgets('the list of settings writes the priority in words', (
      tester,
    ) async {
      await _show(tester, _stalePair(), tab: 'Detalhes');
      expect(find.text('Solar, depois bateria, depois rede'), findsOneWidget);
      expect(find.text('no inversor: SBU'), findsWidgets);
      expect(find.text('FV > Bateria > Rede (SBU)'), findsNothing);
      expect(
        find.text('Limites por carga (IVEM6048, bateria de lítio)'),
        findsOneWidget,
      );
      await disposeScreen(tester);
    });
  });

  group('without overflow in a phone 360 px wide', () {
    for (final dark in [false, true]) {
      for (final tab in ['Equipamentos', 'Diagrama', 'Detalhes']) {
        for (final (name, data) in [
          ('with battery', _stalePair()),
          ('live', _livePair()),
          ('on the grid', _gridOnly()),
          ('to register', _missing()),
          ('long names', _longNames()),
        ]) {
          testWidgets('$tab, $name, dark $dark', (tester) async {
            await _show(tester, data, width: 360, dark: dark, tab: tab);
            expect(tester.takeException(), isNull);
            await disposeScreen(tester);
          });
        }
      }
    }
  });

  group('the words and the numbers, apart from the screen', () {
    test('"since" says today, yesterday, the day, the day of another year', () {
      final now = DateTime(2026, 11, 26, 18, 30);
      expect(sinceText(DateTime(2026, 11, 26, 15, 4), now), 'hoje às 15:04');
      expect(sinceText(DateTime(2026, 11, 25, 17, 46), now), 'ontem às 17:46');
      expect(sinceText(DateTime(2026, 10, 14, 5, 36), now), '14/10 às 05:36');
      expect(
        sinceText(DateTime(2025, 10, 14, 5, 36), now),
        '14/10/2025 às 05:36',
      );
    });

    test('a reading is live for 90 seconds of the server clock', () {
      final now = DateTime.fromMillisecondsSinceEpoch(
        (systemServerTime * 1000).round(),
        isUtc: true,
      );
      Map<String, dynamic> at(num age, {bool online = true}) => {
        'online': online,
        'timestamp': systemServerTime - age,
      };
      expect(isLiveInverter(at(10), now), isTrue);
      expect(isLiveInverter(at(90), now), isTrue);
      expect(isLiveInverter(at(91), now), isFalse);
      expect(isLiveInverter(at(10, online: false), now), isFalse);
      expect(isLiveInverter({'online': true}, now), isFalse);
    });

    test('the facts of an inverter come from the answer and nothing else', () {
      final now = DateTime.fromMillisecondsSinceEpoch(
        (systemServerTime * 1000).round(),
        isUtc: true,
      );
      final facts = inverterFacts(systemInverter(), now);
      final sun = facts.chain.first;
      expect(sun.value, '8 placas');
      expect(sun.lines.map(plainText), [
        'Telhado principal',
        'de 460 W cada',
        '3,68 kW de placas',
      ]);
      final battery = facts.chain[2];
      expect(battery.value, '10,24');
      expect(battery.unit, 'kWh');
      expect(battery.meter, 32);
      expect(facts.hasBattery, isTrue);
      expect(facts.direction, BatteryDirection.discharging);

      // Two groups of panels, of different power: no "de ... W cada".
      final two = systemInverter();
      (two['pv_arrays'] as List).add({
        'id': 99,
        'name': 'Garagem',
        'strings': 1,
        'modules_per_string': 3,
        'module_wp': 550.0,
      });
      final mixed = inverterFacts(two, now).chain.first;
      expect(mixed.value, '11 placas');
      expect(mixed.lines.map(plainText), [
        '2 grupos de placas',
        '3,68 kW de placas',
      ]);
    });
  });
}
