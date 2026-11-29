import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/core/providers.dart';
import 'package:moebios_mobile/features/dashboard/battery_cycle_models.dart';
import 'package:moebios_mobile/features/dashboard/dashboard_screen.dart';

import 'support.dart';

/// An older server: the battery-cycle route does not exist (404), so the
/// card stays hidden and the rest of the screen is what is under test.
Future<BatteryCycle> _noCycleRoute() async {
  final options = RequestOptions(path: '/plants/1/reports/battery-cycle');
  throw DioException(
    requestOptions: options,
    type: DioExceptionType.badResponse,
    response: Response<Object?>(requestOptions: options, statusCode: 404),
  );
}

Widget _screen(
  Map<String, dynamic> data, {
  int plantId = 1,
  Future<BatteryCycle> Function()? cycle,
}) => app(
  const DashboardScreen(),
  overrides: [
    selectedPlantProvider.overrideWith(() => FixedPlant(plantId)),
    dashboardProvider(plantId).overrideWith((ref) async => data),
    batteryCycleProvider.overrideWith(
      (ref, query) => (cycle ?? _noCycleRoute)(),
    ),
  ],
);

/// The fixture timestamps are real; the clock the screen uses is the
/// server's, so make the readings "fresh" for the card.
Map<String, dynamic> _hybridNow() {
  final data = fixture('hybrid_dashboard.json');
  final inverters = (data['inverters'] as List).cast<Map<String, dynamic>>();
  final newest = inverters
      .map((inverter) => (inverter['timestamp'] as num).toDouble())
      .reduce((a, b) => a > b ? a : b);
  data['server_time'] = newest + 5;
  return data;
}

void main() {
  setUpAll(initPtBr);

  testWidgets(
    'hybrid inverter: plain summary, runtime tile, no battery volts',
    (tester) async {
      useNarrowPhone(tester, height: 6000);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_screen(_hybridNow()));
      await tester.pump(const Duration(milliseconds: 100));

      // Plain-language sentence of each inverter, per inverter ("Ao vivo").
      expect(find.text('AO VIVO · SEM REDE'), findsNWidgets(2));
      expect(
        find.textContaining('Sem rede: a casa está na bateria (32%).'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Sem rede: a casa está na bateria (31%).'),
        findsOneWidget,
      );

      // Autonomy: web wording, from the server's labels.
      expect(find.text('Autonomia da bateria'), findsNWidgets(2));
      expect(find.text('~3 h 35 min'), findsWidgets);
      expect(
        find.textContaining(
          'até ~03:22 da madrugada\npelo consumo de agora (694 W)',
        ),
        findsOneWidget,
      );
      expect(find.text('~13 h 44 min'), findsWidgets);
      expect(find.textContaining('pelo consumo de agora (4 W)'), findsWidgets);

      // Battery is a percentage with its direction, never volts or amps.
      expect(find.text('Tensão da bateria'), findsNothing);
      expect(find.text('Corrente da bateria'), findsNothing);
      expect(find.text('Bateria'), findsNWidgets(2));
      // The level shows in the flow and in the tile; the flow no longer adds
      // "carga confirmada" to it, and says the grid is gone.
      expect(find.text('32%'), findsNWidgets(2));
      expect(find.text('31%'), findsNWidgets(2));
      expect(find.textContaining('carga confirmada'), findsNothing);
      expect(find.text('Sem rede'), findsNWidgets(2));
      expect(find.text('Rede em espera'), findsNothing);
      expect(find.text('Descarregando'), findsNWidgets(2));
      expect(find.text('Rede elétrica'), findsNWidgets(2));
      expect(find.text('Sem energia'), findsNWidgets(2));
      expect(find.text('Energia solar agora'), findsNWidgets(2));
      expect(find.text('Consumo da casa'), findsNWidgets(2));
      expect(find.text('731 W'), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'on-grid plant: shows the Growatt card instead of "no inverter"',
    (tester) async {
      useNarrowPhone(tester, height: 6000);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _screen(fixture('growatt_dashboard.json'), plantId: 2),
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Nenhum inversor cadastrado'), findsNothing);
      expect(find.text('Geração solar'), findsOneWidget);
      expect(find.textContaining('on-grid'), findsNothing);
      expect(find.byKey(const ValueKey('on-grid-card')), findsOneWidget);
      expect(find.text('Para o instalador'), findsOneWidget);
      expect(find.text('Ver a geração por dia'), findsOneWidget);
      // The fixture sample is old for "now": the card says so, the header
      // speaks of the last reading and never "Atualizado agora".
      expect(
        find.byKey(const ValueKey('generation-state-stale')),
        findsOneWidget,
      );
      expect(find.text('Sem leitura recente'), findsOneWidget);
      expect(
        find.text('Última leitura 26/11 às 17:46 · puxe para atualizar'),
        findsOneWidget,
      );
      expect(find.textContaining('Atualizado'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('battery cycle card sits above the inverters', (tester) async {
    useNarrowPhone(tester, height: 8000);
    addTearDown(tester.view.reset);
    // The dashboard uses the device clock: yesterday in Brasília (UTC-3).
    final yesterday = DateTime.now().toUtc().subtract(
      const Duration(hours: 27),
    );
    final cycleDate =
        '${yesterday.year}-${yesterday.month.toString().padLeft(2, '0')}-'
        '${yesterday.day.toString().padLeft(2, '0')}';
    await tester.pumpWidget(
      _screen(
        _hybridNow(),
        cycle: () async => BatteryCycle.fromJson({
          'cycle_date': cycleDate,
          'label': '25/11 16h → 26/11 16h',
          'complete': true,
          'previous_date': '2026-11-24',
          'next_date': null,
          'inverters': [
            {
              'inverter_id': 1,
              'name': 'Casa 127 V',
              'usage': 'grid_only',
              'grid_connected': {'consumption_kwh': 11.2, 'charged_kwh': 0.7},
            },
          ],
          'totals': {},
        }),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Bateria · ciclo de ontem'), findsOneWidget);
    expect(find.text('Consumo 11,2 kWh · Carregou 0,7 kWh'), findsOneWidget);
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('battery-cycle-card'))).dy,
      lessThan(
        tester
            .getTopLeft(find.byKey(const ValueKey('live-situation')).first)
            .dy,
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('without the route the card is hidden and the rest stays', (
    tester,
  ) async {
    useNarrowPhone(tester, height: 8000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_screen(_hybridNow()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byKey(const ValueKey('battery-cycle-card')), findsNothing);
    expect(find.text('Bateria · ciclo de ontem'), findsNothing);
    expect(find.byKey(const ValueKey('live-situation')), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('an empty plant still explains what is missing', (tester) async {
    await tester.pumpWidget(
      _screen({'inverters': [], 'generation_devices': [], 'server_time': 1}),
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Nenhum inversor cadastrado'), findsOneWidget);
  });
}
