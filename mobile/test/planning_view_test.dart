import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/core/network/report_query.dart';
import 'package:moebios_mobile/core/providers.dart';
import 'package:moebios_mobile/core/theme/app_theme.dart';
import 'package:moebios_mobile/features/reports/planning/planning_cards.dart';
import 'package:moebios_mobile/features/reports/planning/planning_charts.dart';
import 'package:moebios_mobile/features/reports/planning/planning_controls.dart';
import 'package:moebios_mobile/features/reports/planning/planning_models.dart';
import 'package:moebios_mobile/features/reports/planning/planning_report.dart';
import 'package:moebios_mobile/features/reports/reports_screen.dart';

import 'day_timeline_overrides.dart';
import 'support.dart';

/// Words the owner does not want on a screen made for people who are not
/// technicians (the old window vocabulary, electrical jargon).
final _forbidden = RegExp(
  r'Complementar|Madrugada|\bNoite\b|\bSoC\b|\bBMS\b|bypass|\bFV\b|\bPV\b|kWp|\bWp\b|irradi|eficiência|\bDC\b|\bAC\b|\bCC\b|\bCA\b|\bDoD\b|ciclo|cobertura|arranjo|string|MPPT|\b\d{1,2}:00\b',
);

Future<void> _pump(
  WidgetTester tester, {
  String fixtureName = 'planning_week.json',
  int? inverterId = 1,
  int moduleWp = 460,
  ThemeData? theme,
  Map<String, dynamic>? report,
  double width = 390,
}) async {
  useNarrowPhone(tester, width: width, height: 6000);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: theme ?? AppTheme.light(),
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: PlanningReport(
            report: report ?? fixture(fixtureName),
            inverterId: inverterId,
            moduleWp: moduleWp,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// Taps the plot at [fraction] of its days (0 = first, 1 = last).
Future<void> _tapPlot(WidgetTester tester, double fraction) async {
  final rect = tester.getRect(find.byKey(const ValueKey('planning-plot')));
  await tester.tapAt(
    Offset(
      rect.left + planningPlotLeft + (rect.width - planningPlotLeft) * fraction,
      rect.center.dy,
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _openFolds(WidgetTester tester) async {
  for (final key in const [
    ValueKey('planning-table'),
    ValueKey('planning-sources'),
  ]) {
    final fold = find.byKey(key);
    if (fold.evaluate().isNotEmpty) {
      await tester.ensureVisible(fold);
      await tester.tap(
        find.descendant(of: fold, matching: find.byType(ExpansionTile)),
      );
      await tester.pumpAndSettle();
    }
  }
}

Iterable<String> _allText(WidgetTester tester) => tester
    .widgetList<Text>(find.byType(Text))
    .map((text) => text.data ?? text.textSpan?.toPlainText() ?? '');

Map<String, dynamic> _scenario(
  Map<String, dynamic> report,
  int inverter,
  String date,
) {
  final summary = report['planning_summary'] as Map<String, dynamic>;
  final item = (summary['inverters'] as List)
      .cast<Map<String, dynamic>>()
      .firstWhere((i) => i['inverter_id'] == inverter);
  final day = (item['daily_periods'] as List)
      .cast<Map<String, dynamic>>()
      .firstWhere((d) => d['date'] == date);
  return day['solar_scenario'] as Map<String, dynamic>;
}

void main() {
  setUpAll(initPtBr);

  group('the numbers come from the summary', () {
    test('whole panels: rounded up, never one more for an exact division', () {
      expect(wholePanelCount(1.93), 2);
      expect(wholePanelCount(2.0000000001), 2);
      expect(wholePanelCount(2.4), 3);
      expect(wholePanelCount(0), 0);
      expect(panelCount(1.37, 710), 2);
      expect(panelCount(4.9, 710), 7);
      expect(panelCount(null, 710), isNull);
      expect(panelCount(1.2, null), isNull);
    });

    test('a week of one inverter', () {
      final report = fixture('planning_week.json');
      final model = PlanningModel.fromReport(
        report,
        inverterId: 1,
        panelWatts: 460,
      )!;
      expect(model.plant, isFalse);
      expect(model.who, '127v');
      expect(model.days, hasLength(7));
      expect(model.sunText, '10h às 16h');
      expect(model.restText, '16h às 10h');
      expect(model.restHours, 18);
      expect(
        model.windowsText,
        'Horas de sol: das 10h às 16h · Resto do dia: das 16h às 10h da manhã seguinte (18 horas)',
      );
      // The windows of the answer say the same sentence.
      expect(planningWindowsOf(report), model.windowsText);
      expect(planningWindowsOf(null), isNull);
      expect(planningWindowsOf(<String, dynamic>{}), isNull);
      // The last day is still running, so the last complete one is the pick.
      expect(model.days.last.isFinal, isFalse);
      expect(model.defaultDate, '2026-11-26');
      expect(model.sun.days, 7);
      expect(model.rest.days, 6);
      final day = model.dayOf('2026-11-26')!;
      final scenario = _scenario(report, 1, '2026-11-26');
      expect(
        model.needOf(day).forConsumption,
        panelCount(scenario['day_window_minimum_kwp'], 460),
      );
      expect(
        model.needOf(day).withRecharge,
        panelCount(scenario['minimum_kwp_with_battery_recharge'], 460),
      );
      // The day that has not ended gives no number for the recharge.
      expect(model.needOf(model.days.last).withRecharge, isNull);
    });

    test('the whole plant uses the consolidated numbers', () {
      final model = PlanningModel.fromReport(
        fixture('planning_week.json'),
        inverterId: null,
        panelWatts: 460,
      )!;
      expect(model.plant, isTrue);
      expect(model.who, 'Soma dos inversores da planta');
      expect(model.days, hasLength(7));
    });

    test('a quality line for every case', () {
      expect(const PlanningPart().quality.text, 'sem leituras');
      expect(
        const PlanningPart(kwh: 1, coverage: 100, complete: true).quality.text,
        'dados completos',
      );
      expect(
        const PlanningPart(kwh: 1, coverage: 80, complete: true).quality.text,
        'leituras parciais (80%)',
      );
      expect(
        const PlanningPart(kwh: 1, coverage: 62).quality.text,
        'ainda em andamento (62%)',
      );
    });
  });

  group('Planejamento', () {
    testWidgets(
      'the consumption, the chart and the panels of the last full day',
      (tester) async {
        final report = fixture('planning_week.json');
        await _pump(tester, report: report);

        expect(find.text('Quanto a casa consome'), findsOneWidget);
        expect(find.text('127v, por dia · em kWh'), findsOneWidget);
        expect(find.text('das 10h às 16h'), findsOneWidget);
        expect(find.text('das 16h às 10h da manhã seguinte'), findsOneWidget);
        expect(find.text('média de 7 dias completos'), findsOneWidget);
        expect(find.text('média de 6 dias completos'), findsOneWidget);
        expect(find.text('Média dos dias completos'), findsOneWidget);
        expect(find.text('Dia incompleto'), findsOneWidget);

        // The last day that is over is picked: its numbers and its panels.
        expect(find.text('qui, 26 de nov.'), findsOneWidget);
        expect(find.text('dados completos'), findsOneWidget);
        expect(find.text('Quantas placas dariam conta?'), findsOneWidget);
        expect(
          find.text('Para qui, 26 de nov. · placas de 460 W'),
          findsOneWidget,
        );
        final scenario = _scenario(report, 1, '2026-11-26');
        final first = panelCount(scenario['day_window_minimum_kwp'], 460)!;
        final second = panelCount(
          scenario['minimum_kwp_with_battery_recharge'],
          460,
        )!;
        expect(
          find.text('$first ${panelUnit(first)} de 460 W'),
          findsOneWidget,
        );
        expect(
          find.text('$second ${panelUnit(second)} de 460 W'),
          findsOneWidget,
        );
        expect(find.text('só para o consumo das horas de sol'), findsOneWidget);
        expect(
          find.text('para o consumo e para recarregar a bateria'),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('planning-panel-row')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'a day that is not over says why it stays out of the averages',
      (tester) async {
        await _pump(tester);
        await _tapPlot(tester, 6.5 / 7);
        expect(find.text('sex, 27 de nov.'), findsOneWidget);
        expect(find.text('dia incompleto'), findsOneWidget);
        expect(
          find.text(
            'Resto do dia: ainda em andamento (62%). Fica de fora das médias.',
          ),
          findsOneWidget,
        );
        expect(
          find.text(
            'Aguardando leituras completas das horas de sol para estimar a recarga da bateria.',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets('the whole plant has the consumption but no panels', (
      tester,
    ) async {
      await _pump(tester, inverterId: null);
      expect(
        find.text('Soma dos inversores da planta, por dia · em kWh'),
        findsOneWidget,
      );
      expect(
        find.textContaining(
          'O cálculo de placas é feito inversor por inversor',
        ),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('planning-calc-link')), findsNothing);
      await _openFolds(tester);
      expect(
        find.byKey(const ValueKey('planning-calc-2026-11-26')),
        findsNothing,
      );
      expect(find.text('Recarga da bateria'), findsNothing);
    });

    testWidgets('thirty days: a label every fifth day, the panels in a row', (
      tester,
    ) async {
      await _pump(tester, fixtureName: 'planning_month.json');
      expect(find.text('média de 30 dias completos'), findsOneWidget);
      expect(find.text('média de 29 dias completos'), findsOneWidget);
      await _tapPlot(tester, 0.02);
      expect(find.text('qui, 29 de out.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('more panels than fit are counted at the end of the row', (
      tester,
    ) async {
      useNarrowPhone(tester, width: 390);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        app(
          const PanelRow(need: PanelNeed(forConsumption: 3, withRecharge: 20)),
        ),
      );
      expect(find.text('+6'), findsOneWidget);
    });

    testWidgets('"Ver cálculos": the day of one inverter, step by step', (
      tester,
    ) async {
      await _pump(tester);
      await tester.tap(find.byKey(const ValueKey('planning-calc-link')));
      await tester.pumpAndSettle();

      expect(find.text('CÁLCULOS DO DIA'), findsOneWidget);
      expect(find.text('26 de nov. de 2026'), findsOneWidget);
      expect(find.text('Consumo medido'), findsOneWidget);
      expect(find.text('Placas para esse dia'), findsOneWidget);
      expect(find.text('Bateria e recarga'), findsOneWidget);
      expect(find.text('Bateria cadastrada'), findsOneWidget);
      expect(find.text('2 × FLA48100 · 10,24 kWh no total'), findsOneWidget);
      expect(find.text('Energia que ela entrega'), findsOneWidget);
      expect(find.text('Nível informado no cadastro'), findsOneWidget);
      expect(find.text('não cadastrado'), findsOneWidget);
      expect(find.text('Limite de carga considerado'), findsOneWidget);
      // The server's "limite de carga FV" is said "solar" here.
      expect(
        find.textContaining('limite de carga solar do inversor'),
        findsOneWidget,
      );
      expect(find.text('Como foi calculado'), findsOneWidget);
      await tester.tap(find.text('Como foi calculado'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('kW de placas só para o consumo'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Por isso o número de placas é um mínimo.'),
        findsOneWidget,
      );
      expect(_allText(tester).where(_forbidden.hasMatch), isEmpty);

      await tester.tap(find.text('Fechar'));
      await tester.pumpAndSettle();
      expect(find.text('CÁLCULOS DO DIA'), findsNothing);
    });

    testWidgets('a battery that is not validated does not get a recharge', (
      tester,
    ) async {
      final report = fixture('planning_week.json');
      final summary = report['planning_summary'] as Map<String, dynamic>;
      final first =
          (summary['inverters'] as List).first as Map<String, dynamic>;
      (first['battery'] as Map<String, dynamic>)['topology_operational'] =
          false;
      await _pump(tester, report: report);
      await tester.tap(find.byKey(const ValueKey('planning-calc-link')));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Sem cadastro validado da bateria'),
        findsOneWidget,
      );
      expect(find.text('Bateria cadastrada'), findsNothing);
    });

    testWidgets('the table and where the numbers come from', (tester) async {
      await _pump(tester);
      expect(find.text('Ver dia a dia'), findsOneWidget);
      expect(find.text('De onde vêm esses números'), findsOneWidget);
      await _openFolds(tester);
      // The newest day comes first and says it is not over.
      expect(find.text('sex 27/11'), findsOneWidget);
      expect(find.text('incompleto'), findsOneWidget);
      expect(find.text('qui 26/11'), findsOneWidget);
      expect(find.text('Quais dias entram nas médias'), findsOneWidget);
      expect(find.text('É um mínimo'), findsOneWidget);
      expect(
        find.textContaining('Últimos 7 dias (de sáb 21/11 a sex 27/11).'),
        findsOneWidget,
      );
      expect(
        find.textContaining('kW de placas só para o consumo'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('no summary yet', (tester) async {
      final report = fixture('planning_week.json')..remove('planning_summary');
      await _pump(tester, report: report);
      expect(find.text('Resumo ainda indisponível'), findsOneWidget);
    });

    for (final dark in [false, true]) {
      for (final inverter in [1, null]) {
        testWidgets(
          'no technical words, ${dark ? 'dark' : 'light'}, ${inverter == null ? 'whole plant' : 'one inverter'}',
          (tester) async {
            await _pump(
              tester,
              inverterId: inverter,
              theme: dark ? AppTheme.dark() : AppTheme.light(),
            );
            await _openFolds(tester);
            expect(_allText(tester).where(_forbidden.hasMatch), isEmpty);
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  });

  group('the choices of Planejamento', () {
    final queries = <ReportQuery>[];

    Map<String, dynamic> dashboard(String first, String second) {
      final data = fixture('hybrid_dashboard.json');
      final list = (data['inverters'] as List).cast<Map<String, dynamic>>();
      list[0]['nickname'] = first;
      list[1]['nickname'] = second;
      return data;
    }

    /// The answer of the server says the same names as the dashboard.
    Map<String, dynamic> answer(int days, String first, String second) {
      final data = fixture(
        days == 30 ? 'planning_month.json' : 'planning_week.json',
      );
      final list = ((data['planning_summary'] as Map)['inverters'] as List)
          .cast<Map<String, dynamic>>();
      list[0]['name'] = first;
      list[1]['name'] = second;
      return data;
    }

    Future<void> pump(
      WidgetTester tester, {
      String first = '127v',
      String second = '220v',
      Map<String, dynamic> Function(Map<String, dynamic>)? tweak,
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
              final data = answer(query.summaryDays, first, second);
              return tweak == null ? data : tweak(data);
            }),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Planejamento'));
      await tester.pumpAndSettle();
    }

    testWidgets('opens on the first inverter and seven days', (tester) async {
      await pump(tester);
      expect(queries.last.summaryDays, 7);
      expect(find.text('O consumo e as placas.'), findsOneWidget);
      expect(find.text('Período da média'), findsOneWidget);
      expect(find.byKey(const ValueKey('average-period-7')), findsOneWidget);
      expect(find.text('Planta inteira'), findsOneWidget);
      expect(find.text('Ajustar'), findsOneWidget);
      expect(
        find.text(
          'Horas de sol: das 10h às 16h · Resto do dia: das 16h às 10h da manhã seguinte (18 horas)',
        ),
        findsOneWidget,
      );
      // The old filters are gone from this tab.
      expect(find.text('Visualização'), findsNothing);
      expect(find.text('Dias de referência'), findsNothing);
      expect(find.text('127v, por dia · em kWh'), findsOneWidget);
      // The same name on the button and on the card.
      expect(find.byKey(const ValueKey('planning-inverters')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('planning-inverters')),
          matching: find.text('127v'),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('the hours are said by the answer on the screen', (
      tester,
    ) async {
      // The server answers with the window it used: that is the one said,
      // wherever the hours are written.
      await pump(
        tester,
        tweak: (data) {
          final summary = data['planning_summary'] as Map<String, dynamic>;
          summary['day_window'] = {'start_hour': 9, 'end_hour': 14};
          summary['night_window'] = {'start_hour': 14, 'end_hour': 9};
          return data;
        },
      );
      expect(
        find.text(
          'Horas de sol: das 9h às 14h · Resto do dia: das 14h às 9h da manhã seguinte (19 horas)',
        ),
        findsOneWidget,
      );
      expect(find.text('das 9h às 14h'), findsOneWidget);
      expect(find.text('das 14h às 9h da manhã seguinte'), findsOneWidget);
    });

    testWidgets('while it loads, the line says the hours being asked for', (
      tester,
    ) async {
      useNarrowPhone(tester, width: 390);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        app(
          PlanningControls(
            days: 7,
            inverters: const [(id: 1, name: '127v'), (id: 2, name: '220v')],
            inverterId: 1,
            dayStartHour: 9,
            dayEndHour: 15,
            panelWatts: 460,
            onDays: (_) {},
            onInverter: (_) {},
            onStart: (_) {},
            onEnd: (_) {},
            onPanelWatts: (_) {},
          ),
        ),
      );
      expect(
        find.text(
          'Horas de sol: das 9h às 15h · Resto do dia: das 15h às 9h da manhã seguinte (18 horas)',
        ),
        findsOneWidget,
      );
    });

    testWidgets('a name that does not fit the buttons is picked from a list', (
      tester,
    ) async {
      const long = 'Inversor da casa de cima';
      await pump(tester, first: long);
      expect(find.byKey(const ValueKey('planning-inverters')), findsNothing);
      final field = find.byKey(const ValueKey('planning-inverter-1'));
      expect(field, findsOneWidget);
      // The name is there whole, on the field and on the card.
      expect(find.text(long), findsWidgets);
      expect(find.text('Inversor'), findsOneWidget);

      final asked = queries.length;
      await tester.tap(field);
      await tester.pumpAndSettle();
      expect(find.text('Planta inteira'), findsOneWidget);
      await tester.tap(find.text('Planta inteira'));
      await tester.pumpAndSettle();
      expect(
        find.text('Soma dos inversores da planta, por dia · em kWh'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('planning-inverter--1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('220v').last);
      await tester.pumpAndSettle();
      expect(find.text('220v, por dia · em kWh'), findsOneWidget);
      expect(queries, hasLength(asked));
    });

    testWidgets('another inverter or the whole plant does not ask again', (
      tester,
    ) async {
      await pump(tester);
      final asked = queries.length;
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('planning-inverters')),
          matching: find.text('220v'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('220v, por dia · em kWh'), findsOneWidget);
      await tester.tap(find.text('Planta inteira'));
      await tester.pumpAndSettle();
      expect(
        find.text('Soma dos inversores da planta, por dia · em kWh'),
        findsOneWidget,
      );
      expect(queries, hasLength(asked));
    });

    testWidgets('how many days asks the server for that many', (tester) async {
      await pump(tester);
      await tester.tap(find.byKey(const ValueKey('average-period-7')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('30 dias').last);
      await tester.pumpAndSettle();
      expect(queries.last.summaryDays, 30);
      expect(find.text('média de 30 dias completos'), findsOneWidget);
    });

    testWidgets('the sun hours and the panel power are under "Ajustar"', (
      tester,
    ) async {
      await pump(tester);
      expect(find.text('Potência de cada placa'), findsNothing);
      await tester.tap(find.text('Ajustar'));
      await tester.pumpAndSettle();
      expect(find.text('Início das horas de sol'), findsOneWidget);
      expect(find.text('Fim das horas de sol'), findsOneWidget);
      expect(find.text('Potência de cada placa'), findsOneWidget);
      expect(find.text('Vale também para a aba Simulações.'), findsOneWidget);
      expect(find.text('460 W'), findsOneWidget);

      // A new panel power changes the count of panels, not the question asked.
      final asked = queries.length;
      await tester.tap(find.byKey(const ValueKey('planning-watts-460')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('700 W').last);
      await tester.pumpAndSettle();
      expect(queries, hasLength(asked));
      expect(find.textContaining('placas de 700 W'), findsWidgets);

      // The sun hours ask the server again, from the same window.
      await tester.tap(find.byKey(const ValueKey('planning-start-10')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('9h').last);
      await tester.pumpAndSettle();
      expect(queries.last.dayStartHour, 9);
      expect(queries.last.dayEndHour, 16);
    });
  });
}
