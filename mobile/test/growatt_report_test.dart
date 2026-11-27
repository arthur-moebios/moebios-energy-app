import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/features/reports/growatt/growatt_curve_chart.dart';
import 'package:moebios_mobile/features/reports/growatt/growatt_report_models.dart';
import 'package:moebios_mobile/features/reports/growatt/growatt_report_section.dart';

import 'support.dart';

List<GrowattDeviceReport> _devices({int localDays = 0, int portalDays = 0}) {
  final report = fixture('growatt_report.json');
  final device = (report['generation_only_devices'] as List).first as Map;
  final json = Map<String, dynamic>.from(device);
  if (localDays > 0) {
    final template =
        (json['local_daily_generation_history'] as List).last as Map;
    json['local_daily_generation_history'] = [
      for (var i = 0; i < localDays; i++)
        {
          ...template,
          'measured_at': DateTime.utc(
            2026,
            10,
            14,
          ).add(Duration(days: i, hours: 3)).toIso8601String(),
          'generation_kwh': 10.0 + i,
        },
    ];
  }
  if (portalDays > 0) {
    json['daily_generation_history'] = [
      for (var i = 0; i < portalDays; i++)
        {
          'measured_at': DateTime.utc(
            2026,
            10,
            14,
          ).add(Duration(days: i, hours: 3)).toIso8601String(),
          'generation_kwh': 20.0 + i,
        },
    ];
  }
  return GrowattDeviceReport.parseDevices([json]);
}

Finder _localDayBars() => find.byWidgetPredicate((widget) {
  if (widget is! Text) {
    return false;
  }
  final text = widget.data ?? '';
  return text.startsWith('Saída ') && text.contains('Placas ');
});

