import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/core/providers.dart';
import 'package:moebios_mobile/features/dashboard/dashboard_screen.dart';

import 'support.dart';

Widget _screen(Map<String, dynamic> data, {int plantId = 1}) => app(
  const DashboardScreen(),
  overrides: [
    selectedPlantProvider.overrideWith(() => FixedPlant(plantId)),
    dashboardProvider(plantId).overrideWith((ref) async => data),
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

      // Plain-language summary of each inverter, per inverter.
      expect(find.text('COMO ESTÁ A ENERGIA'), findsNWidgets(2));
      expect(find.text('Sua casa está usando a bateria.'), findsNWidgets(2));
      expect(find.text('Bateria descarregando'), findsNWidgets(2));
      expect(
        find.text('Energia saindo da bateria para a casa'),
        findsNWidgets(2),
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
      expect(find.text('32%'), findsOneWidget);
      expect(find.text('31%'), findsOneWidget);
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
      expect(find.text('Geração do sistema on-grid'), findsOneWidget);
      expect(find.byKey(const ValueKey('on-grid-card')), findsOneWidget);
      expect(find.text('Saída do inversor (CA)'), findsOneWidget);
      expect(find.text('Placas solares (CC)'), findsOneWidget);
      expect(find.text('Ver todos os dados (82 medições)'), findsOneWidget);
      expect(find.text('Histórico diário e curvas de geração'), findsOneWidget);
      // The fixture sample is old for "now": the card says so and stays still.
      expect(find.text('Sem leitura recente'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('an empty plant still explains what is missing', (tester) async {
    await tester.pumpWidget(
      _screen({'inverters': [], 'generation_devices': [], 'server_time': 1}),
    );
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Nenhum inversor cadastrado'), findsOneWidget);
  });
}
