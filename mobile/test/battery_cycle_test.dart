import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:moebios_mobile/core/network/report_query.dart';
import 'package:moebios_mobile/core/providers.dart';
import 'package:moebios_mobile/core/theme/app_theme.dart';
import 'package:moebios_mobile/features/dashboard/battery_cycle_card.dart';
import 'package:moebios_mobile/features/dashboard/battery_cycle_models.dart';
import 'package:moebios_mobile/features/reports/reports_screen.dart';

import 'day_timeline_overrides.dart';
import 'support.dart';

/// Contract of `GET /plants/{plant}/reports/battery-cycle`, one inverter per
/// `usage` value: mixed, grid_only and battery.
Map<String, dynamic> cycleJson({
  String date = '2026-11-25',
  String label = '25/11 16h → 26/11 16h',
  String? previous = '2026-11-24',
  String? next,
  bool complete = true,
}) => {
  'cycle_date': date,
  'starts_at': '${date}T16:00:00-03:00',
  'ends_at': '${date}T16:00:00-03:00',
  'label': label,
  'complete': complete,
  'previous_date': previous,
  'next_date': next,
  'inverters': [
    {
      'inverter_id': 1,
      'name': 'Casa 127 V',
      'usage': 'mixed',
      'coverage_percent': 99.2,
      'consumption_kwh': 11.2,
      'solar_kwh': 0,
      'soc_start_percent': 100,
      'soc_min_percent': 62,
      'soc_min_at': '2026-11-25T22:50:00-03:00',
      'soc_min_at_label': '22:50',
      'soc_end_percent': 98,
      'battery_use': {
        'hours': 3.5,
        'discharged_kwh': 2.1,
        'load_kwh': 2.5,
        'soc_start_percent': 100,
        'soc_min_percent': 62,
        'soc_min_at_label': '22:50',
        'periods': [
          {
            'starts_at': '2026-11-25T19:42:00-03:00',
            'ends_at': '2026-11-25T23:10:00-03:00',
            'label': '19:42–23:10',
            'hours': 3.5,
            'discharged_kwh': 2.1,
          },
        ],
        'periods_omitted': {'count': 0, 'hours': 0, 'discharged_kwh': 0},
        'charged_kwh': 0,
      },
      'grid_connected': {
        'hours': 20.5,
        'consumption_kwh': 8.7,
        'grid_kwh': 9.4,
        'charged_kwh': 2.3,
        'discharged_kwh': 0.1,
      },
    },
    {
      'inverter_id': 2,
      'name': 'Casa 220 V',
      'usage': 'grid_only',
      'coverage_percent': 100,
      'consumption_kwh': 11.2,
      'solar_kwh': 0,
      'soc_start_percent': 100,
      'soc_min_percent': 99,
      'soc_min_at': null,
      'soc_min_at_label': null,
      'soc_end_percent': 100,
      'battery_use': null,
      'grid_connected': {
        'hours': 24,
        'consumption_kwh': 11.2,
        'grid_kwh': 11.9,
        'charged_kwh': 0.7,
        'discharged_kwh': 0,
      },
    },
    {
      'inverter_id': 3,
      'name': 'Reserva',
      'usage': 'battery',
      'coverage_percent': 96,
      'consumption_kwh': 14.3,
      'solar_kwh': 1.2,
      'soc_start_percent': 100,
      'soc_min_percent': 20,
      'soc_min_at': '2026-11-26T05:40:00-03:00',
      'soc_min_at_label': '05:40',
      'soc_end_percent': 35,
      'battery_use': {
        'hours': 24,
        'discharged_kwh': 13.4,
        'load_kwh': 14.3,
        'soc_start_percent': 100,
        'soc_min_percent': 20,
        'soc_min_at_label': '05:40',
        'periods': [
          {'label': '16:00–02:10', 'hours': 10.2, 'discharged_kwh': 6.0},
          {'label': '02:30–16:00', 'hours': 13.5, 'discharged_kwh': 7.4},
        ],
        'periods_omitted': {'count': 2, 'hours': 3.2, 'discharged_kwh': 1.1},
        'charged_kwh': 0.4,
      },
      'grid_connected': {
        'hours': 0,
        'consumption_kwh': 0,
        'grid_kwh': 0,
        'charged_kwh': 0,
        'discharged_kwh': 0,
      },
    },
  ],
  'totals': {
    'consumption_kwh': 36.7,
    'solar_kwh': 1.2,
    'battery_hours': 27.5,
    'battery_discharged_kwh': 15.5,
    'grid_consumption_kwh': 19.9,
  },
};

