import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/core/network/report_query.dart';
import 'package:moebios_mobile/core/providers.dart';
import 'package:moebios_mobile/core/theme/app_theme.dart';
import 'package:moebios_mobile/features/reports/reports_screen.dart';

import 'day_timeline_overrides.dart';
import 'support.dart';

void main() {
  setUpAll(initPtBr);

  testWidgets('on-grid plant without inverters shows the generation history', (
    tester,
  ) async {
    // Wide enough for the existing filter row, whose layout is not under test
    // (flutter_test draws every glyph one em wide).
    useNarrowPhone(tester, width: 900, height: 12000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      app(
        const ReportsScreen(),
        overrides: [
          selectedPlantProvider.overrideWith(() => FixedPlant(2)),
          dashboardProvider(2)
              .overrideWith((ref) async => fixture('growatt_dashboard.json')),
          generationReportProvider(2)
              .overrideWith((ref) async => fixture('growatt_report.json')),
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Sem inversores para comparar'), findsNothing);
    expect(find.text('Geração solar.'), findsOneWidget);
    // The day of sun comes first: number, sentence, curve.
    expect(find.byKey(const ValueKey('generation-day-view')), findsOneWidget);
    expect(find.text('Em 26/11 as placas geraram 18,6 kWh.'), findsOneWidget);
    expect(find.byKey(const ValueKey('generation-day-chart')), findsOneWidget);
    // The technical report is there, closed, under "Para o instalador".
    expect(
      find.byKey(const ValueKey('generation-report-installer')),
      findsOneWidget,
    );
    expect(find.text('Energia por dia medida no inversor'), findsNothing);
    await tester.ensureVisible(
      find.byKey(const ValueKey('generation-report-installer')),
    );
    await tester.tap(find.text('Para o instalador'));
    await tester.pumpAndSettle();
    expect(find.text('Geração do equipamento ligado à rede'), findsOneWidget);
    expect(find.text('Energia por dia medida no inversor'), findsOneWidget);
    expect(find.byKey(const ValueKey('growatt-curve-paint')), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  test('the generation query asks for the whole plant, not one inverter', () {
    const query = ReportQuery.generation(2);
    expect(query.plantId, 2);
    expect(query.inverterId, isNull);
    expect(query, const ReportQuery.generation(2));
    expect(query, isNot(const ReportQuery.generation(3)));
  });

  group('the tabs of Relatórios read well in both themes', () {
    double luminance(Color c) {
      double channel(double v) => v <= 0.03928
          ? v / 12.92
          : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
      return 0.2126 * channel(c.r) +
          0.7152 * channel(c.g) +
          0.0722 * channel(c.b);
    }

    /// WCAG contrast of [text] over [behind] (a translucent [behind] is first
    /// laid over [base]).
    double contrast(Color text, Color behind, Color base) {
      final fill = Color.alphaBlend(behind, base);
      final a = luminance(fill);
      final b = luminance(Color.alphaBlend(text, fill));
      final hi = math.max(a, b);
      final lo = math.min(a, b);
      return (hi + 0.05) / (lo + 0.05);
    }

    for (final dark in [false, true]) {
      testWidgets('selected tab and kicker, ${dark ? 'dark' : 'light'}', (
        tester,
      ) async {
        useNarrowPhone(tester, width: 900, height: 6000);
        addTearDown(tester.view.reset);
        final theme = dark ? AppTheme.dark() : AppTheme.light();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              ...dayTimelineStandIn(),
              ...averagePeriodStandIn(),
              selectedPlantProvider.overrideWith(() => FixedPlant(1)),
              dashboardProvider(
                1,
              ).overrideWith((ref) async => fixture('hybrid_dashboard.json')),
            ],
            child: MaterialApp(
              theme: theme,
              home: const Scaffold(body: ReportsScreen()),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final base = theme.scaffoldBackgroundColor;

        final chip = tester.widget<ChoiceChip>(
          find.widgetWithText(ChoiceChip, 'Meu dia'),
        );
        expect(chip.selected, isTrue);
        final label = chip.labelStyle!.color!;
        expect(
          contrast(label, chip.selectedColor!, base),
          greaterThanOrEqualTo(4.5),
          reason: 'selected tab',
        );

        final kicker = tester.widget<Text>(find.text('RELATÓRIOS'));
        expect(
          contrast(kicker.style!.color!, const Color(0x00000000), base),
          greaterThanOrEqualTo(4.5),
          reason: 'kicker',
        );
      });
    }
  });

  group('plant with inverters', () {
    Future<void> pump(
      WidgetTester tester, {
      Map<String, dynamic>? report,
    }) async {
      // Wide enough for the existing filter row, whose layout is not under test
      // (flutter_test draws every glyph one em wide).
      useNarrowPhone(tester, width: 900, height: 12000);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        app(
          const ReportsScreen(),
          overrides: [
            ...dayTimelineStandIn(),
            ...averagePeriodStandIn(),
            ...batteryViewStandIn(),
            selectedPlantProvider.overrideWith(() => FixedPlant(1)),
            dashboardProvider(1)
                .overrideWith((ref) async => fixture('hybrid_dashboard.json')),
            energyReportProvider.overrideWith(
              (ref, query) async => report ?? fixture('hybrid_report.json'),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('battery tab: the charts first, the chosen cycle below', (
      tester,
    ) async {
      await pump(tester);
      await tester.tap(find.text('Bateria'));
      await tester.pumpAndSettle();

      // The charts of the new screen (a plant with no battery here: its own
      // message) come first and the cycle of the chosen day stays below.
      expect(find.text('A sua bateria.'), findsOneWidget);
      expect(
        find.text('Esta planta não tem bateria para mostrar'),
        findsOneWidget,
      );
      final charts = tester.getTopLeft(
        find.text('Esta planta não tem bateria para mostrar'),
      );
      final cycle = tester.getTopLeft(find.text('Período escolhido'));
      expect(charts.dy, lessThan(cycle.dy));
      expect(find.text('Consumo no período escolhido'), findsOneWidget);
      expect(find.text('Simulação com bateria cheia às 16h'), findsOneWidget);
      // What the new screen says better is gone from the cycle part.
      expect(find.text('Autonomia agora'), findsNothing);
      expect(find.text('Tensão da bateria'), findsNothing);
      expect(find.text('Corrente da bateria'), findsNothing);
      expect(find.text('Carga usada no cálculo'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the on-grid history appears under the report when present', (
      tester,
    ) async {
      final report = fixture('hybrid_report.json');
      report['generation_only_devices'] = fixture(
        'growatt_report.json',
      )['generation_only_devices'];
      await pump(tester, report: report);
      await tester.tap(find.text('Planejamento'));
      await tester.pumpAndSettle();

      expect(find.text('Geração do equipamento ligado à rede'), findsOneWidget);
    });

    testWidgets(
      'Simulações and Bateria say "Horas de sol" and "Resto do dia"',
      (tester) async {
        await pump(tester);
        for (final tab in ['Simulações', 'Bateria']) {
          await tester.tap(find.text(tab));
          await tester.pumpAndSettle();
          // Simulações in boxes of its own, Bateria in the title of the window.
          expect(
            find.text(tab == 'Bateria' ? 'HORAS DE SOL' : 'Horas de sol'),
            findsOneWidget,
            reason: tab,
          );
          expect(
            find.text(tab == 'Bateria' ? 'RESTO DO DIA' : 'Resto do dia'),
            findsOneWidget,
            reason: tab,
          );
          for (final old in [
            'Complementar',
            'NOITE',
            'Janela solar',
            'cobertura',
          ]) {
            expect(
              find.textContaining(old),
              findsNothing,
              reason: '$tab: $old',
            );
          }
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets('no on-grid section for a plant without generation devices', (
      tester,
    ) async {
      await pump(tester);
      expect(find.text('Geração do equipamento ligado à rede'), findsNothing);
    });
  });
}
