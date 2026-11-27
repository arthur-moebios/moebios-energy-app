import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/shared/animated_energy_flow.dart';

void main() {
  testWidgets('shows the inverter and only labeled, measured flow endpoints', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 360,
              child: AnimatedEnergyFlow(
                inverter: {
                  'name': '127 V',
                  'model': 'Felicity IVEM5048-LV',
                  'online': true,
                  'pv_power': 1200,
                  'ac_output_power': 640,
                  'battery_power': 560,
                  'flow': {
                    'pv_generating': true,
                    'grid_direction': 'importing',
                    'battery_direction': 'charging',
                  },
                },
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 700));

    expect(find.text('Felicity IVEM5048-LV'), findsOneWidget);
    expect(find.text('SOLAR'), findsOneWidget);
    expect(find.text('REDE'), findsOneWidget);
    expect(find.text('BATERIA'), findsOneWidget);
    expect(find.text('CASA'), findsOneWidget);
    expect(find.text('Carregando'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('renders safely when the inverter is offline without flow data', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: AnimatedEnergyFlow(
            inverter: {
              'name': '127 V',
              'model': 'Felicity IVEM5048-LV',
              'online': false,
            },
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Felicity IVEM5048-LV'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