/// An inverter listed by the server without any reading in the cycle.
Map<String, dynamic> _noReadings({int id = 9, String name = 'Sem sinal'}) => {
  'inverter_id': id,
  'name': name,
  'usage': 'grid_only',
  'coverage_percent': null,
  'consumption_kwh': null,
  'solar_kwh': null,
  'soc_start_percent': null,
  'soc_min_percent': null,
  'soc_min_at': null,
  'soc_min_at_label': null,
  'soc_end_percent': null,
  'battery_use': {
    'hours': 0,
    'discharged_kwh': 0,
    'charged_kwh': 0,
    'load_kwh': 0,
    'soc_start_percent': null,
    'soc_min_percent': null,
    'soc_min_at_label': null,
    'periods': [],
    'periods_omitted': {'count': 0, 'hours': 0, 'discharged_kwh': 0},
  },
  'grid_connected': {
    'hours': null,
    'consumption_kwh': null,
    'grid_kwh': null,
    'charged_kwh': null,
    'discharged_kwh': null,
  },
};

/// 26/11/2026 12:00 in Brasília (UTC-3): the cycle that started on the 25th
/// is "de ontem", the one that started on the 26th is "de hoje".
final _now = DateTime.utc(2026, 11, 26, 15);

DioException _http(int status) {
  final options = RequestOptions(path: '/plants/1/reports/battery-cycle');
  return DioException(
    requestOptions: options,
    type: DioExceptionType.badResponse,
    response: Response<Object?>(requestOptions: options, statusCode: status),
  );
}

