import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/shared/battery_forecast.dart';

import 'support.dart';

Map<String, dynamic> _inverter(int id) =>
    ((fixture('hybrid_dashboard.json')['inverters'] as List).cast<Map>())
        .firstWhere((item) => item['id'] == id)
        .cast<String, dynamic>();

void main() {
  test('durations read like the web panel', () {
    expect(formatRuntimeHours(0.001), 'menos de 1 min');
    expect(formatRuntimeHours(0.5), '30 min');
    expect(formatRuntimeHours(1), '1 h');
    expect(formatRuntimeHours(4 + 52 / 60), '4 h 52 min');
    expect(formatRuntimeHours('2.25'), '2 h 15 min');
    expect(formatRuntimeHours(null), '');
  });

  group('runtimeForecastView', () {
    test('uses the load of right now and the clock label from the server', () {
      final view = runtimeForecastView(_inverter(1)['battery_estimate'])!;

      expect(view.headline, '~3 h 35 min');
      expect(view.until, 'até ~03:22 da madrugada');
      expect(view.basis, 'pelo consumo de agora (694 W)');
      expect(view.webLine, '~3 h 35 min (até ~03:22 da madrugada)');
      expect(view.loadWatts, closeTo(693.8, 0.01));
    });

    test('reads "~4 h 52 min (até ~04:25 da madrugada)" at 550 W', () {
      final view = runtimeForecastView({
        'estimated_hours': 4.87,
        'forecast': {
          'current_load_w': 550,
          'current_load_minutes': 292,
          'current_load_runs_out_at_label': '04:25 da madrugada',
          'current_load_beyond_horizon': false,
        },
      })!;

      expect(view.webLine, '~4 h 52 min (até ~04:25 da madrugada)');
      expect(view.basis, 'pelo consumo de agora (550 W)');
    });

    test('per inverter: the second inverter has its own number', () {
      final first = runtimeForecastView(_inverter(1)['battery_estimate'])!;
      final second = runtimeForecastView(_inverter(2)['battery_estimate'])!;

      expect(second.headline, '~13 h 44 min');
      expect(second.until, 'até ~13:31 de amanhã');
      expect(second.basis, 'pelo consumo de agora (4 W)');
      expect(second.headline, isNot(first.headline));
    });

    test('beyond the horizon says "Mais de 36 h" without a clock time', () {
      final view = runtimeForecastView({
        'forecast': {
          'current_load_w': 4,
          'current_load_minutes': null,
          'current_load_beyond_horizon': true,
          'current_load_runs_out_at_label': '10:00 de amanhã',
        },
      })!;

      expect(view.headline, 'Mais de 36 h');
      expect(view.until, isNull);
      expect(view.beyondHorizon, isTrue);
      expect(view.webLine, 'Mais de 36 h');
    });

    test('falls back to current_load_runtime, then estimated_hours', () {
      final runtime = runtimeForecastView({
        'estimated_hours': 9,
        'current_load_runtime': {
          'hours': 3.5,
          'load_w': 700.4,
          'beyond_horizon': false,
        },
      })!;
      expect(runtime.headline, '~3 h 30 min');
      expect(runtime.basis, 'pelo consumo de agora (700 W)');
      expect(runtime.until, isNull);

      final hours = runtimeForecastView({
        'estimated_hours': 2.5,
        'average_load_w': 480,
      })!;
      expect(hours.headline, '~2 h 30 min');
      expect(hours.basis, 'pelo consumo recente (480 W)');

      expect(runtimeForecastView({'estimated_hours': null}), isNull);
      expect(runtimeForecastView(null), isNull);
    });
  });

  group('BatteryForecastCard', () {
    testWidgets('shows the message, the tips and where the numbers come from', (
      tester,
    ) async {
      useNarrowPhone(tester);
      addTearDown(tester.view.reset);
      final forecast =
          (_inverter(1)['battery_estimate'] as Map)['forecast']
              as Map<String, dynamic>;
      expect(BatteryForecastCard.hasContent(forecast), isTrue);

      await tester.pumpWidget(app(BatteryForecastCard(forecast: forecast)));

      expect(
        find.text('Previsão da bateria agora · pelo consumo de agora'),
        findsOneWidget,
      );
      expect(find.textContaining('3 h 35 min'), findsWidgets);
      expect(find.textContaining('até ~03:22 da madrugada'), findsWidgets);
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
      expect(tester.takeException(), isNull);
    });

    testWidgets('on the grid it says what happens if the power fails', (
      tester,
    ) async {
      final forecast = {
        'message': 'Se a energia faltar agora, a bateria dura ~5 h.',
        'on_battery': false,
        'current_load_w': 550,
        'current_load_minutes': 300,
        'current_load_runs_out_at_label': '23:10 da noite',
        'tips': ['Evite o chuveiro.'],
        'basis': 'Com base em 14 dias.',
      };
      await tester.pumpWidget(app(BatteryForecastCard(forecast: forecast)));

      expect(
        find.text('Se a energia da rede faltar agora · pelo consumo de agora'),
        findsOneWidget,
      );
      expect(BatteryForecastCard.hasContent({'message': ' '}), isFalse);
      expect(BatteryForecastCard.hasContent({}), isFalse);
    });
  });
}
