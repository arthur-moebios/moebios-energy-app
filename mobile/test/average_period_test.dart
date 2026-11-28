import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/core/auth/auth_repository.dart';
import 'package:moebios_mobile/core/network/api_client.dart';
import 'package:moebios_mobile/core/network/report_query.dart';
import 'package:moebios_mobile/core/providers.dart';
import 'package:moebios_mobile/core/theme/app_theme.dart';
import 'package:moebios_mobile/features/reports/common/average_period.dart';
import 'package:moebios_mobile/features/reports/modes/mode_models.dart';
import 'package:moebios_mobile/features/reports/modes/mode_prefs.dart';
import 'package:moebios_mobile/features/reports/reports_screen.dart';

import 'day_timeline_overrides.dart';
import 'support.dart';

// ---------------------------------------------------------------- helpers

/// Says, in the answer, how much history is behind the average: the days
/// asked for and, per inverter, the days with a measurement, since when and
/// how many of them were complete.
void _setHistory(
  Map<String, dynamic> report, {
  required int requested,
  Map<int, ({int withData, String? first, int sun, int rest})> byInverter =
      const {},
}) {
  final summary = report['planning_summary'] as Map<String, dynamic>;
  summary['days_requested'] = requested;
  summary['analysis_days'] = requested;
  for (final inverter
      in (summary['inverters'] as List).cast<Map<String, dynamic>>()) {
    inverter['days_requested'] = requested;
    final h = byInverter[inverter['inverter_id']];
    if (h != null) {
      inverter['days_with_data'] = h.withData;
      inverter['first_day'] = h.first;
      (inverter['day'] as Map<String, dynamic>)['complete_periods'] = h.sun;
      (inverter['night'] as Map<String, dynamic>)['complete_periods'] = h.rest;
    }
  }
}

/// The names the owner gave, in the answer and in the dashboard.
void _name(Map<String, dynamic> report, String first, String second) {
  final list = ((report['planning_summary'] as Map)['inverters'] as List)
      .cast<Map<String, dynamic>>();
  list[0]['name'] = first;
  list[1]['name'] = second;
  final top = (report['inverters'] as List?)?.cast<Map<String, dynamic>>();
  if (top != null && top.length > 1) {
    top[0]['nickname'] = first;
    top[1]['nickname'] = second;
  }
}

/// This year, so the notice says "12/10" whatever year the suite runs in.
final _thisYear = DateTime.now().year;

final _history47 = (withData: 47, first: '$_thisYear-10-12', sun: 46, rest: 46);

/// The answer of Modos for an inverter whose history covers the period: no
/// notice. [old] is an answer from before the days of history were sent.
ModesReport _modes({bool old = false}) {
  final json = fixture('modes_127v.json');
  if (old) {
    json
      ..remove('days_requested')
      ..remove('days_with_data')
      ..remove('first_day');
  } else {
    json
      ..['days_requested'] = 7
      ..['days_with_data'] = 7;
  }
  return ModesReport.fromJson(json);
}

/// What the screens are asked, and what they get.
class _Server {
  final energy = <ReportQuery>[];
  final modes = <ModesQuery>[];

  /// An answer for a query; null leaves it to [_Server.answer].
  Future<Map<String, dynamic>> Function(_Server server, ReportQuery query)?
  energyHandler;
  Future<ModesReport> Function(_Server server, ModesQuery query)? modesHandler;

  /// Applied to every answer, with the period asked for.
  void Function(Map<String, dynamic> data, int period)? shape;

  Map<String, dynamic> answer(ReportQuery query) {
    final period = query.scale == 'day' ? query.days : query.summaryDays;
    final Map<String, dynamic> data;
    if (query.scale == 'day') {
      data = fixture(switch (query.inverterId) {
        2 => 'simulation_220v.json',
        null => 'simulation_plant.json',
        _ => 'simulation_127v.json',
      });
    } else if (query.inverterId == null) {
      data = fixture(
        period >= 30 ? 'planning_month.json' : 'planning_week.json',
      );
    } else {
      // Histórico and Bateria: no average of the period in the answer.
      return fixture('history_day.json');
    }
    _name(data, '127v', '220v');
    _setHistory(data, requested: period);
    shape?.call(data, period);
    return data;
  }
}