void main() {
  setUpAll(initPtBr);

  group('parsing', () {
    test('reads the full contract', () {
      final cycle = BatteryCycle.fromJson(cycleJson());

      expect(cycle.cycleDate, '2026-11-25');
      expect(cycle.label, '25/11 16h → 26/11 16h');
      expect(cycle.complete, isTrue);
      expect(cycle.previousDate, '2026-11-24');
      expect(cycle.nextDate, isNull);
      expect(cycle.inverters.map((i) => i.usage), [
        BatteryUsage.mixed,
        BatteryUsage.gridOnly,
        BatteryUsage.battery,
      ]);

      final mixed = cycle.inverters[0];
      expect(mixed.inverterId, 1);
      expect(mixed.name, 'Casa 127 V');
      expect(mixed.consumptionKwh, 11.2);
      expect(mixed.socEndPercent, 98);
      // Whole numbers arrive without a fraction (`100`): still a double.
      expect(mixed.socStartPercent, isA<double>());
      expect(mixed.socStartPercent, 100.0);
      expect(mixed.batteryUse?.chargedKwh, 0.0);
      expect(mixed.socMinAtLabel, '22:50');
      expect(mixed.batteryUse?.hours, 3.5);
      expect(mixed.batteryUse?.dischargedKwh, 2.1);
      expect(mixed.batteryUse?.loadKwh, 2.5);
      expect(mixed.batteryUse?.socMinPercent, 62);
      expect(mixed.batteryUse?.periods.single.label, '19:42–23:10');
      expect(mixed.batteryUse?.periods.single.hours, 3.5);
      expect(mixed.gridConnected?.hours, 20.5);
      expect(mixed.gridConnected?.consumptionKwh, 8.7);
      expect(mixed.gridConnected?.gridKwh, 9.4);
      expect(mixed.gridConnected?.chargedKwh, 2.3);

      expect(cycle.inverters[1].batteryUse, isNull);
      expect(cycle.inverters[1].gridConnected?.hours, 24);
      expect(cycle.inverters[2].batteryUse?.periodsOmitted, 2);
      expect(cycle.inverters[2].batteryUse?.chargedKwh, 0.4);

      expect(cycle.totals.consumptionKwh, 36.7);
      expect(cycle.totals.batteryHours, 27.5);
      expect(cycle.totals.batteryDischargedKwh, 15.5);
      expect(cycle.totals.gridConsumptionKwh, 19.9);
    });

    test(
      'periods_omitted is read as an object and, leniently, as a number',
      () {
        int omitted(Object? value) =>
            BatteryUse.fromJson({'periods_omitted': value}).periodsOmitted;

        expect(omitted({'count': 3, 'hours': 1.5, 'discharged_kwh': 0.7}), 3);
        expect(omitted({'count': 0, 'hours': 0, 'discharged_kwh': 0}), 0);
        expect(omitted(4), 4);
        expect(omitted(2.0), 2);
        expect(omitted(null), 0);
        expect(omitted({'hours': 1}), 0);
      },
    );

    test('an inverter without readings is told apart from a quiet one', () {
      final empty = BatteryCycleInverter.fromJson(_noReadings());
      expect(empty.hasReadings, isFalse);

      final quiet = BatteryCycleInverter.fromJson({
        ..._noReadings(),
        'consumption_kwh': 0,
      });
      expect(quiet.hasReadings, isTrue);

      final used = BatteryCycleInverter.fromJson({
        ..._noReadings(),
        'battery_use': {'hours': 0.5, 'discharged_kwh': 0.2, 'periods': []},
      });
      expect(used.hasReadings, isTrue);
    });

    test('null, missing and wrongly typed fields stay null', () {
      final cycle = BatteryCycle.fromJson({
        'cycle_date': null,
        'label': null,
        'complete': null,
        'inverters': [
          {
            'inverter_id': 7,
            'name': null,
            'usage': null,
            'consumption_kwh': null,
            'battery_use': {
              'hours': null,
              'discharged_kwh': 'abc',
              'periods': [
                {'label': null, 'hours': null},
                'lixo',
              ],
              'periods_omitted': null,
            },
            'grid_connected': {'hours': null},
          },
          'lixo',
        ],
        'totals': null,
      });

      expect(cycle.cycleDate, isNull);
      expect(cycle.label, '');
      expect(cycle.complete, isFalse);
      final inverter = cycle.inverters.first;
      expect(inverter.name, 'Inversor');
      expect(inverter.usage, BatteryUsage.unknown);
      expect(inverter.consumptionKwh, isNull);
      expect(inverter.batteryUse?.hours, isNull);
      expect(inverter.batteryUse?.dischargedKwh, isNull);
      expect(inverter.batteryUse?.periodsOmitted, 0);
      expect(inverter.batteryUse?.periods.first.label, isNull);
      expect(inverter.gridConnected?.hours, isNull);
      expect(cycle.totals.consumptionKwh, isNull);
      expect(BatteryCycle.fromJson(const {}).inverters, isEmpty);
    });

    test('pt-BR wording: decimal comma, dash for a missing number', () {
      expect(cycleKwh(2.1), '2,1 kWh');
      expect(cycleKwh(1234.56), '1.234,6 kWh');
      expect(cycleKwh(null), '—');
      expect(cycleHours(3.5), '3,5 h');
      expect(cycleHours(4), '4 h');
      expect(cycleHours(20.5), '20,5 h');
      expect(cycleHours(null), '—');
      expect(
        batteryUseSocLine(
          const BatteryUse(
            socStartPercent: 100,
            socMinPercent: 61.6,
            socMinAtLabel: '22:50',
          ),
        ),
        'SoC 100% → mín 62% (22:50)',
      );
      expect(batteryUseSocLine(null), 'SoC — → mín —');
      expect(gridConnectedLine(null), 'Consumo — · Carregou —');
    });
  });

  group('card', () {
    Future<void> pump(
      WidgetTester tester,
      Future<BatteryCycle> Function(BatteryCycleQuery query) load, {
      GoRouter? router,
      double width = 360,
      DateTime? now,
    }) async {
      useNarrowPhone(tester, width: width, height: 8000);
      addTearDown(tester.view.reset);
      final overrides = [
        batteryCycleProvider.overrideWith((ref, query) => load(query)),
      ];
      final card = SingleChildScrollView(
        child: BatteryCycleCard(
          plantId: 1,
          now: now ?? _now,
          key: const ValueKey('card'),
        ),
      );
      if (router == null) {
        await tester.pumpWidget(app(card, overrides: overrides));
      } else {
        await tester.pumpWidget(
          ProviderScope(
            overrides: overrides,
            child: MaterialApp.router(
              theme: AppTheme.light(),
              routerConfig: router,
            ),
          ),
        );
      }
      await tester.pumpAndSettle();
    }

    final cardFinder = find.byKey(const ValueKey('battery-cycle-card'));

    IconButton button(WidgetTester tester, String key) =>
        tester.widget<IconButton>(find.byKey(ValueKey(key)));

    testWidgets('shows battery use apart from grid-connected consumption', (
      tester,
    ) async {
      final queries = <BatteryCycleQuery>[];
      await pump(tester, (query) async {
        queries.add(query);
        return BatteryCycle.fromJson(cycleJson());
      });

      // The first request asks for the last complete cycle (no date).
      expect(queries.single.plantId, 1);
      expect(queries.single.date, isNull);

      expect(find.text('Bateria · ciclo de ontem'), findsOneWidget);
      expect(find.text('25/11 16h → 26/11 16h'), findsOneWidget);

      // usage = mixed: battery block, then the grid block.
      expect(find.text('Casa 127 V'), findsOneWidget);
      expect(find.text('Bateria em uso · 3,5 h'), findsOneWidget);
      expect(find.text('19:42–23:10'), findsOneWidget);
      expect(find.text('Descarregou 2,1 kWh'), findsOneWidget);
      expect(find.text('SoC 100% → mín 62% (22:50)'), findsOneWidget);
      expect(find.text('Rede conectada · 20,5 h'), findsOneWidget);
      expect(find.text('Consumo 8,7 kWh · Carregou 2,3 kWh'), findsOneWidget);

      // usage = grid_only: the battery was not used.
      expect(find.text('Casa 220 V'), findsOneWidget);
      expect(
        find.text('Bateria não usada — rede conectada o ciclo todo'),
        findsOneWidget,
      );
      expect(find.text('Consumo 11,2 kWh · Carregou 0,7 kWh'), findsOneWidget);

      // usage = battery: no empty "Rede conectada · 0 h" block.
      expect(find.text('Reserva'), findsOneWidget);
      expect(find.text('Bateria em uso · 24 h'), findsOneWidget);
      expect(find.text('16:00–02:10'), findsOneWidget);
      expect(find.text('02:30–16:00'), findsOneWidget);
      expect(find.text('e mais 2 períodos'), findsOneWidget);
      expect(find.text('Descarregou 13,4 kWh'), findsOneWidget);
      // Charged while on battery only when there was some.
      expect(find.text('Carregou 0,4 kWh'), findsOneWidget);
      expect(find.text('Carregou 0,0 kWh'), findsNothing);
      expect(find.text('SoC 100% → mín 20% (05:40)'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('cycle-grid-connected')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('cycle-battery-use')), findsNWidgets(2));
      expect(find.byKey(const ValueKey('cycle-grid-only')), findsOneWidget);

      // One "Ver ciclo completo" per inverter, never mixing banks.
      expect(find.text('Ver ciclo completo'), findsNWidgets(3));
      expect(tester.takeException(), isNull);
    });

    for (final width in [320.0, 360.0, 430.0]) {
      testWidgets(
        'lays out without overflow at ${width.toInt()} dp, large text',
        (tester) async {
          tester.platformDispatcher.textScaleFactorTestValue = 1.3;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          await pump(
            tester,
            (query) async => BatteryCycle.fromJson(
              cycleJson(date: '2026-11-26', complete: false),
            ),
            width: width,
          );

          expect(find.text('Em andamento até 16h'), findsOneWidget);
          expect(find.text('Bateria · ciclo de hoje'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets('previous is enabled and next is off at the last cycle', (
      tester,
    ) async {
      await pump(tester, (query) async => BatteryCycle.fromJson(cycleJson()));

      expect(button(tester, 'battery-cycle-previous').onPressed, isNotNull);
      expect(button(tester, 'battery-cycle-next').onPressed, isNull);
    });

    testWidgets('both arrows off when the server gives no neighbours', (
      tester,
    ) async {
      await pump(
        tester,
        (query) async =>
            BatteryCycle.fromJson(cycleJson(previous: null, next: null)),
      );

      expect(button(tester, 'battery-cycle-previous').onPressed, isNull);
      expect(button(tester, 'battery-cycle-next').onPressed, isNull);
    });

    testWidgets('arrows walk between cycles with the dates the server gave', (
      tester,
    ) async {
      final queries = <BatteryCycleQuery>[];
      await pump(tester, (query) async {
        queries.add(query);
        return switch (query.date) {
          '2026-11-24' => BatteryCycle.fromJson(
            cycleJson(
              date: '2026-11-24',
              label: '24/11 16h → 25/11 16h',
              previous: null,
              next: '2026-11-25',
            ),
          ),
          _ => BatteryCycle.fromJson(cycleJson()),
        };
      });

      await tester.tap(find.byKey(const ValueKey('battery-cycle-previous')));
      await tester.pumpAndSettle();

      expect(queries.last.date, '2026-11-24');
      expect(find.text('24/11 16h → 25/11 16h'), findsOneWidget);
      expect(find.text('Bateria · ciclo de 24/11'), findsOneWidget);
      expect(button(tester, 'battery-cycle-previous').onPressed, isNull);
      expect(button(tester, 'battery-cycle-next').onPressed, isNotNull);

      await tester.tap(find.byKey(const ValueKey('battery-cycle-next')));
      await tester.pumpAndSettle();

      expect(queries.last.date, '2026-11-25');
      expect(find.text('Bateria · ciclo de ontem'), findsOneWidget);
    });

    testWidgets('null numbers are shown as a dash, in all three usages', (
      tester,
    ) async {
      await pump(tester, (query) async {
        return BatteryCycle.fromJson({
          'cycle_date': '2026-11-25',
          'label': '25/11 16h → 26/11 16h',
          'complete': true,
          'previous_date': null,
          'next_date': null,
          'inverters': [
            {
              'inverter_id': 1,
              'name': 'A',
              'usage': 'mixed',
              'coverage_percent': 90,
              'battery_use': {'hours': null, 'periods': []},
              'grid_connected': {'hours': null},
            },
            {
              'inverter_id': 2,
              'name': 'B',
              'usage': 'grid_only',
              'coverage_percent': 90,
            },
            {
              'inverter_id': 3,
              'name': 'C',
              'usage': 'battery',
              'coverage_percent': 90,
            },
          ],
          'totals': {},
        });
      });

      expect(find.text('Bateria em uso · —'), findsNWidgets(2));
      expect(find.text('Descarregou —'), findsNWidgets(2));
      expect(find.text('SoC — → mín —'), findsNWidgets(2));
      expect(find.text('Rede conectada · —'), findsOneWidget);
      expect(find.text('Consumo — · Carregou —'), findsNWidgets(2));
      expect(
        find.text('Bateria não usada — rede conectada o ciclo todo'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('an inverter without readings says so instead of dashes', (
      tester,
    ) async {
      final json = cycleJson();
      (json['inverters'] as List).add(_noReadings());
      await pump(tester, (query) async => BatteryCycle.fromJson(json));

      expect(find.text('Sem sinal'), findsOneWidget);
      expect(find.text('Sem leituras neste ciclo'), findsOneWidget);
      // The other three inverters keep their blocks and buttons; this one has
      // nothing to open in Relatórios.
      expect(find.text('Ver ciclo completo'), findsNWidgets(3));
      expect(find.byKey(const ValueKey('battery-cycle-open-9')), findsNothing);
      expect(find.text('Bateria em uso · —'), findsNothing);
      expect(find.text('Consumo — · Carregou —'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    group('title follows the date, not the completeness', () {
      Future<void> pumpDate(
        WidgetTester tester,
        String date, {
        required bool complete,
        DateTime? now,
      }) => pump(
        tester,
        (query) async =>
            BatteryCycle.fromJson(cycleJson(date: date, complete: complete)),
        now: now,
      );

      testWidgets(
        'started yesterday: "de ontem", still running in the morning',
        (tester) async {
          // 26/11 09:00 in Brasília: yesterday's cycle ends at 16h today.
          await pumpDate(
            tester,
            '2026-11-25',
            complete: false,
            now: DateTime.utc(2026, 11, 26, 12),
          );

          expect(find.text('Bateria · ciclo de ontem'), findsOneWidget);
          expect(find.text('Em andamento até 16h'), findsOneWidget);
        },
      );

      testWidgets('complete cycle of yesterday has no "em andamento" badge', (
        tester,
      ) async {
        await pumpDate(tester, '2026-11-25', complete: true);

        expect(find.text('Bateria · ciclo de ontem'), findsOneWidget);
        expect(find.text('Em andamento até 16h'), findsNothing);
      });

      testWidgets('started today: "de hoje"', (tester) async {
        await pumpDate(tester, '2026-11-26', complete: false);

        expect(find.text('Bateria · ciclo de hoje'), findsOneWidget);
        expect(find.text('Em andamento até 16h'), findsOneWidget);
      });

      testWidgets('any other day: "de DD/MM"', (tester) async {
        await pumpDate(tester, '2026-11-20', complete: true);

        expect(find.text('Bateria · ciclo de 20/11'), findsOneWidget);
      });

      testWidgets('"today" is the date in Brasília, not in UTC', (
        tester,
      ) async {
        // 26/11 01:00 UTC is still 25/11 22:00 in Brasília.
        await pumpDate(
          tester,
          '2026-11-25',
          complete: false,
          now: DateTime.utc(2026, 11, 26, 1),
        );

        expect(find.text('Bateria · ciclo de hoje'), findsOneWidget);
      });
    });

    testWidgets('a 404 hides the card without breaking the screen', (
      tester,
    ) async {
      await pump(tester, (query) async => throw _http(404));

      expect(cardFinder, findsNothing);
      expect(find.text('Bateria · ciclo de ontem'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('any other error and an empty answer also hide the card', (
      tester,
    ) async {
      await pump(tester, (query) async => throw StateError('boom'));
      expect(cardFinder, findsNothing);
      expect(tester.takeException(), isNull);

      await pump(tester, (query) async => BatteryCycle.fromJson(const {}));
      expect(cardFinder, findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a failed neighbour keeps the shown cycle and offers retry', (
      tester,
    ) async {
      var failing = true;
      await pump(tester, (query) async {
        if (query.date == '2026-11-24' && failing) {
          throw _http(500);
        }
        return BatteryCycle.fromJson(
          query.date == null
              ? cycleJson()
              : cycleJson(
                  date: '2026-11-24',
                  label: '24/11 16h → 25/11 16h',
                  previous: null,
                  next: '2026-11-25',
                ),
        );
      });

      await tester.tap(find.byKey(const ValueKey('battery-cycle-previous')));
      await tester.pumpAndSettle();

      expect(cardFinder, findsOneWidget);
      expect(find.text('25/11 16h → 26/11 16h'), findsOneWidget);
      expect(
        find.text('Não foi possível abrir este ciclo agora.'),
        findsOneWidget,
      );

      failing = false;
      await tester.tap(find.byKey(const ValueKey('battery-cycle-retry')));
      await tester.pumpAndSettle();

      expect(find.text('24/11 16h → 25/11 16h'), findsOneWidget);
      expect(
        find.text('Não foi possível abrir este ciclo agora.'),
        findsNothing,
      );
    });

    testWidgets('"Ver ciclo completo" opens Relatórios on that cycle', (
      tester,
    ) async {
      final router = GoRouter(
        initialLocation: '/dashboard',
        routes: [
          GoRoute(
            path: '/dashboard',
            builder: (context, state) => Scaffold(
              body: SingleChildScrollView(
                child: BatteryCycleCard(plantId: 1, now: _now),
              ),
            ),
          ),
          GoRoute(
            path: '/reports',
            builder: (context, state) =>
                const Scaffold(body: Text('TELA DE RELATÓRIOS')),
          ),
        ],
      );
      addTearDown(router.dispose);
      await pump(
        tester,
        (query) async => BatteryCycle.fromJson(cycleJson()),
        router: router,
      );

      await tester.tap(find.byKey(const ValueKey('battery-cycle-open-2')));
      await tester.pumpAndSettle();

      expect(find.text('TELA DE RELATÓRIOS'), findsOneWidget);
      final container = ProviderScope.containerOf(
        tester.element(find.text('TELA DE RELATÓRIOS')),
      );
      final launch = container.read(reportsLaunchProvider);
      expect(launch?.date, '2026-11-25');
      expect(launch?.inverterId, 2);
    });
  });

  group('Relatórios opens on the requested cycle', () {
    final queries = <ReportQuery>[];

    List<Override> overrides({ReportsLaunch? launch}) => [
      ...dayTimelineStandIn(),
      ...averagePeriodStandIn(),
      ...batteryViewStandIn(),
      selectedPlantProvider.overrideWith(() => FixedPlant(1)),
      dashboardProvider(1)
          .overrideWith((ref) async => fixture('hybrid_dashboard.json')),
      energyReportProvider.overrideWith((ref, query) async {
        queries.add(query);
        return fixture('hybrid_report.json');
      }),
      if (launch != null)
        reportsLaunchProvider.overrideWith(() => _PresetLaunch(launch)),
    ];

    setUp(queries.clear);

    testWidgets('a request made before the tab exists is applied once', (
      tester,
    ) async {
      // Wide enough for the existing filter row, whose layout is not under
      // test (flutter_test draws every glyph one em wide).
      useNarrowPhone(tester, width: 900, height: 12000);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        app(
          const ReportsScreen(),
          overrides: overrides(
            launch: const ReportsLaunch(date: '2026-11-25', inverterId: 2),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final query = queries.last;
      expect(query.date, '2026-11-25');
      expect(query.dateMode, 'battery_cycle');
      expect(query.inverterId, 2);
      expect(query.scale, 'date');
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Bateria'))
            .selected,
        isTrue,
      );
      expect(
        ProviderScope.containerOf(tester.element(find.byType(ReportsScreen)))
            .read(reportsLaunchProvider),
        isNull,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('a request made while the tab is alive is applied too', (
      tester,
    ) async {
      useNarrowPhone(tester, width: 900, height: 12000);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        app(const ReportsScreen(), overrides: overrides()),
      );
      await tester.pumpAndSettle();
      // Relatórios opens on Meu dia, which does not read the energy report.
      expect(queries, isEmpty);

      ProviderScope.containerOf(tester.element(find.byType(ReportsScreen)))
          .read(reportsLaunchProvider.notifier)
          .open(const ReportsLaunch(date: '2026-11-24', inverterId: 1));
      await tester.pumpAndSettle();

      final query = queries.last;
      expect(query.date, '2026-11-24');
      expect(query.dateMode, 'battery_cycle');
      expect(query.inverterId, 1);
      expect(
        ProviderScope.containerOf(tester.element(find.byType(ReportsScreen)))
            .read(reportsLaunchProvider),
        isNull,
      );
      expect(tester.takeException(), isNull);
    });
  });
}

class _PresetLaunch extends ReportsLaunchNotifier {
  _PresetLaunch(this.launch);

  final ReportsLaunch launch;

  @override
  ReportsLaunch? build() => launch;
}
