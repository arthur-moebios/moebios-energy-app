import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/core/network/report_query.dart';
import 'package:moebios_mobile/core/providers.dart';
import 'package:moebios_mobile/core/theme/app_theme.dart';
import 'package:moebios_mobile/features/reports/reports_screen.dart';
import 'package:moebios_mobile/features/reports/simulations/simulation_calc.dart';
import 'package:moebios_mobile/features/reports/simulations/simulation_models.dart';
import 'package:moebios_mobile/features/reports/simulations/simulation_report.dart';

import 'day_timeline_overrides.dart';
import 'support.dart';

/// Words the owner does not want on a screen made for people who are not
/// technicians, and hours written like "09:00".
final _forbidden = RegExp(
  r'Complementar|Madrugada|\bNoite\b|\bSoC\b|\bBMS\b|bypass|\bFV\b|\bPV\b|kWp|\bWp\b|irradi|eficiência|\bDC\b|\bAC\b|\bCC\b|\bCA\b|\bDoD\b|ciclo|cobertura|arranjo|string|MPPT|\b\d{1,2}:00\b',
);

/// The report of one inverter with what was chosen on the screen, as the
/// screen keeps it.
class _Harness extends StatefulWidget {
  const _Harness({
    required this.report,
    this.inverterId = 1,
    this.count = '',
    this.hours = '16',
    this.watts = 460,
    this.simRecharge = false,
    this.planRecharge = true,
  });

  final Map<String, dynamic> report;
  final int? inverterId;
  final String count;
  final String hours;
  final int watts;
  final bool simRecharge;
  final bool planRecharge;

  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> {
  late String count = widget.count;
  late bool sim = widget.simRecharge;
  late bool plan = widget.planRecharge;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.all(20),
    child: SimulationReport(
      report: widget.report,
      inputs: SimulationInputs(
        inverterId: widget.inverterId,
        countRaw: count,
        panelWatts: widget.watts,
        simRecharge: sim,
        planRecharge: plan,
        hoursRaw: widget.hours,
      ),
      onSimRecharge: (value) => setState(() => sim = value),
      onPlanRecharge: (value) => setState(() => plan = value),
      onCount: (value) => setState(() => count = value),
    ),
  );
}

