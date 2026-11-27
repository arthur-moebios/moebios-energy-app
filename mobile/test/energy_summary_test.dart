import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/shared/battery_forecast.dart';
import 'package:moebios_mobile/shared/energy_summary.dart';

import 'support.dart';

Map<String, dynamic> _inverter(int id) =>
    ((fixture('hybrid_dashboard.json')['inverters'] as List).cast<Map>())
        .firstWhere((item) => item['id'] == id)
        .cast<String, dynamic>();

double _serverTime(Map<String, dynamic> inverter) =>
    (inverter['timestamp'] as num).toDouble() + 5;

void main() {
  group('EnergySummary from the real flow of an inverter on battery', () {
    late EnergySummary summary;
    setUp(() {
      final inverter = _inverter(1);
      summary = EnergySummary.fromInverter(
        inverter,
        serverTime: _serverTime(inverter),
      );
    });

    test('speaks plainly about where the energy comes from', () {
      expect(summary.live, isTrue);
      expect(summary.headline, 'Sua casa está usando a bateria');
      expect(summary.detail, 'A rede elétrica está sem energia neste momento.');
      expect(summary.batteryFlowTitle, 'Bateria descarregando');
      expect(
        summary.batteryFlowDescription,
        'Energia saindo da bateria para a casa',
      );
    });

    test('builds the four tiles of the web overview', () {
      expect(summary.solarTile!.value, '0 W');
      expect(summary.solarTile!.hint, 'Sem geração agora');
      expect(summary.loadTile!.value, '731 W');
      expect(summary.loadTile!.hint, 'Uso neste momento');
      expect(summary.batteryTile!.value, '32%');
      expect(summary.batteryTile!.hint, 'Descarregando');
      expect(summary.gridTile!.value, 'Sem energia');
      expect(summary.gridTile!.hint, 'Sem energia da rede');
    });
  });

  group('EnergySummary variants', () {
    Map<String, dynamic> grid({
      String battery = 'charging',
      String gridDirection = 'importing',
      num pv = 0,
      String mode = 'LINE',
    }) => {
      'online': true,
      'timestamp': 1000.0,
      'working_mode': mode,
      'pv_power': pv,
      'ac_output_power': 400,
      'grid_voltage': 127,
      'flow': {
        'battery_direction': battery,
        'grid_direction': gridDirection,
        'grid_available': true,
      },
      'battery_estimate': {'soc_percent': 80, 'soc_source': 'verified_bms'},
    };

    test('on the grid and charging the battery', () {
      final summary = EnergySummary.fromInverter(grid(), serverTime: 1010);

      expect(summary.headline, 'Sua casa está usando a rede elétrica');
      expect(summary.batteryFlowTitle, 'Bateria carregando');
      expect(summary.batteryFlowDescription, 'Energia entrando na bateria');
      expect(summary.gridTile!.value, 'Em uso');
      expect(summary.gridTile!.hint, 'A casa usa a rede agora');
      expect(summary.batteryTile!.value, '80%');
      expect(summary.batteryTile!.hint, 'Carregando');
      expect(summary.gridInUse, isTrue);
    });

    test('solar and battery together while the grid is down', () {
      final inverter =
          grid(battery: 'discharging', gridDirection: 'idle', pv: 900)
            ..['flow'] = {
              'battery_direction': 'discharging',
              'grid_direction': 'idle',
              'grid_available': false,
            };
      final summary = EnergySummary.fromInverter(inverter, serverTime: 1010);

      expect(summary.headline, 'Sua casa está usando energia solar e bateria');
      expect(summary.solarTile!.hint, 'As placas estão gerando');
    });

    test('an exporting inverter reads "Enviando"', () {
      final summary = EnergySummary.fromInverter(
        grid(gridDirection: 'exporting', battery: 'idle'),
        serverTime: 1010,
      );
      expect(summary.gridTile!.value, 'Enviando');
      expect(summary.gridTile!.hint, 'Enviando energia à rede');
      expect(summary.batteryFlowTitle, 'Bateria em espera');
    });

    test('a stale reading says there is no signal', () {
      final summary = EnergySummary.fromInverter(grid(), serverTime: 1200);
      expect(summary.live, isFalse);
      expect(summary.headline, 'Sem sinal do equipamento');
    });

    test('a fault is called out first', () {
      final summary = EnergySummary.fromInverter(
        grid(mode: 'FAULT'),
        serverTime: 1010,
      );
      expect(summary.headline, 'O inversor precisa de atenção');
    });

    test('without flow data it falls back to the working mode', () {
      final summary = EnergySummary.fromInverter({
        'online': true,
        'timestamp': 1000.0,
        'working_mode': 'BYPASS',
        'grid_voltage': 220,
      }, serverTime: 1005);
      expect(summary.headline, 'Sua casa está usando a rede elétrica');
      expect(summary.gridTile!.value, 'Disponível');
      expect(summary.batteryTile, isNull);
    });

    test('an operator estimate is marked with ~', () {
      final inverter = grid()
        ..['battery_estimate'] = {
          'soc_percent': 70,
          'soc_source': 'operator_estimate',
        };
      expect(
        EnergySummary.fromInverter(
          inverter,
          serverTime: 1010,
        ).batteryTile!.value,
        '~70%',
      );
    });
  });

  group('battery presentation', () {
    test('the flow reading shows current and power but never the voltage', () {
      final reading = batteryFlowReading(_inverter(1))!;

      expect(reading.label, 'Descarregando a bateria com');
      expect(reading.value, '15,0 A');
      expect(reading.powerLabel, 'Potência de descarga');
      expect(reading.powerValue, '778 W');
      expect(reading.note, 'Potência de descarga: 778 W');
      expect(
        '${reading.label}${reading.value}${reading.note}'.contains(' V'),
        isFalse,
      );
    });

    test('no reading while the battery is idle', () {
      expect(
        batteryFlowReading({
          'flow': {'battery_direction': 'idle'},
          'battery_current': 0.2,
        }),
        isNull,
      );
    });
  });

  testWidgets('EnergySummaryBlock lists the headline, flow and runtime', (
    tester,
  ) async {
    useNarrowPhone(tester);
    addTearDown(tester.view.reset);
    final inverter = _inverter(1);
    final summary = EnergySummary.fromInverter(
      inverter,
      serverTime: _serverTime(inverter),
    );
    await tester.pumpWidget(
      app(
        EnergySummaryBlock(
          summary: summary,
          runtime: runtimeForecastView(inverter['battery_estimate']),
        ),
      ),
    );

    expect(find.text('COMO ESTÁ A ENERGIA'), findsOneWidget);
    expect(find.text('Sua casa está usando a bateria.'), findsOneWidget);
    expect(find.text('Bateria descarregando'), findsOneWidget);
    expect(find.text('Energia saindo da bateria para a casa'), findsOneWidget);
    expect(find.textContaining('Bateria: '), findsOneWidget);
    expect(
      find.textContaining('~3 h 35 min (até ~03:22 da madrugada)'),
      findsOneWidget,
    );
    expect(find.text('pelo consumo de agora (694 W)'), findsOneWidget);
  });
}