Future<_Server> _pump(
  WidgetTester tester, {
  int? saved,
  MemoryAveragePeriodStore? store,
  _Server? server,
  ThemeData? theme,
  double width = 900,
}) async {
  useNarrowPhone(tester, width: width, height: 14000);
  addTearDown(tester.view.reset);
  final srv = server ?? _Server();
  final dashboard = fixture('hybrid_dashboard.json');
  final list = (dashboard['inverters'] as List).cast<Map<String, dynamic>>();
  list[0]['nickname'] = '127v';
  list[1]['nickname'] = '220v';
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...dayTimelineStandIn(),
        ...batteryViewStandIn(),
        ...averagePeriodStandIn(saved, store),
        modesPrefsStoreProvider.overrideWithValue(_ModesMemory()),
        selectedPlantProvider.overrideWith(() => FixedPlant(1)),
        dashboardProvider(1).overrideWith((ref) async => dashboard),
        energyReportProvider.overrideWith((ref, query) {
          srv.energy.add(query);
          final handler = srv.energyHandler;
          return handler != null
              ? handler(srv, query)
              : Future.value(srv.answer(query));
        }),
        modesProvider.overrideWith((ref, query) {
          srv.modes.add(query);
          final handler = srv.modesHandler;
          return handler != null ? handler(srv, query) : Future.value(_modes());
        }),
      ],
      child: MaterialApp(
        theme: theme ?? AppTheme.light(),
        home: const Scaffold(body: ReportsScreen()),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return srv;
}

class _ModesMemory implements ModesPrefsStore {
  @override
  Future<ModesChoice> load(int plantId, int inverterId) async =>
      const ModesChoice();

  @override
  Future<void> save(int plantId, int inverterId, ModesChoice choice) async {}
}

Future<void> _tab(WidgetTester tester, String label) async {
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

/// Opens the "Período da média" menu and picks [days].
///
/// It only pumps for the time of the menu, never "until it settles": while a
/// long period is being calculated the screen has a spinner that never stops.
Future<void> _choose(WidgetTester tester, int days, {int from = 7}) async {
  Future<void> moment() async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
  }

  await tester.tap(find.byKey(ValueKey('average-period-$from')));
  await moment();
  await tester.tap(find.byKey(ValueKey('average-period-option-$days')).last);
  await moment();
}

String _noticeOf(int index) => 'average-notice-$index';

// ------------------------------------------------------------------ tests