Future<void> _pump(
  WidgetTester tester,
  String fixtureName, {
  int? inverterId = 1,
  String count = '',
  String hours = '16',
  int watts = 460,
  bool simRecharge = false,
  bool planRecharge = true,
  ThemeData? theme,
  Map<String, dynamic>? report,
  double width = 390,
}) async {
  useNarrowPhone(tester, width: width, height: 9000);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: theme ?? AppTheme.light(),
      home: Scaffold(
        body: _Harness(
          report: report ?? fixture(fixtureName),
          inverterId: inverterId,
          count: count,
          hours: hours,
          watts: watts,
          simRecharge: simRecharge,
          planRecharge: planRecharge,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _openSources(WidgetTester tester) async {
  final fold = find.byKey(const ValueKey('simulation-sources'));
  await tester.ensureVisible(fold);
  await tester.tap(
    find.descendant(of: fold, matching: find.byType(ExpansionTile)),
  );
  await tester.pumpAndSettle();
}

Iterable<String> _allText(WidgetTester tester) => tester
    .widgetList<Text>(find.byType(Text))
    .map((text) => text.data ?? text.textSpan?.toPlainText() ?? '');

SimulationModel _model(
  String fixtureName, {
  int? inverterId = 1,
  String count = '',
  String hours = '16',
  int watts = 460,
  bool simRecharge = false,
  bool planRecharge = true,
}) => SimulationModel.fromReport(
  fixture(fixtureName),
  SimulationInputs(
    inverterId: inverterId,
    countRaw: count,
    panelWatts: watts,
    simRecharge: simRecharge,
    planRecharge: planRecharge,
    hoursRaw: hours,
  ),
)!;

void main() {
  setUpAll(initPtBr);

  group('the accounts over the answer', () {
    test('the panels recommended for the consumption of the sun hours', () {
      final m = _model('simulation_127v.json');
      expect(m.sol.state, SolarState.ok);
      expect(m.sol.inverterName, '127v');
      expect(m.sol.panelCount, 3);
      expect(m.sol.panelCountInput, isNull);
      expect(m.sol.generatedKwh, closeTo(4.5816, 1e-9));
      expect(m.sol.daytimeUse, 3.7);
      expect(m.sol.stages, hasLength(1));
      expect(m.sol.today.count, 8);
      expect(m.sol.today.kwh, 12.22);
    });

    test('with the recharge: the second goal and the bank', () {
      final m = _model('simulation_127v.json', simRecharge: true);
      expect(m.sol.panelCount, 9);
      expect(m.sol.stages.map((s) => s.modules), [3, 9]);
      expect(m.sol.rechargeSolarKwh, closeTo(9.728, 1e-9));
      expect(m.sol.minimumSocPercent, 5);
      expect(m.sol.maximumChargeCurrent, 100);
    });

    test('a typed number of panels, in or out of the limits', () {
      expect(_model('simulation_127v.json', count: '12').sol.panelCount, 12);
      expect(
        _model('simulation_127v.json', count: '0').sol.state,
        SolarState.count,
      );
      expect(
        _model('simulation_127v.json', count: '201').sol.state,
        SolarState.count,
      );
    });

    test('the bank, by the sun hour by hour of the server', () {
      final m = _model('simulation_127v.json');
      expect(m.need!.requiredModules, 10);
      expect(m.need!.dayOnlyModules, 3);
      expect(m.need!.autonomyHours, closeTo(14.075884244372991, 1e-9));
      expect(hoursDurationText(m.need!.autonomyHours), '14 h 5 min');
      expect(m.need!.extraBatteryCount, 1);
    });

    test('hours the bank has to last: typed text, 1 to 48, 16 when empty', () {
      expect(
        _model('simulation_127v.json', hours: '24').inputs.targetHours,
        24,
      );
      expect(_model('simulation_127v.json', hours: '').inputs.targetHours, 16);
      expect(_model('simulation_127v.json', hours: 'x').inputs.targetHours, 16);
      expect(_model('simulation_127v.json', hours: '0').inputs.targetHours, 16);
      expect(
        _model('simulation_127v.json', hours: '99').inputs.targetHours,
        48,
      );
      expect(_model('simulation_127v.json', hours: '-3').inputs.targetHours, 1);
    });

    test('the whole plant adds the inverters, the banks stay apart', () {
      final m = _model('simulation_plant.json', inverterId: null);
      expect(m.plantSim!.modules, 17);
      expect(m.plantSim!.banks, hasLength(2));
      expect(m.sol.state, SolarState.pick);
    });
  });

  group('Simulações', () {
    testWidgets('E se eu mudar as placas?: what the panels give', (
      tester,
    ) async {
      await _pump(tester, 'simulation_127v.json');
      expect(find.text('E se eu mudar as placas?'), findsOneWidget);
      expect(
        find.text(
          '127v: 3 placas de 460 W · 1,38 kW de placas (quantidade recomendada)',
        ),
        findsOneWidget,
      );
      expect(find.text('Energia estimada das placas'), findsOneWidget);
      expect(find.text('4,58'), findsOneWidget);
      expect(
        find.text('Estimativa com as instaladas hoje: 12,22 kWh'),
        findsOneWidget,
      );
      expect(find.text('Consumo das horas de sol atendido'), findsOneWidget);
      expect(find.text('3,70'), findsOneWidget);
      expect(find.text('de 3,70 kWh'), findsOneWidget);
      expect(find.text('Média de 6 dias dos últimos 7 dias'), findsOneWidget);
      expect(find.text('Sobra para a bateria'), findsOneWidget);
      expect(find.text('0,88'), findsOneWidget);
      expect(
        find.text(
          'Ligue “Contar a recarga da bateria” para ver se o banco enche.',
        ),
        findsOneWidget,
      );
      expect(find.text('As placas'), findsOneWidget);
      expect(find.text('Na simulação: 3 das 8 instaladas'), findsOneWidget);
      expect(
        find.text('A simulação tem menos placas do que as 8 instaladas.'),
        findsOneWidget,
      );
      expect(find.text('Quanto as placas gerariam por dia'), findsOneWidget);
      expect(find.text('Instaladas hoje'), findsOneWidget);
      expect(find.text('Simulado'), findsOneWidget);
      expect(find.text('12,22 kWh'), findsOneWidget);
      expect(find.text('4,58 kWh'), findsOneWidget);
      expect(find.text('Consumo das horas de sol 3,70 kWh'), findsOneWidget);
      expect(
        find.text(
          'Estimativa pela média de sol deste mês. Não é a geração medida pelo inversor.',
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('Quantas placas bastam?: the goal reached and "Em simulação"', (
      tester,
    ) async {
      await _pump(tester, 'simulation_127v.json');
      expect(find.text('Quantas placas bastam?'), findsOneWidget);
      expect(find.text('Só o consumo das horas de sol'), findsOneWidget);
      expect(find.text('Os 3,70 kWh medidos entre 10h e 16h.'), findsOneWidget);
      expect(find.text('Alcançado'), findsOneWidget);
      expect(find.text('1,38 kW de placas · 4,58 kWh por dia'), findsOneWidget);
      expect(
        find.text('Já alcança com a quantidade simulada.'),
        findsOneWidget,
      );
      expect(find.text('Em simulação'), findsOneWidget);
    });

    testWidgets('with the recharge: two goals, the bank fills', (tester) async {
      await _pump(tester, 'simulation_127v.json', simRecharge: true);
      expect(
        find.text(
          '127v: 9 placas de 460 W · 4,14 kW de placas (quantidade recomendada)',
        ),
        findsOneWidget,
      );
      expect(find.text('13,74'), findsOneWidget);
      expect(find.text('10,04'), findsOneWidget);
      expect(
        find.text('Dá para encher a bateria (pede 9,73 kWh, de 5% a 100%)'),
        findsOneWidget,
      );
      expect(
        find.text('O consumo e encher a bateria até 100%'),
        findsOneWidget,
      );
      expect(
        find.text(
          'Mais 9,73 kWh das placas para guardar 9,73 kWh, partindo da reserva de 5%.',
        ),
        findsOneWidget,
      );
      expect(find.text('Alcançado'), findsNWidgets(2));
      expect(
        find.text('Consumo mais encher a bateria 13,43 kWh'),
        findsOneWidget,
      );
    });

    testWidgets('fewer panels: a goal is missed and can be simulated', (
      tester,
    ) async {
      await _pump(
        tester,
        'simulation_127v.json',
        simRecharge: true,
        count: '5',
      );
      expect(
        find.text('127v: 5 placas de 460 W · 2,30 kW de placas'),
        findsOneWidget,
      );
      expect(find.text('Alcançado'), findsOneWidget);
      expect(find.text('Meta'), findsOneWidget);
      expect(find.text('Faltam 4 placas na simulação.'), findsOneWidget);
      expect(
        find.text(
          'Não chega para encher a bateria (pede 9,73 kWh, de 5% a 100%)',
        ),
        findsOneWidget,
      );

      // "Simular com 9 placas" puts 9 in the simulation.
      await tester.ensureVisible(
        find.byKey(const ValueKey('simulation-simulate-2')),
      );
      await tester.tap(find.text('Simular com 9 placas'));
      await tester.pumpAndSettle();
      expect(find.text('Faltam 4 placas na simulação.'), findsNothing);
      expect(find.text('Em simulação'), findsOneWidget);
      expect(
        find.text('127v: 9 placas de 460 W · 4,14 kW de placas'),
        findsOneWidget,
      );
    });

    testWidgets('more panels than are installed are new ones', (tester) async {
      await _pump(tester, 'simulation_127v.json', count: '10');
      expect(find.text('Já instaladas 8'), findsOneWidget);
      expect(find.text('Novas +2'), findsOneWidget);
    });

    testWidgets('another power of panel: today and the simulation differ', (
      tester,
    ) async {
      await _pump(tester, 'simulation_127v.json', watts: 700);
      expect(
        find.text(
          'Hoje há 8 placas de 460 W; na simulação, todas são de 700 W.',
        ),
        findsOneWidget,
      );
      expect(find.text('Simuladas 2'), findsOneWidget);
    });

    testWidgets('a number of panels out of the limits says so', (tester) async {
      await _pump(tester, 'simulation_127v.json', count: '201');
      expect(find.text('Quantidade de placas fora do limite'), findsOneWidget);
      expect(
        find.textContaining('número inteiro entre 1 e 200'),
        findsOneWidget,
      );
    });

    testWidgets(
      'Quantas placas dariam conta?: the consumption and the panels',
      (tester) async {
        await _pump(tester, 'simulation_127v.json');
        expect(find.text('Quantas placas dariam conta?'), findsOneWidget);
        expect(
          find.text('127v · pelo consumo e pelo sol de cada hora'),
          findsOneWidget,
        );
        expect(find.text('Depois do consumo, até 100%'), findsOneWidget);
        expect(find.text('3,63 kWh'), findsOneWidget);
        expect(find.text('11,19 kWh'), findsOneWidget);
        expect(
          find.text(
            'das 10h às 16h · média de 7 dias completos · 100% das leituras',
          ),
          findsOneWidget,
        );
        expect(find.text('Placas que dariam conta'), findsOneWidget);
        expect(find.text('3 placas de 460 W'), findsWidgets);
        expect(find.text('10 placas de 460 W'), findsOneWidget);
        expect(find.text('só para o consumo das horas de sol'), findsOneWidget);
        expect(
          find.text(
            'para o consumo e para encher a bateria · 4,52 kW de placas',
          ),
          findsOneWidget,
        );
        expect(
          find.text(
            'Energia a gerar por dia: 16,59 kWh, dos quais 9,73 kWh para encher a bateria.',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets('without the recharge only the consumption is counted', (
      tester,
    ) async {
      await _pump(tester, 'simulation_127v.json', planRecharge: false);
      expect(find.text('10 placas de 460 W'), findsNothing);
      expect(
        find.text('só para o consumo das horas de sol · 1,37 kW de placas'),
        findsOneWidget,
      );
      expect(find.text('Energia a gerar por dia: 3,63 kWh.'), findsOneWidget);
    });

    testWidgets('the switch of this card counts or leaves out the recharge', (
      tester,
    ) async {
      await _pump(tester, 'simulation_127v.json');
      final toggle = find.byType(Switch).last;
      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(find.text('10 placas de 460 W'), findsNothing);
      await tester.tap(find.byType(Switch).last);
      await tester.pumpAndSettle();
      expect(find.text('10 placas de 460 W'), findsOneWidget);
    });

    testWidgets('A bateria aguenta?: how long, against the goal', (
      tester,
    ) async {
      await _pump(tester, 'simulation_127v.json');
      expect(find.text('A bateria aguenta?'), findsOneWidget);
      expect(
        find.text('127v · quanto tempo o banco segura a casa no resto do dia'),
        findsOneWidget,
      );
      expect(find.text('Autonomia do banco'), findsOneWidget);
      expect(find.text('14 h 5 min'), findsOneWidget);
      expect(
        find.text('com o consumo médio do resto do dia (622 W)'),
        findsOneWidget,
      );
      expect(find.text('Abaixo da meta de 16 h'), findsOneWidget);
      expect(find.text('meta 16 h'), findsOneWidget);
      expect(find.text('Quanto de bateria a meta pede'), findsOneWidget);
      expect(find.text('Banco de hoje'), findsOneWidget);
      expect(find.text('2 baterias'), findsOneWidget);
      expect(find.text('10,24 kWh'), findsWidgets);
      expect(find.text('Para 16 h'), findsOneWidget);
      expect(find.text('o que a meta pede'), findsOneWidget);
      expect(find.text('11,64 kWh'), findsOneWidget);
      expect(find.text('Faltam cerca de 1,40 kWh no banco.'), findsOneWidget);
      expect(find.text('Já instaladas 2'), findsOneWidget);
      expect(find.text('A mais +1'), findsOneWidget);
      expect(
        find.text(
          'Aproximadamente 1 bateria a mais, 3 no total, de até 15 possíveis.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('a shorter goal is met', (tester) async {
      await _pump(tester, 'simulation_127v.json', hours: '8');
      expect(find.text('Atende a meta de 8 h'), findsOneWidget);
      expect(find.text('meta 8 h'), findsOneWidget);
      expect(
        find.text('A capacidade cadastrada atende à meta.'),
        findsOneWidget,
      );
      expect(find.textContaining('Faltam cerca de'), findsNothing);
    });

    testWidgets('another inverter: its panels and its bank', (tester) async {
      await _pump(tester, 'simulation_220v.json', inverterId: 2);
      expect(find.textContaining('220v: 1 placa de 460 W'), findsOneWidget);
      expect(find.text('Atende a meta de 16 h'), findsOneWidget);
    });

    testWidgets('the premises are folded: where each number comes from', (
      tester,
    ) async {
      await _pump(tester, 'simulation_127v.json', simRecharge: true);
      expect(find.text('De onde vêm esses números'), findsOneWidget);
      expect(find.text('Sol deste mês'), findsNothing);
      await _openSources(tester);
      expect(find.text('Consumo'), findsOneWidget);
      expect(find.text('Sol deste mês'), findsOneWidget);
      expect(
        find.textContaining(
          'Neste mês cada kW de placas rende 3,32 kWh por dia',
        ),
        findsOneWidget,
      );
      expect(
        find.textContaining('Uma placa de 460 W rende 1,53 kWh por dia'),
        findsOneWidget,
      );
      expect(find.text('Quantas placas'), findsOneWidget);
      expect(find.text('Encher a bateria'), findsOneWidget);
      expect(find.text('Placas pelo sol hora a hora'), findsOneWidget);
      expect(find.text('Bateria'), findsOneWidget);
      expect(find.text('Por que duas contas de placas?'), findsOneWidget);
      expect(find.text('Limites'), findsOneWidget);
      expect(
        find.textContaining('Limite de recarga: 100 A, cerca de 5,12 kW.'),
        findsOneWidget,
      );
    });

    testWidgets(
      'the 6,86 kWh of the hours with sun are explained, not mislabelled',
      (tester) async {
        await _pump(tester, 'simulation_127v.json');
        // The card says only what the website says; no 6,86 kWh "of the sun
        // hours" next to the 3,63 kWh of the sun hours chosen.
        expect(find.textContaining('6,86'), findsNothing);
        await _openSources(tester);
        expect(
          find.textContaining(
            'Somando o consumo médio de todas as horas com luz do sol (das 6h às 18h) dá 6,86 kWh. É mais do que o consumo das horas de sol escolhidas',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets('without the recharge that consumption is not in the account', (
      tester,
    ) async {
      await _pump(tester, 'simulation_127v.json', planRecharge: false);
      await _openSources(tester);
      expect(find.textContaining('Somando o consumo médio'), findsNothing);
    });

    testWidgets('the whole plant: the total of panels, the banks', (
      tester,
    ) async {
      await _pump(tester, 'simulation_plant.json', inverterId: null);
      expect(find.text('Escolha um inversor'), findsOneWidget);
      expect(
        find.text('Soma de todos os inversores da planta'),
        findsOneWidget,
      );
      expect(find.text('Placas da planta inteira'), findsOneWidget);
      expect(find.text('17 placas de 460 W'), findsOneWidget);
      expect(
        find.text('7,62 kW de placas · para o consumo e para encher os bancos'),
        findsOneWidget,
      );
      expect(
        find.text(
          'É a soma das contas de cada inversor. Cada banco continua independente.',
        ),
        findsOneWidget,
      );
      expect(find.text('Um banco por inversor'), findsOneWidget);
      expect(
        find.text('Banco ainda não confirmado, sem capacidade calculada.'),
        findsNothing,
      );
      expect(
        find.text(
          '2 × FLA48100 · 10,24 kWh no total · 9,73 kWh que dá para usar',
        ),
        findsNWidgets(2),
      );
    });

    testWidgets('nothing to go on yet says what is missing', (tester) async {
      await _pump(tester, 'simulation_no_data.json');
      expect(
        find.text('Ainda sem média de consumo deste inversor'),
        findsOneWidget,
      );
      expect(
        find.text(
          'Faltam dias com pelo menos 95% das leituras entre 10h e 16h.',
        ),
        findsOneWidget,
      );
      expect(find.text('Ainda sem média do resto do dia'), findsOneWidget);
      expect(
        find.text('Faltam dados de consumo ou de sol para estimar as placas.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('an inverter with no bank registered', (tester) async {
      await _pump(tester, 'simulation_no_battery.json', simRecharge: true);
      expect(
        find.text('Este inversor ainda não tem baterias cadastradas'),
        findsOneWidget,
      );
      expect(
        find.text(
          'Cadastre as baterias deste inversor para calcular a recarga.',
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          'Confirme a ligação das baterias deste inversor para incluir a recarga.',
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('a plant with no inverter with battery explains it', (
      tester,
    ) async {
      await _pump(tester, 'growatt_report.json');
      expect(
        find.text('Esta planta não tem inversor com bateria'),
        findsOneWidget,
      );
      expect(
        find.textContaining(
          'Logo abaixo está a geração do equipamento ligado à rede',
        ),
        findsOneWidget,
      );
    });

    for (final dark in [false, true]) {
      for (final name in const [
        'simulation_127v.json',
        'simulation_220v.json',
        'simulation_no_data.json',
        'simulation_no_battery.json',
        'simulation_plant.json',
      ]) {
        for (final recharge in [true, false]) {
          testWidgets(
            '$name has no technical words, recharge $recharge, ${dark ? 'dark' : 'light'}',
            (tester) async {
              await _pump(
                tester,
                name,
                inverterId: name == 'simulation_plant.json'
                    ? null
                    : (name == 'simulation_220v.json' ? 2 : 1),
                simRecharge: recharge,
                planRecharge: recharge,
                theme: dark ? AppTheme.dark() : AppTheme.light(),
              );
              await _openSources(tester);
              expect(_allText(tester).where(_forbidden.hasMatch), isEmpty);
              expect(tester.takeException(), isNull);
            },
          );
        }
      }
    }
  });

  group('the choices of Simulações', () {
    final queries = <ReportQuery>[];

    Map<String, dynamic> dashboard(String first, String second) {
      final data = fixture('hybrid_dashboard.json');
      final list = (data['inverters'] as List).cast<Map<String, dynamic>>();
      list[0]['nickname'] = first;
      list[1]['nickname'] = second;
      return data;
    }

    Future<void> pump(
      WidgetTester tester, {
      String first = '127v',
      String second = '220v',
    }) async {
      useNarrowPhone(tester, width: 900, height: 14000);
      addTearDown(tester.view.reset);
      queries.clear();
      await tester.pumpWidget(
        app(
          const ReportsScreen(),
          overrides: [
            ...dayTimelineStandIn(),
            ...averagePeriodStandIn(),
            ...batteryViewStandIn(),
            selectedPlantProvider.overrideWith(() => FixedPlant(1)),
            dashboardProvider(1)
                .overrideWith((ref) async => dashboard(first, second)),
            energyReportProvider.overrideWith((ref, query) async {
              queries.add(query);
              final data = fixture(switch (query.inverterId) {
                2 => 'simulation_220v.json',
                null => 'simulation_plant.json',
                _ => 'simulation_127v.json',
              });
              final names = (data['inverters'] as List)
                  .cast<Map<String, dynamic>>();
              names[0]['nickname'] = first;
              names[1]['nickname'] = second;
              final list =
                  ((data['planning_summary'] as Map)['inverters'] as List)
                      .cast<Map<String, dynamic>>();
              list[0]['name'] = first;
              list[1]['name'] = second;
              return data;
            }),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Simulações'));
      await tester.pumpAndSettle();
    }

    testWidgets('opens on the first inverter and asks for the last 7 days', (
      tester,
    ) async {
      await pump(tester);
      expect(queries.last.scale, 'day');
      expect(queries.last.days, 7);
      expect(queries.last.inverterId, 1);
      expect(find.text('E se eu mudar o sistema?'), findsOneWidget);
      expect(find.text('Qual inversor'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('simulation-inverters')),
        findsOneWidget,
      );
      expect(find.text('Planta inteira'), findsOneWidget);
      expect(find.text('Quantas placas ao todo'), findsOneWidget);
      expect(find.text('3 recomendadas'), findsOneWidget);
      expect(
        find.text(
          'Hoje há 8 placas instaladas. Vazio usa a quantidade recomendada.',
        ),
        findsOneWidget,
      );
      expect(find.text('Potência de cada placa'), findsOneWidget);
      expect(find.text('Vale também para a aba Planejamento.'), findsOneWidget);
      expect(find.text('Horas que a bateria deve aguentar'), findsOneWidget);
      expect(find.text('Com o consumo do resto do dia.'), findsOneWidget);
      expect(
        find.text(
          'Horas de sol: das 10h às 16h · Resto do dia: das 16h às 10h da manhã seguinte (18 horas)',
        ),
        findsOneWidget,
      );
      expect(find.text('Visualização'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the steps and the typed number change the simulation', (
      tester,
    ) async {
      await pump(tester);
      final asked = queries.length;
      // "+" starts from the recommended number.
      await tester.tap(find.byKey(const ValueKey('simulation-more')));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('127v: 4 placas de 460 W · 1,84 kW de placas'),
        findsOneWidget,
      );
      expect(find.text('Usar a recomendada'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('simulation-less')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('simulation-less')));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('127v: 2 placas de 460 W · 0,92 kW de placas'),
        findsOneWidget,
      );

      // Typing a number.
      await tester.enterText(
        find.byKey(const ValueKey('simulation-count')),
        '10',
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining('127v: 10 placas de 460 W · 4,60 kW de placas'),
        findsOneWidget,
      );
      expect(find.text('Novas +2'), findsOneWidget);

      // Back to the recommended number.
      await tester.tap(find.byKey(const ValueKey('simulation-auto')));
      await tester.pumpAndSettle();
      expect(find.textContaining('(quantidade recomendada)'), findsOneWidget);
      // None of this asks the server again.
      expect(queries, hasLength(asked));
    });

    testWidgets('the hours the bank has to last', (tester) async {
      await pump(tester);
      expect(find.text('Abaixo da meta de 16 h'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('simulation-hours')),
        '8',
      );
      await tester.pumpAndSettle();
      expect(find.text('Atende a meta de 8 h'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('simulation-hours')),
        '30',
      );
      await tester.pumpAndSettle();
      expect(find.text('Abaixo da meta de 30 h'), findsOneWidget);
      // Empty is 16.
      await tester.enterText(
        find.byKey(const ValueKey('simulation-hours')),
        '',
      );
      await tester.pumpAndSettle();
      expect(find.text('Abaixo da meta de 16 h'), findsOneWidget);
    });

    testWidgets('another inverter, the whole plant and back', (tester) async {
      await pump(tester);
      Finder inPicker(String text) => find.descendant(
        of: find.byKey(const ValueKey('simulation-inverters')),
        matching: find.text(text),
      );
      await tester.tap(inPicker('220v'));
      await tester.pumpAndSettle();
      expect(queries.last.inverterId, 2);
      await tester.tap(inPicker('Planta inteira'));
      await tester.pumpAndSettle();
      expect(queries.last.inverterId, isNull);
      expect(
        find.text('Soma de todos os inversores da planta'),
        findsOneWidget,
      );
      expect(find.text('Placas da planta inteira'), findsOneWidget);
      await tester.tap(inPicker('127v'));
      await tester.pumpAndSettle();
      expect(queries.last.inverterId, 1);
    });

    testWidgets('the power of a panel changes the count, not the question', (
      tester,
    ) async {
      await pump(tester);
      final asked = queries.length;
      await tester.tap(find.byKey(const ValueKey('simulation-watts-460')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('700 W').last);
      await tester.pumpAndSettle();
      expect(queries, hasLength(asked));
      expect(find.textContaining('127v: 2 placas de 700 W'), findsOneWidget);
    });

    testWidgets('the hours are changed in Planejamento', (tester) async {
      await pump(tester);
      await tester.tap(find.text('Mudar em Planejamento'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Planejamento'))
            .selected,
        isTrue,
      );
    });

    testWidgets('a name that does not fit the buttons is picked from a list', (
      tester,
    ) async {
      const long = 'Inversor da casa de cima, no segundo bloco';
      await pump(tester, first: long);
      expect(find.byKey(const ValueKey('simulation-inverters')), findsNothing);
      final field = find.byKey(const ValueKey('simulation-inverter-1'));
      expect(field, findsOneWidget);
      expect(find.text(long), findsWidgets);

      await tester.tap(field);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Planta inteira'));
      await tester.pumpAndSettle();
      expect(queries.last.inverterId, isNull);
      await tester.tap(find.byKey(const ValueKey('simulation-inverter--1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('220v').last);
      await tester.pumpAndSettle();
      expect(queries.last.inverterId, 2);
      expect(tester.takeException(), isNull);
    });
  });
}
