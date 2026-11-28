import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/core/network/report_query.dart';
import 'package:moebios_mobile/core/providers.dart';
import 'package:moebios_mobile/core/theme/app_theme.dart';
import 'package:moebios_mobile/features/reports/history/history_charts.dart';
import 'package:moebios_mobile/features/reports/history/history_models.dart';
import 'package:moebios_mobile/features/reports/history/history_report.dart';
import 'package:moebios_mobile/features/reports/reports_screen.dart';

import 'day_timeline_overrides.dart';
import 'support.dart';

/// Words the owner does not want on a screen made for people who are not
/// technicians (the old window vocabulary, electrical jargon).
final _forbidden = RegExp(
  r'Complementar|Madrugada|\bNoite\b|\bSoC\b|\bBMS\b|bypass|\bFV\b|\bPV\b|kWp|\bWp\b|irradi|eficiência|\bDC\b|\bAC\b|\bCC\b|\bCA\b|\bDoD\b|ciclo|cobertura|arranjo|string|MPPT|\b\d{1,2}:00\b',
);

Widget _history(
  String fixtureName, {
  String scale = 'date',
  String dateMode = 'day',
  String selectedDate = '2026-11-27',
  ThemeData? theme,
  Map<String, dynamic>? report,
}) => MaterialApp(
  theme: theme ?? AppTheme.light(),
  home: Scaffold(
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: HistoryReport(
        report: report ?? fixture(fixtureName),
        inverterName: '127v',
        selectedDate: selectedDate,
        dayStartHour: 9,
        dayEndHour: 14,
        scale: scale,
        dateMode: dateMode,
      ),
    ),
  ),
);

Future<void> _pump(
  WidgetTester tester,
  String fixtureName, {
  String scale = 'date',
  String dateMode = 'day',
  String selectedDate = '2026-11-27',
  ThemeData? theme,
  Map<String, dynamic>? report,
  double width = 390,
}) async {
  useNarrowPhone(tester, width: width, height: 5000);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    _history(
      fixtureName,
      scale: scale,
      dateMode: dateMode,
      selectedDate: selectedDate,
      theme: theme,
      report: report,
    ),
  );
  await tester.pumpAndSettle();
}

/// Taps the plot at [fraction] of its bars (0 = first, 1 = last).
Future<void> _tapPlot(WidgetTester tester, double fraction) async {
  final rect = tester.getRect(find.byKey(const ValueKey('history-plot')));
  final x =
      rect.left + historyPlotLeft + (rect.width - historyPlotLeft) * fraction;
  await tester.tapAt(Offset(x, rect.center.dy));
  await tester.pumpAndSettle();
}