void main() {
  setUpAll(initPtBr);

  group('the period, in words', () {
    test('seven options, 7 days to 12 months', () {
      expect(averagePeriodOptions, [7, 14, 21, 30, 90, 180, 365]);
      expect(defaultAveragePeriod, 7);
      expect(
        [for (final d in averagePeriodOptions) averagePeriodLabel(d)],
        [
          '7 dias',
          '14 dias',
          '21 dias',
          '30 dias',
          '3 meses',
          '6 meses',
          '12 meses',
        ],
      );
      expect(averagePeriodPhrase(7), 'dos últimos 7 dias');
      expect(averagePeriodPhrase(30), 'dos últimos 30 dias');
      expect(averagePeriodPhrase(180), 'dos últimos 6 meses');
      expect(averagePeriodCalculating(180), 'Calculando a média de 6 meses…');
      expect(isAveragePeriod(30), isTrue);
      expect(isAveragePeriod(15), isFalse);
      expect(isAveragePeriod(1), isFalse);
      expect(isAveragePeriod(null), isFalse);
    });
  });

  group('the notice about a short history', () {
    // Fixed, so the year the suite runs in does not matter.
    final now = DateTime(2026, 11, 28);

    test('says since when, how many days and how many were complete', () {
      const history = AverageHistory(
        requested: 180,
        withData: 47,
        firstDay: '2026-10-12',
        used: 46,
      );
      expect(
        shortHistoryNotice(history, now: now),
        'Este inversor tem medição desde 12/10: 47 dias. A média usa os 46 dias completos.',
      );
    });

    test('only when there are fewer days than the period asked for', () {
      AverageHistory h(int? requested, int? withData) => AverageHistory(
        requested: requested,
        withData: withData,
        firstDay: '2026-10-12',
        used: 5,
      );
      expect(shortHistoryNotice(h(30, 30), now: now), isNull);
      expect(shortHistoryNotice(h(30, 31), now: now), isNull);
      expect(shortHistoryNotice(h(30, 29), now: now), isNotNull);
      // An old answer without the new fields says nothing.
      expect(shortHistoryNotice(h(null, null), now: now), isNull);
      expect(shortHistoryNotice(h(30, null), now: now), isNull);
      expect(shortHistoryNotice(h(null, 5), now: now), isNull);
    });

    test('names the inverter when there are several, as the website does', () {
      const history = AverageHistory(
        name: '127v',
        requested: 30,
        withData: 5,
        firstDay: '2026-11-23',
        used: 4,
      );
      expect(
        shortHistoryNotice(history, named: true, now: now),
        '127v: medição desde 23/11 (5 dias). A média usa os 4 dias completos.',
      );
      expect(
        shortHistoryNotice(history, now: now),
        startsWith('Este inversor tem'),
      );
    });

    test('one day is said in the singular', () {
      const history = AverageHistory(
        requested: 30,
        withData: 1,
        firstDay: '2026-11-27',
        used: 1,
      );
      expect(
        shortHistoryNotice(history, now: now),
        'Este inversor tem medição desde 27/11: 1 dia. A média usa o 1 dia completo.',
      );
    });

    test('the year is said when the first day is not of this year', () {
      const history = AverageHistory(
        requested: 365,
        withData: 200,
        firstDay: '2025-12-02',
        used: 190,
      );
      expect(
        shortHistoryNotice(history, now: DateTime(2026, 6, 1)),
        'Este inversor tem medição desde 02/12/2025: 200 dias. A média usa os 190 dias completos.',
      );
    });

    test('no complete day, no measurement and no first day are said', () {
      expect(
        shortHistoryNotice(
          const AverageHistory(
            requested: 30,
            withData: 2,
            firstDay: '2026-11-26',
            used: 0,
          ),
          now: now,
        ),
        'Este inversor tem medição desde 26/11: 2 dias. Ainda não há dia completo para a média.',
      );
      expect(
        shortHistoryNotice(
          const AverageHistory(requested: 30, withData: 0),
          now: now,
        ),
        'Este inversor ainda não tem medição neste período.',
      );
      expect(
        shortHistoryNotice(
          const AverageHistory(name: '220v', requested: 30, withData: 0),
          named: true,
          now: now,
        ),
        '220v: ainda sem medição neste período.',
      );
      expect(
        shortHistoryNotice(
          const AverageHistory(requested: 30, withData: 9),
          now: now,
        ),
        'Este inversor tem medição: 9 dias.',
      );
    });

    test(
      'Planejamento and Simulações: one line per inverter that is short',
      () {
        final report = fixture('planning_month.json');
        _name(report, '127v', '220v');
        _setHistory(
          report,
          requested: 180,
          byInverter: {
            1: _history47,
            2: (withData: 180, first: '$_thisYear-05-31', sun: 180, rest: 180),
          },
        );
        expect(averageHistoryNotices(report, inverterId: 1), [
          'Este inversor tem medição desde 12/10: 47 dias. A média usa os 46 dias completos.',
        ]);
        expect(averageHistoryNotices(report, inverterId: 2), isEmpty);
        // The whole plant says which inverter each line is about.
        expect(averageHistoryNotices(report), [
          '127v: medição desde 12/10 (47 dias). A média usa os 46 dias completos.',
        ]);
        expect(averageHistoryNotices(null), isEmpty);
        expect(averageHistoryNotices(const {}), isEmpty);
      },
    );
  });

  group('kept on the device', () {
    Future<ProviderContainer> open(AveragePeriodStore store) async {
      final container = ProviderContainer(
        overrides: [averagePeriodStoreProvider.overrideWithValue(store)],
      );
      addTearDown(container.dispose);
      await container.read(averagePeriodProvider.future);
      return container;
    }

    test('opens on 7 days when nothing was chosen', () async {
      final container = await open(MemoryAveragePeriodStore());
      expect(container.read(averagePeriodProvider).value, 7);
    });

    test('opens on what was chosen the last time', () async {
      final container = await open(MemoryAveragePeriodStore(180));
      expect(container.read(averagePeriodProvider).value, 180);
    });

    test('a storage that fails opens on 7 days', () async {
      final container = await open(_BrokenStore());
      expect(container.read(averagePeriodProvider).value, 7);
    });

    test('a value the server would refuse is not used', () async {
      final container = await open(MemoryAveragePeriodStore(15));
      expect(container.read(averagePeriodProvider).value, 7);
    });

    test(
      'choosing saves, the same again does not, a wrong one is ignored',
      () async {
        final store = MemoryAveragePeriodStore();
        final container = await open(store);
        final notifier = container.read(averagePeriodProvider.notifier);
        notifier.choose(30);
        notifier.choose(30);
        notifier.choose(15);
        notifier.choose(365);
        expect(container.read(averagePeriodProvider).value, 365);
        expect(store.saves, [30, 365]);
        expect(store.days, 365);
      },
    );
  });

  group('the long requests have time to finish', () {
    late _Adapter adapter;
    late ApiClient api;

    setUp(() {
      adapter = _Adapter();
      api = ApiClient(
        _Auth(),
        dio: Dio(
          BaseOptions(
            baseUrl: 'https://example.test/api/v1',
            receiveTimeout: const Duration(seconds: 20),
          ),
        )..httpClientAdapter = adapter,
      );
    });

    ReportQuery query({
      String scale = 'day',
      int days = 180,
      int summary = 180,
    }) => ReportQuery(
      plantId: 1,
      inverterId: 1,
      date: '2026-11-28',
      dateMode: 'day',
      dayStartHour: 10,
      dayEndHour: 16,
      scale: scale,
      days: days,
      summaryDays: summary,
    );

    test('the energy report waits 45 seconds and sends the period', () async {
      await api.energyReport(query());
      final sent = adapter.sent.single;
      expect(sent.receiveTimeout, const Duration(seconds: 45));
      expect(sent.path, endsWith('/plants/1/reports/energy'));
      expect(sent.queryParameters['scale'], 'day');
      expect(sent.queryParameters['days'], 180);
      expect(sent.queryParameters['summary_days'], 180);
    });

    test('the modes wait 45 seconds and send the period', () async {
      await api.modes(1, 7, days: 90);
      final sent = adapter.sent.single;
      expect(sent.receiveTimeout, const Duration(seconds: 45));
      expect(sent.path, endsWith('/plants/1/inverters/7/modes'));
      expect(sent.queryParameters['days'], 90);
    });

    test('the other requests keep the usual 20 seconds', () async {
      await api.plants();
      expect(adapter.sent.single.receiveTimeout, const Duration(seconds: 20));
    });
  });

  group('the selector in the three tabs', () {
    testWidgets('seven options, 7 days is the first', (tester) async {
      await _pump(tester);
      await _tab(tester, 'Planejamento');
      expect(find.text('Período da média'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('average-period-7')));
      await tester.pumpAndSettle();
      for (final days in averagePeriodOptions) {
        expect(
          find.byKey(ValueKey('average-period-option-$days')),
          findsWidgets,
          reason: '$days',
        );
      }
      for (final label in [
        '7 dias',
        '14 dias',
        '21 dias',
        '30 dias',
        '3 meses',
        '6 meses',
        '12 meses',
      ]) {
        expect(find.text(label), findsWidgets, reason: label);
      }
      expect(find.text('90 dias'), findsNothing);
    });

    testWidgets('Simulações asks for the period in days and in the summary', (
      tester,
    ) async {
      final server = await _pump(tester);
      await _tab(tester, 'Simulações');
      expect(server.energy.last.scale, 'day');
      expect(server.energy.last.days, 7);
      expect(server.energy.last.summaryDays, 7);

      await _choose(tester, 180);
      expect(server.energy.last.scale, 'day');
      expect(server.energy.last.days, 180);
      expect(server.energy.last.summaryDays, 180);
      expect(server.energy.last.inverterId, 1);
      expect(find.byKey(const ValueKey('simulation-period')), findsOneWidget);
    });

    testWidgets('Planejamento asks for the period in the summary', (
      tester,
    ) async {
      final server = await _pump(tester);
      await _tab(tester, 'Planejamento');
      expect(server.energy.last.summaryDays, 7);
      await _choose(tester, 21);
      expect(server.energy.last.summaryDays, 21);
      expect(server.energy.last.scale, 'date');
      expect(server.energy.last.inverterId, isNull);
    });

    testWidgets('Modos asks for the period in days', (tester) async {
      final server = await _pump(tester);
      await _tab(tester, 'Modos');
      expect(server.modes.last.days, 7);
      expect(
        find.byKey(const ValueKey('modes-period-selector')),
        findsOneWidget,
      );
      await _choose(tester, 90);
      expect(server.modes.last.days, 90);
      expect(server.modes.last.inverterId, isNotNull);
      expect(find.byKey(const ValueKey('average-period-90')), findsOneWidget);
    });

    testWidgets('the other tabs keep asking for the usual 7', (tester) async {
      final server = await _pump(tester, saved: 365);
      await _tab(tester, 'Histórico');
      expect(server.energy.last.summaryDays, 7);
      expect(find.text('Período da média'), findsNothing);
    });

    testWidgets('one choice for the three tabs', (tester) async {
      final server = await _pump(tester);
      await _tab(tester, 'Planejamento');
      await _choose(tester, 30);
      await _tab(tester, 'Simulações');
      expect(find.byKey(const ValueKey('average-period-30')), findsOneWidget);
      expect(server.energy.last.days, 30);
      expect(server.energy.last.summaryDays, 30);
      await _choose(tester, 180, from: 30);
      await _tab(tester, 'Modos');
      expect(find.byKey(const ValueKey('average-period-180')), findsOneWidget);
      expect(server.modes.last.days, 180);
      await _tab(tester, 'Planejamento');
      expect(find.byKey(const ValueKey('average-period-180')), findsOneWidget);
      expect(server.energy.last.summaryDays, 180);
    });

    testWidgets('the choice is saved and comes back', (tester) async {
      final store = MemoryAveragePeriodStore();
      await _pump(tester, store: store);
      await _tab(tester, 'Simulações');
      await _choose(tester, 90);
      expect(store.saves, [90]);

      // Another run of the app: nothing is asked for 7 days first.
      await tester.pumpWidget(const SizedBox());
      final server = await _pump(tester, store: store);
      await _tab(tester, 'Planejamento');
      expect(find.byKey(const ValueKey('average-period-90')), findsOneWidget);
      expect(server.energy.map((q) => q.summaryDays), everyElement(90));
      expect(server.energy, isNotEmpty);
    });

    testWidgets('the saved choice is already asked for on the first request', (
      tester,
    ) async {
      final server = await _pump(tester, saved: 180);
      await _tab(tester, 'Simulações');
      expect(server.energy.map((q) => q.days), everyElement(180));
      expect(find.byKey(const ValueKey('average-period-180')), findsOneWidget);
      expect(find.text('Média de 6 dias dos últimos 6 meses'), findsOneWidget);
    });
  });

  group('the words of the period', () {
    testWidgets('Simulações says the real period', (tester) async {
      await _pump(tester, saved: 30);
      await _tab(tester, 'Simulações');
      expect(find.text('Média de 6 dias dos últimos 30 dias'), findsOneWidget);
      expect(find.textContaining('dos últimos 7 dias'), findsNothing);
      await _choose(tester, 180, from: 30);
      expect(find.text('Média de 6 dias dos últimos 6 meses'), findsOneWidget);
      expect(find.textContaining('dos últimos 7 dias'), findsNothing);
    });

    testWidgets('Planejamento says the real period in the sources', (
      tester,
    ) async {
      await _pump(tester, saved: 180);
      await _tab(tester, 'Planejamento');
      final fold = find.byKey(const ValueKey('planning-sources'));
      await tester.ensureVisible(fold);
      await tester.tap(
        find.descendant(of: fold, matching: find.byType(ExpansionTile)),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Últimos 6 meses (de '), findsOneWidget);
    });
  });

  group('less history than the period', () {
    final shortFor = <int, ({int withData, String? first, int sun, int rest})>{
      1: _history47,
      2: (withData: 12, first: '$_thisYear-11-17', sun: 11, rest: 11),
    };

    void shape(Map<String, dynamic> data, int period) {
      if (period >= 180) {
        _setHistory(data, requested: period, byInverter: shortFor);
      }
    }

    testWidgets('Simulações says it for the inverter on the screen', (
      tester,
    ) async {
      await _pump(tester, saved: 180, server: _Server()..shape = shape);
      await _tab(tester, 'Simulações');
      expect(find.byKey(ValueKey(_noticeOf(0))), findsOneWidget);
      expect(
        find.text(
          'Este inversor tem medição desde 12/10: 47 dias. A média usa os 46 dias completos.',
        ),
        findsOneWidget,
      );
      expect(find.byKey(ValueKey(_noticeOf(1))), findsNothing);
    });

    testWidgets('Simulações of the whole plant says it inverter by inverter', (
      tester,
    ) async {
      await _pump(tester, saved: 180, server: _Server()..shape = shape);
      await _tab(tester, 'Simulações');
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('simulation-inverters')),
          matching: find.text('Planta inteira'),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text(
          '127v: medição desde 12/10 (47 dias). A média usa os 46 dias completos.',
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          '220v: medição desde 17/11 (12 dias). A média usa os 11 dias completos.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('Planejamento says it too, and the other inverter its own', (
      tester,
    ) async {
      await _pump(tester, saved: 180, server: _Server()..shape = shape);
      await _tab(tester, 'Planejamento');
      expect(
        find.text(
          'Este inversor tem medição desde 12/10: 47 dias. A média usa os 46 dias completos.',
        ),
        findsOneWidget,
      );
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('planning-inverters')),
          matching: find.text('220v'),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Este inversor tem medição desde 17/11: 12 dias. A média usa os 11 dias completos.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('Modos says it from the top of its answer', (tester) async {
      final server = _Server()
        ..modesHandler = (s, query) async {
          final json = fixture('modes_127v.json');
          json['days_requested'] = query.days;
          json['days_with_data'] = 20;
          json['first_day'] = '$_thisYear-11-09';
          (json['provenance'] as Map<String, dynamic>)['days_used'] = 19;
          return ModesReport.fromJson(json);
        };
      await _pump(tester, saved: 90, server: server);
      await _tab(tester, 'Modos');
      expect(
        find.text(
          'Este inversor tem medição desde 09/11: 20 dias. A média usa os 19 dias completos.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('nothing when the history covers the period', (tester) async {
      await _pump(tester, saved: 30);
      for (final tab in ['Simulações', 'Planejamento', 'Modos']) {
        await _tab(tester, tab);
        expect(find.byKey(ValueKey(_noticeOf(0))), findsNothing, reason: tab);
      }
    });

    testWidgets('an old answer without the new fields says nothing', (
      tester,
    ) async {
      final server = _Server()
        ..shape = (data, period) {
          final summary = data['planning_summary'] as Map<String, dynamic>;
          summary.remove('days_requested');
          for (final inverter
              in (summary['inverters'] as List).cast<Map<String, dynamic>>()) {
            inverter
              ..remove('days_requested')
              ..remove('days_with_data')
              ..remove('first_day');
          }
        }
        ..modesHandler = (s, query) async => _modes(old: true);
      await _pump(tester, saved: 180, server: server);
      for (final tab in ['Simulações', 'Planejamento', 'Modos']) {
        await _tab(tester, tab);
        expect(find.byKey(ValueKey(_noticeOf(0))), findsNothing, reason: tab);
        expect(tester.takeException(), isNull, reason: tab);
      }
      // Without `days_requested` the screen says the period it asked for.
      await _tab(tester, 'Simulações');
      expect(find.text('Média de 6 dias dos últimos 6 meses'), findsOneWidget);
    });
  });

  group('calculating a long period', () {
    testWidgets('says which average is being worked out, controls stay', (
      tester,
    ) async {
      final gate = <int, Completer<Map<String, dynamic>>>{};
      final server = _Server()
        ..energyHandler = (s, query) {
          final period = query.scale == 'day' ? query.days : query.summaryDays;
          if (period == 7) {
            return Future.value(s.answer(query));
          }
          return (gate[period] = Completer()).future;
        };
      await _pump(tester, server: server);
      await _tab(tester, 'Simulações');
      expect(find.text('E se eu mudar as placas?'), findsOneWidget);

      await _choose(tester, 180);
      await tester.pump();
      expect(find.text('Calculando a média de 6 meses…'), findsOneWidget);
      expect(
        find.text('Períodos mais longos levam alguns segundos.'),
        findsOneWidget,
      );
      // The controls did not go away, and the old numbers are not there under
      // the new period.
      expect(find.text('Período da média'), findsOneWidget);
      expect(find.byKey(const ValueKey('average-period-180')), findsOneWidget);
      expect(find.byKey(const ValueKey('simulation-controls')), findsOneWidget);
      expect(find.text('E se eu mudar as placas?'), findsNothing);

      gate[180]!.complete(server.answer(server.energy.last));
      await tester.pumpAndSettle();
      expect(find.text('Calculando a média de 6 meses…'), findsNothing);
      expect(find.text('E se eu mudar as placas?'), findsOneWidget);
    });

    testWidgets('Planejamento says it too', (tester) async {
      final gate = Completer<Map<String, dynamic>>();
      final server = _Server()
        ..energyHandler = (s, query) => query.summaryDays == 30
            ? gate.future
            : Future.value(s.answer(query));
      await _pump(tester, server: server);
      await _tab(tester, 'Planejamento');
      await _choose(tester, 30);
      await tester.pump();
      expect(find.text('Calculando a média de 30 dias…'), findsOneWidget);
      expect(find.byKey(const ValueKey('planning-controls')), findsOneWidget);
      gate.complete(server.answer(server.energy.last));
      await tester.pumpAndSettle();
      expect(find.text('Calculando a média de 30 dias…'), findsNothing);
    });

    testWidgets('Modos says it too, without the numbers of another period', (
      tester,
    ) async {
      final gate = Completer<ModesReport>();
      final server = _Server()
        ..modesHandler = (s, query) =>
            query.days == 365 ? gate.future : Future.value(_modes());
      await _pump(tester, server: server);
      await _tab(tester, 'Modos');
      expect(find.text('Em que modo está agora?'), findsOneWidget);
      await _choose(tester, 365);
      await tester.pump();
      expect(find.text('Calculando a média de 12 meses…'), findsOneWidget);
      // The controls stay, the numbers of the other period do not.
      expect(find.text('Compare os modos de operação'), findsOneWidget);
      expect(find.text('Em que modo está agora?'), findsNothing);
      expect(find.byKey(const ValueKey('average-period-365')), findsOneWidget);
      gate.complete(_modes());
      await tester.pumpAndSettle();
      expect(find.text('Calculando a média de 12 meses…'), findsNothing);
      expect(find.text('Em que modo está agora?'), findsOneWidget);
    });

    testWidgets('if it fails: "Tentar de novo", and the controls stay', (
      tester,
    ) async {
      var fail = true;
      final server = _Server()
        ..energyHandler = (s, query) async {
          if (query.days == 180 && fail) {
            throw DioException(
              requestOptions: RequestOptions(path: '/reports/energy'),
              type: DioExceptionType.receiveTimeout,
            );
          }
          return s.answer(query);
        };
      await _pump(tester, server: server);
      await _tab(tester, 'Simulações');
      await _choose(tester, 180);
      expect(find.text('Tentar de novo'), findsOneWidget);
      expect(find.text('Tentar novamente'), findsNothing);
      expect(find.byKey(const ValueKey('average-period-180')), findsOneWidget);
      expect(find.byKey(const ValueKey('simulation-controls')), findsOneWidget);

      fail = false;
      await tester.tap(find.text('Tentar de novo'));
      await tester.pumpAndSettle();
      expect(find.text('Tentar de novo'), findsNothing);
      expect(find.text('E se eu mudar as placas?'), findsOneWidget);
    });

    testWidgets('Modos fails the same way and tries again', (tester) async {
      var fail = true;
      final server = _Server()
        ..modesHandler = (s, query) async {
          if (fail) {
            throw DioException(
              requestOptions: RequestOptions(path: '/modes'),
              type: DioExceptionType.receiveTimeout,
            );
          }
          return _modes();
        };
      await _pump(tester, server: server);
      await _tab(tester, 'Modos');
      expect(find.text('Tentar de novo'), findsOneWidget);
      expect(find.byKey(const ValueKey('average-period-7')), findsOneWidget);
      fail = false;
      await tester.tap(find.text('Tentar de novo'));
      await tester.pumpAndSettle();
      expect(find.text('Em que modo está agora?'), findsOneWidget);
    });

    testWidgets(
      'an old answer never overwrites the one of the period chosen last',
      (tester) async {
        final gate = <int, Completer<Map<String, dynamic>>>{};
        final server = _Server()
          ..energyHandler = (s, query) {
            final period = query.scale == 'day'
                ? query.days
                : query.summaryDays;
            if (period == 7) {
              return Future.value(s.answer(query));
            }
            return (gate[period] = Completer()).future;
          };
        await _pump(tester, server: server);
        await _tab(tester, 'Simulações');

        await _choose(tester, 30);
        await _choose(tester, 180, from: 30);
        expect(gate.keys, containsAll([30, 180]));

        // The 6 months come first and are shown...
        gate[180]!.complete(server.answer(_queryFor(server, 180)));
        await tester.pumpAndSettle();
        expect(
          find.text('Média de 6 dias dos últimos 6 meses'),
          findsOneWidget,
        );

        // ...and the 30 days, late, change nothing.
        gate[30]!.complete(server.answer(_queryFor(server, 30)));
        await tester.pumpAndSettle();
        expect(
          find.text('Média de 6 dias dos últimos 6 meses'),
          findsOneWidget,
        );
        expect(find.textContaining('dos últimos 30 dias'), findsNothing);
        expect(
          find.byKey(const ValueKey('average-period-180')),
          findsOneWidget,
        );
        expect(find.text('Calculando a média de 6 meses…'), findsNothing);
      },
    );

    testWidgets('the same in Modos', (tester) async {
      final gate = <int, Completer<ModesReport>>{};
      final server = _Server()
        ..modesHandler = (s, query) {
          if (query.days == 7) {
            return Future.value(_modes());
          }
          return (gate[query.days] = Completer()).future;
        };
      await _pump(tester, server: server);
      await _tab(tester, 'Modos');
      await _choose(tester, 30);
      await _choose(tester, 180, from: 30);

      // Each answer says how many days of history are behind it.
      ModesReport answer(int days, int withData) {
        final json = fixture('modes_127v.json');
        json['days_requested'] = days;
        json['days_with_data'] = withData;
        json['first_day'] = '$_thisYear-11-09';
        return ModesReport.fromJson(json);
      }

      gate[180]!.complete(answer(180, 20));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('medição desde 09/11: 20 dias'),
        findsOneWidget,
      );
      gate[30]!.complete(answer(30, 5));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('medição desde 09/11: 20 dias'),
        findsOneWidget,
      );
      expect(find.textContaining('medição desde 09/11: 5 dias'), findsNothing);
    });
  });

  group('no complete day to average', () {
    void empty(Map<String, dynamic> data, int period) {
      final summary = data['planning_summary'] as Map<String, dynamic>;
      void clear(Map<String, dynamic> group) {
        for (final key in ['day', 'night']) {
          final part = group[key] as Map<String, dynamic>;
          part
            ..['consumption_kwh'] = null
            ..['coverage_percent'] = null
            ..['complete_periods'] = 0;
        }
      }

      for (final inverter
          in (summary['inverters'] as List).cast<Map<String, dynamic>>()) {
        clear(inverter);
      }
      clear(summary['consolidated'] as Map<String, dynamic>);
    }

    testWidgets('Planejamento says it in a sentence', (tester) async {
      await _pump(tester, server: _Server()..shape = empty);
      await _tab(tester, 'Planejamento');
      expect(
        find.text('Ainda sem dias completos para a média.'),
        findsNWidgets(2),
      );
      expect(find.textContaining('0 dias completos'), findsNothing);
      expect(find.textContaining('média de 0'), findsNothing);
    });

    testWidgets('Simulações says it for one inverter and for the plant', (
      tester,
    ) async {
      await _pump(tester, server: _Server()..shape = empty);
      await _tab(tester, 'Simulações');
      expect(find.text('Ainda sem dias completos para a média.'), findsWidgets);
      expect(find.textContaining('0 dias completos'), findsNothing);
      expect(find.textContaining('média de 0'), findsNothing);
      expect(find.textContaining('—% das leituras'), findsNothing);
      expect(find.text('— kWh'), findsNothing);

      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('simulation-inverters')),
          matching: find.text('Planta inteira'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Ainda sem dias completos para a média.'), findsWidgets);
      expect(find.textContaining('—% das leituras'), findsNothing);
      expect(find.textContaining('média de 0'), findsNothing);
    });

    testWidgets('with complete days the usual line is still there', (
      tester,
    ) async {
      await _pump(tester);
      await _tab(tester, 'Simulações');
      expect(find.text('Ainda sem dias completos para a média.'), findsNothing);
      expect(
        find.textContaining('média de 7 dias completos · 100% das leituras'),
        findsWidgets,
      );
    });
  });

  group('the bars of Planejamento for a long period', () {
    void ninety(Map<String, dynamic> data, int period) {
      if (period < 90) {
        return;
      }
      final summary = data['planning_summary'] as Map<String, dynamic>;
      for (final inverter
          in (summary['inverters'] as List).cast<Map<String, dynamic>>()) {
        final days = (inverter['daily_periods'] as List)
            .cast<Map<String, dynamic>>();
        final last = DateTime.parse(days.last['date'] as String);
        // The same days again, going back: 90 days in all.
        final longer = <Map<String, dynamic>>[];
        for (var i = 0; i < 90; i++) {
          final copy = Map<String, dynamic>.from(days[i % days.length]);
          copy['date'] = last
              .subtract(Duration(days: 89 - i))
              .toIso8601String()
              .substring(0, 10);
          longer.add(copy);
        }
        inverter['daily_periods'] = longer;
      }
    }

    testWidgets('only the last 30 days are drawn, and it says so', (
      tester,
    ) async {
      await _pump(tester, saved: 90, server: _Server()..shape = ninety);
      await _tab(tester, 'Planejamento');
      expect(
        find.text(
          'Os gráficos mostram os últimos 30 dias; as médias usam os últimos 3 meses.',
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('a period that fits needs no such note', (tester) async {
      await _pump(tester, saved: 30);
      await _tab(tester, 'Planejamento');
      expect(
        find.byKey(const ValueKey('planning-chart-trimmed')),
        findsNothing,
      );
    });
  });

  group('light and dark', () {
    for (final dark in [false, true]) {
      testWidgets('the notice and the calculating card, dark $dark', (
        tester,
      ) async {
        final gate = Completer<Map<String, dynamic>>();
        final server = _Server()
          ..shape = (data, period) {
            if (period >= 180) {
              _setHistory(data, requested: period, byInverter: {1: _history47});
            }
          }
          ..energyHandler = (s, query) {
            final period = query.scale == 'day'
                ? query.days
                : query.summaryDays;
            return period == 365 ? gate.future : Future.value(s.answer(query));
          };
        await _pump(
          tester,
          saved: 180,
          server: server,
          theme: dark ? AppTheme.dark() : AppTheme.light(),
        );
        for (final tab in ['Simulações', 'Planejamento']) {
          await _tab(tester, tab);
          expect(find.byKey(ValueKey(_noticeOf(0))), findsOneWidget);
        }
        await _choose(tester, 365, from: 180);
        await tester.pump();
        expect(find.text('Calculando a média de 12 meses…'), findsOneWidget);
        expect(tester.takeException(), isNull);
        gate.complete(server.answer(server.energy.last));
        await tester.pumpAndSettle();
      });
    }
  });
}

ReportQuery _queryFor(_Server server, int period) => server.energy.firstWhere(
  (q) => (q.scale == 'day' ? q.days : q.summaryDays) == period,
);

class _BrokenStore implements AveragePeriodStore {
  @override
  Future<int?> load() async => throw StateError('keystore locked');

  @override
  Future<void> save(int days) async {}
}

class _Auth extends AuthRepository {
  @override
  Future<String?> validAccessToken() async => 'token';
}

class _Adapter implements HttpClientAdapter {
  final sent = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    sent.add(options);
    return ResponseBody.fromString(
      '{}',
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
