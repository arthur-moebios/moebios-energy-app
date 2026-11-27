import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/features/growatt/growatt_fields.dart';
import 'package:moebios_mobile/features/growatt/growatt_telemetry.dart';

import 'support.dart';

Map<String, dynamic> _telemetryJson() {
  final device =
      (fixture('growatt_dashboard.json')['generation_devices'] as List).first
          as Map<String, dynamic>;
  return (device['latest_energy'] as Map<String, dynamic>)['growatt_telemetry']
      as Map<String, dynamic>;
}

void main() {
  setUpAll(initPtBr);

  group('catalogue', () {
    test('every decoded measurement the inverter sends has a label', () {
      final measurements =
          (_telemetryJson()['measurements'] as Map<String, dynamic>).keys;
      final missing = measurements.where(
        (key) => !growattFieldsByKey.containsKey(key),
      );
      expect(missing, isEmpty);
      expect(growattTelemetryFields, hasLength(82));
      expect(growattFieldsByKey, hasLength(82), reason: 'keys are unique');
    });

    test(
      'labels, units, decimals and registers come from the web catalogue',
      () {
        final pv = growattFieldsByKey['pv_power_w']!;
        expect(pv.label, 'Potência FV total · entrada CC');
        expect(pv.unit, 'W');
        expect(pv.registers, '3001–3002');
        expect(pv.format(480.9), '480,9 W');
        expect(pv.format('480.9'), '480,9 W');
        expect(pv.format(null), '—');

        final frequency = growattFieldsByKey['grid_frequency_hz']!;
        expect(frequency.format(60.05), '60,05 Hz');
        final energy = growattFieldsByKey['energy_total_kwh']!;
        expect(energy.format(38711.4), '38.711,4 kWh');
        final status = growattFieldsByKey['status']!;
        expect(status.format(1), '1 código');
        expect(growattFieldsByKey['inverter_temperature_c']!.unit, '°C');
      },
    );
  });

  group('GrowattTelemetry', () {
    test('keeps the order of the catalogue and counts the raw registers', () {
      final telemetry = GrowattTelemetry.tryParse(_telemetryJson())!;

      expect(telemetry.measurements, hasLength(82));
      expect(telemetry.measurements.first.field.key, 'status');
      expect(telemetry.measurements.last.field.key, 'self_energy_total_kwh');
      // 109 main registers + blocks 3111 (4), 3121 (4) and 3137 (6).
      expect(telemetry.rawRegisters, hasLength(123));
      expect(telemetry.rawRegisters.first.address, 3000);
      expect(
        telemetry.rawRegisters.map((register) => register.address),
        containsAll([3108, 3111, 3114, 3121, 3124, 3137, 3142]),
      );
    });

    test('is null when the sample has no decoded measurements', () {
      expect(GrowattTelemetry.tryParse(null), isNull);
      expect(GrowattTelemetry.tryParse({'measurements': {}}), isNull);
      expect(GrowattTelemetry.tryParse('x'), isNull);
    });

    test('non-integer raw words are shown as missing, not guessed', () {
      final telemetry = GrowattTelemetry.tryParse({
        'measurements': {'status': 1},
        'raw_registers': [1, 2.5, 'x', null],
        'additional_registers': {
          'bad': [1],
        },
      })!;
      expect(telemetry.rawRegisters.map((r) => r.value), [1, null, null, null]);
    });
  });

  testWidgets('raw registers stay collapsed until opened', (tester) async {
    useNarrowPhone(tester, height: 20000);
    addTearDown(tester.view.reset);
    final telemetry = GrowattTelemetry.tryParse(_telemetryJson())!;
    await tester.pumpWidget(
      app(
        GrowattTelemetryList(telemetry: telemetry, deviceName: 'MIN 8000TL-X'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('MIN 8000TL-X'), findsOneWidget);
    expect(find.byKey(const ValueKey('raw-register-3000')), findsNothing);
    expect(find.text('Valores brutos dos 123 registradores'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('growatt-raw-toggle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('raw-register-3000')), findsOneWidget);
    expect(find.byKey(const ValueKey('raw-register-3142')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('growatt-raw-toggle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('raw-register-3000')), findsNothing);
  });
}