Future<void> _openFolds(WidgetTester tester) async {
  for (final key in const [
    ValueKey('history-sources'),
    ValueKey('history-table'),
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

void main() {
  setUpAll(initPtBr);

  group('the numbers come from the answer', () {
    test(
      'a day: the sun hours and the rest of the day are the server totals',
      () {
        final report = fixture('history_day.json');
        final model = HistoryModel.fromReport(report);
        final totals = report['hourly_totals'] as Map<String, dynamic>;
        final sun = (totals['day'] as Map)['consumption_kwh'] as num;
        final rest = (totals['night'] as Map)['consumption_kwh'] as num;
        expect(model.sun, sun);
        expect(model.rest, rest);
        expect(model.total, sun + rest);
        expect(model.sunText, '9h às 14h');
        expect(model.title, 'Consumo de hoje');
        expect(model.who, '127v');
        expect(model.hours, hasLength(20));
        // The hour in progress is not final, the hour with missing readings
        // says so.
        expect(model.hours.last.state, HourState.live);
        expect(model.hours[7].state, HourState.gaps);
        expect(model.hours[3].state, HourState.ok);
        expect(model.sunRuns, [(9, 13)]);
      },
    );

    test('the same day seen later is "Consumo em ..."', () {
      final report = fixture('history_day.json');
      report['selected_date'] = '2026-11-26';
      final model = HistoryModel.fromReport(report);
      expect(model.title, 'Consumo em 26 de novembro de 2026');
      expect(model.sentence, 'Soma das 24 horas desse dia.');
    });

    test('days and months group the periods the way the website does', () {
      final week = HistoryModel.fromReport(
        fixture('history_week.json'),
        scale: 'day',
      );
      expect(week.groups, hasLength(7));
      expect(week.groups.last.state, GroupState.open);
      expect(week.groups.first.state, GroupState.ok);
      expect(week.avgDaysSun, 7);
      expect(week.avgDaysRest, 6);

      final year = HistoryModel.fromReport(
        fixture('history_year.json'),
        scale: 'month',
      );
      // The three empty months before the first reading are left out.
      expect(year.trimmedKey, '2026-03');
      expect(year.groups.first.key, '2026-03');
      expect(year.groups.first.state, GroupState.cut);
      expect(
        year.groups.firstWhere((g) => g.key == '2026-10').state,
        GroupState.gaps,
      );
      expect(year.groups.last.key, '2026-11');
      expect(year.groups.last.state, GroupState.open);
      expect(year.who, 'Planta inteira · 2 inversores somados');
    });

    test('the top of the axis is a round number above the tallest bar', () {
      expect(niceMax(1.87), 3);
      expect(niceMax(14), 20);
      expect(niceMax(0.1), 0.5);
      expect(axisNumber(1.5), '1,5');
      expect(axisNumber(20), '20');
    });
  });

  group('Histórico', () {
    testWidgets('one chosen day: the highlight, the chart and what a bar says', (
      tester,
    ) async {
      await _pump(tester, 'history_day.json');

      expect(find.text('127v'), findsWidgets);
      expect(find.text('Consumo de hoje'), findsOneWidget);
      expect(
        find.text('Soma das horas de hoje, da meia-noite até agora.'),
        findsOneWidget,
      );
      expect(find.text('Horas de sol'), findsWidgets);
      expect(find.text('Resto do dia'), findsWidgets);
      expect(find.text('das 9h às 14h'), findsOneWidget);
      expect(find.text('de 0h às 9h e de 14h às 24h'), findsOneWidget);
      expect(find.text('Hora a hora · 27 de novembro de 2026'), findsOneWidget);
      expect(find.text('127v · em kWh'), findsOneWidget);
      expect(
        find.text(
          'Toque ou arraste sobre o gráfico para ver os números de cada hora.',
        ),
        findsOneWidget,
      );

      // 11h: the tall bar of the day, inside the sun hours.
      await _tapPlot(tester, 11.5 / 20);
      expect(find.text('11h às 12h'), findsOneWidget);
      expect(find.text('Consumo 1,87 kWh'), findsOneWidget);
      expect(find.text('Geração das placas 0,00 kWh'), findsNothing);

      // 7h: readings missing in part of the hour.
      await _tapPlot(tester, 7.5 / 20);
      expect(find.text('7h às 8h'), findsOneWidget);
      expect(find.text('faltam leituras em parte dessa hora'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('missing readings are said in one short note', (tester) async {
      final report = fixture('history_day.json');
      for (final row in report['hourly'] as List) {
        (row as Map<String, dynamic>)['covered_seconds'] = 1800.0;
      }
      (report['hourly_totals'] as Map<String, dynamic>).forEach((_, side) {
        (side as Map<String, dynamic>)['covered_seconds'] = 9000.0;
        side['expected_seconds'] = 18000.0;
      });
      await _pump(tester, 'history_day.json', report: report);
      expect(
        find.text(
          'Faltam leituras em parte desse período; o consumo real pode ser um pouco maior que o mostrado.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('the 16h to 16h window adds the line of the panels', (
      tester,
    ) async {
      await _pump(
        tester,
        'history_cycle.json',
        dateMode: 'battery_cycle',
        selectedDate: '2026-11-26',
      );
      expect(
        find.text('Consumo das 16h de 26 de nov. às 16h do dia seguinte'),
        findsOneWidget,
      );
      expect(find.text('Soma de todas as horas dessa janela.'), findsOneWidget);
      expect(find.text('Geração das placas nesse período'), findsOneWidget);
      expect(find.text('15,50 kWh'), findsOneWidget);
      expect(
        find.text('Hora a hora, com a geração das placas'),
        findsOneWidget,
      );
      expect(find.text('Geração das placas'), findsOneWidget);

      // 12h of the 27th is the 21st bar of the window.
      await _tapPlot(tester, 20.5 / 24);
      expect(find.text('27/11 · 12h às 13h'), findsOneWidget);
      expect(find.text('Geração das placas 2,70 kWh'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('seven days: the average, one stacked bar per day', (
      tester,
    ) async {
      await _pump(
        tester,
        'history_week.json',
        scale: 'day',
        selectedDate: '2026-11-27',
      );
      expect(find.text('Consumo médio por dia'), findsOneWidget);
      expect(find.text('14,45 kWh por dia'), findsOneWidget);
      expect(find.text('2,85 kWh por dia'), findsOneWidget);
      expect(find.text('11,60 kWh por dia'), findsOneWidget);
      expect(
        find.text(
          'Média de 7 dias nas horas de sol e 6 no resto do dia. Dias incompletos ficam de fora.',
        ),
        findsOneWidget,
      );
      expect(find.text('Dia a dia · últimos 7 dias'), findsOneWidget);
      expect(find.text('Média por dia'), findsOneWidget);
      expect(find.text('Incompleto'), findsOneWidget);

      // The last day is still running.
      await _tapPlot(tester, 6.5 / 7);
      expect(find.text('Horas de sol 0,96 kWh'), findsOneWidget);
      expect(find.text('dia ainda em andamento'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a year: months, what is left out and the whole plant', (
      tester,
    ) async {
      await _pump(
        tester,
        'history_year.json',
        scale: 'month',
        selectedDate: '2026-11-27',
      );
      expect(
        find.text('Planta inteira · 2 inversores somados'),
        findsOneWidget,
      );
      expect(find.text('Consumo médio por dia no último ano'), findsOneWidget);
      expect(find.text('Mês a mês · último ano'), findsOneWidget);
      expect(
        find.text('Não há leituras antes de março de 2026.'),
        findsOneWidget,
      );
      expect(find.text('Média por dia'), findsNothing);

      await _tapPlot(tester, 0.99);
      expect(find.text('novembro de 2026'), findsWidgets);
      expect(find.text('mês ainda em andamento'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the folds: where the numbers come from and the table', (
      tester,
    ) async {
      await _pump(tester, 'history_day.json');
      expect(find.text('De onde vêm esses números'), findsOneWidget);
      expect(find.text('Ver todas as horas em tabela'), findsOneWidget);
      // Both are folded away.
      expect(
        find.textContaining('Todas as horas são de Brasília'),
        findsNothing,
      );

      await _openFolds(tester);
      expect(
        find.textContaining('As horas de sol são as 9h às 14h'),
        findsOneWidget,
      );
      expect(find.text('Todas as horas são de Brasília.'), findsOneWidget);
      // The newest hour comes first in the table.
      expect(find.text('19h às 20h'), findsOneWidget);
      expect(find.text('hora em andamento'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the sun at the plant is an estimate and says so', (
      tester,
    ) async {
      await _pump(tester, 'history_day.json');
      await tester.scrollUntilVisible(
        find.text('Sol no local da planta'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('3,68 kW'), findsOneWidget);
      expect(find.text('Geração média estimada em novembro'), findsOneWidget);
      expect(
        find.textContaining('É uma estimativa do que as placas gerariam'),
        findsOneWidget,
      );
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
      for (final entry in const {
        'history_day.json': ('date', 'day'),
        'history_cycle.json': ('date', 'battery_cycle'),
        'history_week.json': ('day', 'day'),
        'history_year.json': ('month', 'day'),
      }.entries) {
        testWidgets(
          '${entry.key} has no technical words, ${dark ? 'dark' : 'light'}',
          (tester) async {
            await _pump(
              tester,
              entry.key,
              scale: entry.value.$1,
              dateMode: entry.value.$2,
              theme: dark ? AppTheme.dark() : AppTheme.light(),
            );
            await _openFolds(tester);
            final words = _allText(tester).where(_forbidden.hasMatch).toList();
            expect(words, isEmpty);
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  });

  group('the choices of Histórico', () {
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
              final data = switch (query.scale) {
                'day' => fixture('history_week.json'),
                'month' || 'year' => fixture('history_year.json'),
                _ => fixture(
                  query.dateMode == 'battery_cycle'
                      ? 'history_cycle.json'
                      : 'history_day.json',
                ),
              };
              // The server answers for the inverter that was asked for (or
              // for all of them) and names them as the dashboard does.
              data['inverter_ids'] = query.inverterId == null
                  ? [1, 2]
                  : [query.inverterId];
              final names = (data['inverters'] as List)
                  .cast<Map<String, dynamic>>();
              names[0]['nickname'] = first;
              names[1]['nickname'] = second;
              return data;
            }),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Histórico'));
      await tester.pumpAndSettle();
    }

    testWidgets('opens on the first inverter and one chosen day', (
      tester,
    ) async {
      await pump(tester);
      expect(queries.last.scale, 'date');
      expect(queries.last.inverterId, 1);
      expect(find.text('O consumo da casa.'), findsOneWidget);
      expect(find.text('Período'), findsOneWidget);
      expect(find.text('Um dia à escolha, hora a hora'), findsOneWidget);
      expect(find.text('Dia'), findsOneWidget);
      expect(find.text('Como quer acompanhar?'), findsOneWidget);
      expect(find.text('Dia inteiro · 0h às 24h'), findsOneWidget);
      expect(find.text('Inversor'), findsOneWidget);
      expect(find.text('127v'), findsWidgets);
      expect(
        find.text('Atualizado às 19:43 · horário de Brasília'),
        findsOneWidget,
      );
      expect(find.text('Visualização'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('"Planta inteira" is an option, never the default', (
      tester,
    ) async {
      await pump(tester);
      await tester.tap(find.byKey(const ValueKey('history-inverter-1')));
      await tester.pumpAndSettle();
      expect(find.text('220v'), findsWidgets);
      await tester.tap(find.text('Planta inteira').last);
      await tester.pumpAndSettle();
      expect(queries.last.inverterId, isNull);

      // Back to one inverter.
      await tester.tap(find.byKey(const ValueKey('history-inverter--1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('220v').last);
      await tester.pumpAndSettle();
      expect(queries.last.inverterId, 2);
    });

    testWidgets('the selector and the card name the same thing', (
      tester,
    ) async {
      await pump(tester);
      final hero = find.byKey(const ValueKey('history-hero'));
      final controls = find.byKey(const ValueKey('history-controls'));
      Finder inside(Finder of, String text) =>
          find.descendant(of: of, matching: find.text(text));

      // One inverter: its name on the field and on the card.
      expect(inside(controls, '127v'), findsOneWidget);
      expect(inside(hero, '127v'), findsOneWidget);

      // The whole plant: the field says so and so does the card.
      await tester.tap(find.byKey(const ValueKey('history-inverter-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Planta inteira').last);
      await tester.pumpAndSettle();
      expect(queries.last.inverterId, isNull);
      expect(inside(controls, 'Planta inteira'), findsOneWidget);
      expect(
        inside(hero, 'Planta inteira · 2 inversores somados'),
        findsOneWidget,
      );

      // And the other inverter.
      await tester.tap(find.byKey(const ValueKey('history-inverter--1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('220v').last);
      await tester.pumpAndSettle();
      expect(inside(controls, '220v'), findsOneWidget);
      expect(inside(hero, '220v'), findsOneWidget);
    });

    testWidgets('a long inverter name gets a row of its own, whole', (
      tester,
    ) async {
      const long = 'Inversor da casa de cima';
      await pump(tester, first: long);
      expect(find.text(long), findsWidgets);
      final day = tester.getRect(find.byKey(const ValueKey('history-day')));
      final field = tester.getRect(
        find.byKey(const ValueKey('history-inverter-1')),
      );
      // One under the other, both as wide as the card.
      expect(field.top, greaterThan(day.bottom));
      expect(field.left, day.left);
      expect(field.width, day.width);
    });

    testWidgets('short names share the row with the day', (tester) async {
      await pump(tester);
      final day = tester.getRect(find.byKey(const ValueKey('history-day')));
      final field = tester.getRect(
        find.byKey(const ValueKey('history-inverter-1')),
      );
      expect(field.left, greaterThan(day.right));
      expect(field.top, day.top);
    });

    testWidgets('the day and how to follow it only exist for one chosen day', (
      tester,
    ) async {
      await pump(tester);
      await tester.tap(find.byKey(const ValueKey('history-scale-date')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Últimos 7 dias, dia a dia').last);
      await tester.pumpAndSettle();
      expect(queries.last.scale, 'day');
      expect(queries.last.days, 7);
      expect(find.text('Como quer acompanhar?'), findsNothing);
      expect(find.byKey(const ValueKey('history-day')), findsNothing);
      expect(find.text('Consumo médio por dia'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('history-scale-day')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Último ano, mês a mês').last);
      await tester.pumpAndSettle();
      expect(queries.last.scale, 'month');
      expect(queries.last.days, 365);
    });

    testWidgets('how to follow the day asks the server for that window', (
      tester,
    ) async {
      await pump(tester);
      await tester.tap(find.byKey(const ValueKey('history-mode-day')));
      await tester.pumpAndSettle();
      await tester.tap(
        find
            .text('Das 16h às 16h do dia seguinte, com a geração das placas')
            .last,
      );
      await tester.pumpAndSettle();
      expect(queries.last.scale, 'date');
      expect(queries.last.dateMode, 'battery_cycle');
      expect(find.text('Geração das placas nesse período'), findsOneWidget);
    });
  });
}
