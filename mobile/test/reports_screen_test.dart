import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/core/network/report_query.dart';
import 'package:moebios_mobile/core/providers.dart';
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
    expect(find.text('Quanto o sol gerou.'), findsOneWidget);
    expect(find.text('Geração medida pelo inversor on-grid'), findsOneWidget);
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

    testWidgets(
      'battery tab: forecast message, tips and basis, no battery volts',
      (tester) async {
        await pump(tester);
        await tester.tap(find.text('Bateria'));
        await tester.pumpAndSettle();

        // Runtime of right now, with where it comes from.
        expect(find.text('Autonomia agora'), findsOneWidget);
        expect(find.text('~3 h 35 min'), findsOneWidget);
        expect(
          find.text('até ~03:22 da madrugada\npelo consumo de agora (694 W)'),
          findsOneWidget,
        );
        // Same forecast block as the web.
        expect(
          find.text('Previsão da bateria agora · pelo consumo de agora'),
          findsOneWidget,
        );
        expect(
          find.textContaining('Com o consumo de agora (~690 W)'),
          findsOneWidget,
        );
        expect(
          find.textContaining('Evite aparelhos de alto consumo'),
          findsOneWidget,
        );
        expect(
          find.textContaining('Com base em 14 dias de consumo'),
          findsOneWidget,
        );

        // The outdated wording and the battery voltage are gone.
        expect(find.textContaining('Com consumo médio recente'), findsNothing);
        expect(find.text('Tensão da bateria'), findsNothing);
        expect(find.text('Corrente da bateria'), findsNothing);
        expect(find.text('Descarregando a bateria com'), findsOneWidget);
        expect(find.text('15,0 A'), findsOneWidget);
        expect(find.text('Potência de descarga: 778 W'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('without a forecast text it explains the runtime of now', (
      tester,
    ) async {
      final data = fixture('hybrid_dashboard.json');
      for (final inverter in (data['inverters'] as List).cast<Map>()) {
        ((inverter['battery_estimate'] as Map)['forecast'] as Map)['message'] =
            null;
      }
      // Wide enough for the existing filter row, whose layout is not under test
      // (flutter_test draws every glyph one em wide).
      useNarrowPhone(tester, width: 900, height: 12000);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        app(
          const ReportsScreen(),
          overrides: [
            ...dayTimelineStandIn(),
            selectedPlantProvider.overrideWith(() => FixedPlant(1)),
            dashboardProvider(1).overrideWith((ref) async => data),
            energyReportProvider.overrideWith(
              (ref, query) async => fixture('hybrid_report.json'),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bateria'));
      await tester.pumpAndSettle();

      expect(find.text('Autonomia indicativa agora'), findsOneWidget);
      expect(find.textContaining('Com consumo médio recente'), findsNothing);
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

      expect(find.text('Geração medida pelo inversor on-grid'), findsOneWidget);
    });

    testWidgets('no on-grid section for a plant without generation devices', (
      tester,
    ) async {
      await pump(tester);
      expect(find.text('Geração medida pelo inversor on-grid'), findsNothing);
    });
  });
}