void main() {
  setUpAll(initPtBr);

  group('models', () {
    test('parse the real generation_only_devices response', () {
      final device = _devices().single;

      expect(device.name, 'MIN 8000tl-x');
      expect(device.model, 'MIN 8000TL-X(E)');
      expect(device.portalDays, hasLength(2));
      expect(device.localDays, hasLength(3));
      expect(device.localDays.first.pvKwh, closeTo(29.2, 0.001));
      expect(
        device.localDays.first.value('pv1_energy_today_kwh'),
        closeTo(19.1, 0.001),
      );
      expect(device.acCurve, hasLength(48));
      expect(device.pvCurve, hasLength(48));
      expect(device.pv1Curve, hasLength(48));
      expect(device.pv2Curve, hasLength(48));
      expect(device.portalPowerCurve, isEmpty);
      expect(device.extraCurves, hasLength(18));
      expect(device.extraCurves.keys, contains('grid_voltage_v'));
      expect(device.extraCurves.keys, contains('inverter_temperature_c'));
      expect(device.technicalProfile!.values['rated_ac_power_kw'], 8);
      expect(device.hasHistory, isTrue);
    });

    test('devices that never reported are left out', () {
      expect(
        GrowattDeviceReport.parseDevices([
          {'id': 3, 'name': 'Sem leitura', 'latest_energy': null},
        ]),
        isEmpty,
      );
      expect(GrowattDeviceReport.parseDevices(null), isEmpty);
    });

    test('curve points accept power_w or value and skip invalid rows', () {
      final points = CurvePoint.parseList([
        {'measured_at': '2026-11-26T12:00:00+00:00', 'power_w': 100},
        {'measured_at': '2026-11-26T12:05:00+00:00', 'value': '250.5'},
        {'measured_at': 'ontem', 'value': 1},
        {'measured_at': '2026-11-26T12:10:00+00:00'},
        'lixo',
      ]);
      expect(points.map((point) => point.value), [100, 250.5]);
    });
  });

  group('GrowattCurveChart.segments', () {
    List<CurvePoint> points(List<int> minutes) => [
      for (final minute in minutes)
        CurvePoint(
          DateTime.utc(2026, 11, 26, 6).add(Duration(minutes: minute)),
          1,
        ),
    ];

    test('a night without readings breaks the line instead of joining it', () {
      final segments = GrowattCurveChart.segments(
        points([0, 5, 10, 15, 600, 605, 610]),
      );
      expect(segments.map((segment) => segment.length), [4, 3]);
    });

    test('regular readings stay in one line', () {
      expect(
        GrowattCurveChart.segments(points([0, 5, 10, 20, 25])),
        hasLength(1),
      );
      expect(GrowattCurveChart.segments(points([0])), hasLength(1));
    });
  });

  group('GrowattReportSection', () {
    Future<void> pump(
      WidgetTester tester,
      List<GrowattDeviceReport> devices, {
      double width = 360,
    }) async {
      useNarrowPhone(tester, width: width, height: 20000);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        app(
          SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: GrowattReportSection(devices: devices),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }

    testWidgets('draws nothing without devices', (tester) async {
      await pump(tester, const []);
      expect(
        find.byKey(const ValueKey('growatt-report-section')),
        findsNothing,
      );
    });

    testWidgets(
      'lists the real history, curves and where the numbers come from',
      (tester) async {
        await pump(tester, _devices());

        expect(
          find.text('Geração medida pelo inversor on-grid'),
          findsOneWidget,
        );
        expect(find.text('MIN 8000tl-x · MIN 8000TL-X(E)'), findsOneWidget);
        expect(find.text('Gerado hoje'), findsOneWidget);
        expect(find.text('18,6 kWh'), findsOneWidget);
        expect(find.text('Gerado no mês'), findsOneWidget);
        expect(find.text('Total do equipamento'), findsOneWidget);
        expect(
          find.textContaining('Leitura direta do inversor registrada em'),
          findsOneWidget,
        );

        // Portal history (2 days) and the local daily history (3 days).
        expect(find.text('Energia gerada por dia'), findsOneWidget);
        expect(find.text('Energia por dia medida no inversor'), findsOneWidget);
        expect(_localDayBars(), findsNWidgets(3));
        expect(
          find.textContaining('Saída 24,4 · Placas 29,2 kWh'),
          findsOneWidget,
        );
        expect(
          find.textContaining('Grupo 1 19,1 · grupo 2 10,1'),
          findsOneWidget,
        );
        expect(
          find.textContaining('Relato do inversor: sistema 29,2'),
          findsWidgets,
        );

        // 5-minute curves: PV total, strings 1 and 2, AC output.
        expect(
          find.text('Placas · potência total (entrada CC)'),
          findsOneWidget,
        );
        expect(find.text('Placas · grupo 1'), findsOneWidget);
        expect(find.text('Placas · grupo 2'), findsOneWidget);
        expect(find.text('Saída do inversor (CA)'), findsWidgets);
        expect(
          find.byKey(const ValueKey('growatt-curve-paint')),
          findsNWidgets(4),
        );
        expect(find.textContaining('48 medições'), findsNWidgets(4));
        expect(
          find.textContaining('média por janela de 5 minutos'),
          findsNWidgets(4),
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('shows 14 days first and all of them on request (up to 45)', (
      tester,
    ) async {
      await pump(tester, _devices(localDays: 45));

      expect(_localDayBars(), findsNWidgets(growattVisibleDays));
      expect(find.text('Ver todos os 45 dias'), findsOneWidget);
      // Most recent day first.
      final first = tester.getTopLeft(find.textContaining('Saída 54,0')).dy;
      final second = tester.getTopLeft(find.textContaining('Saída 53,0')).dy;
      expect(first, lessThan(second));

      await tester.tap(find.text('Ver todos os 45 dias'));
      await tester.pump();
      expect(_localDayBars(), findsNWidgets(45));
      expect(find.text('Mostrar só os últimos 14 dias'), findsOneWidget);

      await tester.tap(find.text('Mostrar só os últimos 14 dias'));
      await tester.pump();
      expect(_localDayBars(), findsNWidgets(14));
    });

    testWidgets('a short history has no "ver todos" button', (tester) async {
      await pump(tester, _devices(localDays: 10, portalDays: 12));

      expect(_localDayBars(), findsNWidgets(10));
      expect(find.textContaining('Ver todos os'), findsNothing);
    });

    testWidgets('15-minute curves and the technical sheet are collapsible', (
      tester,
    ) async {
      await pump(tester, _devices());

      await tester.tap(find.byKey(const ValueKey('growatt-extra-curves')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('growatt-curve-paint')),
        findsNWidgets(4 + 18),
      );
      expect(find.text('Tensão da rede · fase 1'), findsOneWidget);
      expect(find.text('Temperatura do inversor'), findsOneWidget);
      expect(
        find.textContaining('média por janela de 15 minutos'),
        findsNWidgets(18),
      );

      await tester.tap(find.byKey(const ValueKey('growatt-technical-profile')));
      await tester.pumpAndSettle();
      expect(find.text('Potência nominal de saída'), findsOneWidget);
      expect(find.text('8 kW'), findsOneWidget);
      expect(find.text('Faixa de operação (MPPT)'), findsOneWidget);
      expect(find.text('60–550 V'), findsOneWidget);
      expect(find.text('Ficha técnica Growatt'), findsOneWidget);
    });

    testWidgets('opens the complete telemetry', (tester) async {
      await pump(tester, _devices());

      await tester.tap(find.byKey(const ValueKey('report-all-data')));
      await tester.pumpAndSettle();
      expect(find.text('Todas as medições'), findsOneWidget);
      expect(
        find.textContaining('82 campos lidos do inversor'),
        findsOneWidget,
      );
    });

    testWidgets('touching a curve reads the exact value and time', (
      tester,
    ) async {
      await pump(tester, _devices());

      final chart = find.byKey(const ValueKey('growatt-curve-paint')).first;
      await tester.tapAt(tester.getCenter(chart));
      await tester.pump();

      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is Text &&
              RegExp(r'^\d\d/\d\d \d\d:\d\d · [\d.,]+ W$')
                  .hasMatch(widget.data ?? ''),
        ),
        findsOneWidget,
      );
    });

    for (final width in [320.0, 360.0, 430.0]) {
      testWidgets(
        'lays out without overflow at ${width.toInt()} dp, large text',
        (tester) async {
          tester.platformDispatcher.textScaleFactorTestValue = 1.3;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          await pump(tester, _devices(localDays: 20), width: width);
          await tester.tap(find.byKey(const ValueKey('growatt-extra-curves')));
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
        },
      );
    }
  });
}
