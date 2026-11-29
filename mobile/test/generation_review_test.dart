import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/core/providers.dart';
import 'package:moebios_mobile/core/theme/app_theme.dart';
import 'package:moebios_mobile/features/advisor/advisor_models.dart';
import 'package:moebios_mobile/features/alerts/alerts_screen.dart';
import 'package:moebios_mobile/features/dashboard/dashboard_screen.dart';
import 'package:moebios_mobile/features/reports/growatt/generation_day_view.dart';
import 'package:moebios_mobile/features/reports/growatt/growatt_report_models.dart';
import 'package:moebios_mobile/features/shell/live_refresh.dart';
import 'package:moebios_mobile/features/system/equipment_facts.dart';
import 'package:moebios_mobile/features/system/system_screen.dart';
import 'package:moebios_mobile/shared/clock_builder.dart';

import 'fake_clock.dart';
import 'live_support.dart';
import 'support.dart';

Map<String, dynamic> _dash(String name) => fixture(name);

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 400));
}

DioException _down() => DioException(
  requestOptions: RequestOptions(path: '/plants/2/dashboard'),
  type: DioExceptionType.connectionError,
);

void main() {
  setUpAll(initPtBr);

  // ---------------------------------------------------------------------
  // 1. The quiet minute belongs to the plant, not to the refresher
  // ---------------------------------------------------------------------
  group('1. changing the plant', () {
    late FakeClock clock;
    var asks1 = 0;
    var asks2 = 0;
    Completer<Map<String, dynamic>>? gate2;

    Widget scope() => ProviderScope(
      overrides: [
        selectedPlantProvider.overrideWith(() => FixedPlant(2)),
        deviceClockProvider.overrideWithValue(clock.call),
        dashboardProvider(1).overrideWith((ref) async {
          asks1++;
          return _dash('live_dashboard_grid.json');
        }),
        dashboardProvider(2).overrideWith((ref) async {
          asks2++;
          final gate = gate2;
          if (gate != null && asks2 > 1) {
            return gate.future;
          }
          return _dash('growatt_dashboard_night.json');
        }),
      ],
      child: MaterialApp(
        home: LiveRefreshScope(
          active: true,
          child: Consumer(
            builder: (context, ref, _) {
              final id = ref.watch(selectedPlantProvider);
              if (id != null) {
                ref.watch(dashboardProvider(id));
              }
              return const SizedBox();
            },
          ),
        ),
      ),
    );

    void select(WidgetTester tester, int plant) =>
        ProviderScope.containerOf(tester.element(find.byType(LiveRefreshScope)))
            .read(selectedPlantProvider.notifier)
            .select(plant);

    setUp(() {
      clock = FakeClock();
      asks1 = 0;
      asks2 = 0;
      gate2 = null;
    });

    testWidgets('from a quiet plant to one with a battery: 5 s, at once', (
      tester,
    ) async {
      await tester.pumpWidget(scope());
      await tester.pump();
      await clock.pass(tester, const Duration(seconds: 5));
      expect(asks2, 2, reason: 'the round that found the plant quiet');
      await clock.pass(tester, const Duration(seconds: 5));
      expect(asks2, 2, reason: 'quiet: a minute between rounds');

      select(tester, 1);
      await clock.pass(tester, const Duration(seconds: 1));
      // The screen loads the new plant, and the first round comes at once.
      expect(asks1, greaterThanOrEqualTo(1));
      final start = asks1;
      await clock.pass(tester, const Duration(seconds: 5));
      expect(asks1, start + 1, reason: 'a round within 5 s');
      await clock.pass(tester, const Duration(seconds: 5));
      expect(asks1, start + 2, reason: 'and every 5 s after');
      await clock.pass(tester, const Duration(seconds: 5));
      expect(asks1, start + 3);
    });

    testWidgets('an answer still on its way from the old plant does not set '
        'its minute on the new one', (tester) async {
      await tester.pumpWidget(scope());
      await tester.pump();
      gate2 = Completer<Map<String, dynamic>>();
      await clock.pass(tester, const Duration(seconds: 5));
      expect(asks2, 2, reason: 'the round of plant 2 is on its way');

      select(tester, 1);
      await clock.pass(tester, const Duration(seconds: 1));
      // The old answer arrives now: quiet, for a plant nobody is looking at.
      gate2!.complete(_dash('growatt_dashboard_night.json'));
      await clock.pass(tester, const Duration(seconds: 2));
      final before = asks1;
      await clock.pass(tester, const Duration(seconds: 12));
      expect(
        asks1 - before,
        greaterThanOrEqualTo(2),
        reason: 'plant 1 is still asked every 5 s',
      );
    });

    testWidgets('a plant with a battery keeps asking every 5 s', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            selectedPlantProvider.overrideWith(() => FixedPlant(1)),
            deviceClockProvider.overrideWithValue(clock.call),
            dashboardProvider(1).overrideWith((ref) async {
              asks1++;
              return _dash('live_dashboard_grid.json');
            }),
          ],
          child: MaterialApp(
            home: LiveRefreshScope(
              active: true,
              child: Consumer(
                builder: (context, ref, _) {
                  ref.watch(dashboardProvider(1));
                  return const SizedBox();
                },
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await clock.pass(tester, const Duration(seconds: 30));
      expect(asks1, 7);
    });
  });

  // ---------------------------------------------------------------------
  // 2 and 4. Alertas
  // ---------------------------------------------------------------------
  group('Alertas of a plant that only generates', () {
    var dashboardAsks = 0;
    var advisoryAsks = 0;
    var eventAsks = 0;
    late String dashboardState;
    late Future<Map<String, dynamic>> Function() dashboard;
    late Map<String, dynamic> advisories;
    final tabOn = ValueNotifier<bool>(true);

    setUp(() {
      dashboardAsks = 0;
      advisoryAsks = 0;
      eventAsks = 0;
      dashboardState = 'stale';
      dashboard = () async => _dash('growatt_dashboard_$dashboardState.json');
      advisories = fixture('advisories_generation_stale.json');
      tabOn.value = true;
    });

    Future<void> show(WidgetTester tester) async {
      // A short screen: the pull has to cover a quarter of it.
      useNarrowPhone(tester, height: 800);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        app(
          ValueListenableBuilder<bool>(
            valueListenable: tabOn,
            builder: (context, on, child) =>
                TickerMode(enabled: on, child: child!),
            child: const AlertsScreen(),
          ),
          overrides: [
            selectedPlantProvider.overrideWith(() => FixedPlant(2)),
            dashboardProvider(2).overrideWith((ref) {
              dashboardAsks++;
              return dashboard();
            }),
            eventsProvider(2).overrideWith((ref) async {
              eventAsks++;
              return {'events': []};
            }),
            generationAdvisoriesProvider(2).overrideWith((ref) async {
              advisoryAsks++;
              return Advisories.fromJson(advisories);
            }),
          ],
        ),
      );
      await _settle(tester);
    }

    Future<void> pull(WidgetTester tester) async {
      await tester.drag(find.byType(ListView).first, const Offset(0, 400));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
    }

    testWidgets('2. pulling to refresh renews the notices of the inverter '
        'too', (tester) async {
      await show(tester);
      expect(find.text('Sem leitura do inversor há 3 dias'), findsOneWidget);
      expect(advisoryAsks, 1);
      expect(dashboardAsks, 1);

      await pull(tester);
      expect(eventAsks, 2, reason: 'the events, as before');
      expect(advisoryAsks, 2, reason: 'and the notices of the inverter');
      expect(dashboardAsks, 2, reason: 'and the state the card depends on');
    });

    testWidgets('2. opening the tab renews them', (tester) async {
      await show(tester);
      expect(advisoryAsks, 1);
      tabOn.value = false;
      await tester.pump();
      tabOn.value = true;
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(advisoryAsks, 2);
      expect(dashboardAsks, 2);
    });

    testWidgets('2. the collector is back: the old card goes away, '
        'whatever the notices still say', (tester) async {
      // The notices (cached) still carry the alert; the overview says live.
      dashboardState = 'live';
      await show(tester);
      expect(find.text('Sem leitura do inversor há 3 dias'), findsNothing);
      expect(
        find.byKey(const ValueKey('advisory-0-generation_stale')),
        findsNothing,
      );
      expect(find.text('Tudo tranquilo por aqui'), findsOneWidget);

      // Night is not "sem leitura" either.
      dashboardState = 'night';
      await show(tester);
      expect(find.text('Sem leitura do inversor há 3 dias'), findsNothing);
      expect(find.text('Tudo tranquilo por aqui'), findsOneWidget);
    });

    testWidgets('2. and the card stays when the overview says stale', (
      tester,
    ) async {
      await show(tester);
      expect(find.text('Sem leitura do inversor há 3 dias'), findsOneWidget);
      expect(find.text('Tudo tranquilo por aqui'), findsNothing);
    });

    testWidgets('4. a failed round of the overview does not take the card '
        'away', (tester) async {
      await show(tester);
      expect(find.text('Sem leitura do inversor há 3 dias'), findsOneWidget);

      dashboard = () async => throw _down();
      ProviderScope.containerOf(tester.element(find.byType(AlertsScreen)))
          .invalidate(dashboardProvider(2));
      await _settle(tester);
      expect(find.text('Sem leitura do inversor há 3 dias'), findsOneWidget);
      expect(find.text('Tudo tranquilo por aqui'), findsNothing);
    });
  });

  // ---------------------------------------------------------------------
  // 4. Sistema keeps the diagram through an error
  // ---------------------------------------------------------------------
  testWidgets('4. Sistema does not ask for the diagram again after a failed '
      'round of the overview', (tester) async {
    var diagrams = 0;
    var fail = false;
    useNarrowPhone(tester, height: 3000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      app(
        const SystemScreen(),
        overrides: [
          selectedPlantProvider.overrideWith(() => FixedPlant(1)),
          dashboardProvider(1).overrideWith((ref) async {
            if (fail) {
              throw _down();
            }
            return fixture('live_dashboard_grid.json');
          }),
          diagramProvider(1).overrideWith((ref) async {
            diagrams++;
            return <String, dynamic>{'draft': null, 'versions': []};
          }),
        ],
      ),
    );
    await _settle(tester);
    expect(diagrams, 1);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(SystemScreen)),
    );
    fail = true;
    container.invalidate(dashboardProvider(1));
    await _settle(tester);
    fail = false;
    container.invalidate(dashboardProvider(1));
    await _settle(tester);
    expect(diagrams, 1, reason: 'error then ok: the diagram stays');
  });

  // ---------------------------------------------------------------------
  // 3. Início says when the app itself is out of date
  // ---------------------------------------------------------------------
  group('3. the overview of a plant that only generates, with no news', () {
    late FakeClock clock;
    var fail = false;
    var state = 'live';

    Widget screen() => ProviderScope(
      overrides: [
        selectedPlantProvider.overrideWith(() => FixedPlant(2)),
        deviceClockProvider.overrideWithValue(clock.call),
        dashboardProvider(2).overrideWith((ref) async {
          if (fail) {
            throw _down();
          }
          return _dash('growatt_dashboard_$state.json');
        }),
        apiClientProvider.overrideWithValue(
          FakeLiveApi(
            recent: null,
            advisoriesData: fixture(
              state == 'stale'
                  ? 'advisories_generation_stale.json'
                  : 'advisories_generation_live.json',
            ),
          ),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(body: DashboardScreen()),
      ),
    );

    setUp(() {
      clock = FakeClock(DateTime.utc(2026, 11, 29, 15));
      fail = false;
      state = 'live';
    });

    Future<void> open(WidgetTester tester) async {
      useNarrowPhone(tester, height: 9000);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(screen());
      await _settle(tester);
    }

    ProviderContainer container(WidgetTester tester) =>
        ProviderScope.containerOf(tester.element(find.byType(DashboardScreen)));

    testWidgets('a fresh answer: the header and the card say what they said', (
      tester,
    ) async {
      await open(tester);
      expect(
        find.text('Última leitura 26/11 às 17:46 · puxe para atualizar'),
        findsOneWidget,
      );
      expect(find.text('As placas estão gerando 4.428 W.'), findsOneWidget);
      expect(find.text('agora'), findsOneWidget);
      expect(find.text('na última atualização'), findsNothing);
    });

    testWidgets('over two minutes with no answer: "Sem atualização", and '
        'nothing says "agora"', (tester) async {
      await open(tester);
      await clock.pass(tester, const Duration(seconds: 110));
      expect(find.textContaining('Sem atualização'), findsNothing);

      await clock.pass(tester, const Duration(seconds: 20));
      expect(
        find.text(
          'Sem atualização há 2 min · última leitura 26/11 às 17:46 · puxe '
          'para atualizar',
        ),
        findsOneWidget,
      );
      // The block no longer affirms "agora": the number is faded and says of
      // when it is.
      expect(find.text('agora'), findsNothing);
      expect(find.text('As placas estão gerando 4.428 W.'), findsNothing);
      expect(find.text('na última atualização'), findsOneWidget);
      expect(find.text('4.428 W'), findsOneWidget);
      final highlight = tester.widget<Opacity>(
        find.byKey(const ValueKey('generation-highlight')),
      );
      expect(highlight.opacity, lessThan(0.7));
      // The flow stands still.
      for (final text in tester.widgetList<Text>(find.byType(Text))) {
        final value = text.data ?? '';
        expect(value, isNot(matches(RegExp(r'\bagora\b'))), reason: value);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('the next good answer puts it right', (tester) async {
      await open(tester);
      await clock.pass(tester, const Duration(seconds: 130));
      expect(find.textContaining('Sem atualização'), findsOneWidget);

      container(tester).invalidate(dashboardProvider(2));
      await clock.pass(tester, const Duration(seconds: 1));
      expect(find.textContaining('Sem atualização'), findsNothing);
      expect(find.text('agora'), findsOneWidget);
    });

    testWidgets('a round that failed says it at once, even if the answer is '
        'young', (tester) async {
      await open(tester);
      await clock.pass(tester, const Duration(seconds: 10));
      fail = true;
      container(tester).invalidate(dashboardProvider(2));
      await clock.pass(tester, const Duration(seconds: 1));
      expect(find.textContaining('Sem atualização há'), findsOneWidget);
      expect(find.text('agora'), findsNothing);
      expect(find.text('na última atualização'), findsOneWidget);
      // The data is still there: nothing turned into an error panel.
      expect(find.text('Tentar novamente'), findsNothing);
      expect(find.text('4.428 W'), findsOneWidget);
    });

    testWidgets('night and stale only get the header', (tester) async {
      for (final name in ['night', 'stale']) {
        state = name;
        await open(tester);
        final cardFinder = find.byKey(const ValueKey('on-grid-card'));
        final before = [
          for (final text in tester.widgetList<Text>(
            find.descendant(of: cardFinder, matching: find.byType(Text)),
          ))
            text.data ?? '',
        ];
        await clock.pass(tester, const Duration(seconds: 200));
        expect(
          find.textContaining(
            'Sem atualização há 3 min · última leitura 26/11',
          ),
          findsOneWidget,
          reason: name,
        );
        expect(find.text('na última atualização'), findsNothing, reason: name);
        // The card is what it was.
        final card = find.byKey(const ValueKey('on-grid-card'));
        for (final text in before) {
          if (text.isEmpty) {
            continue;
          }
          expect(
            find.descendant(of: card, matching: find.text(text)),
            findsWidgets,
            reason: '$name: "$text"',
          );
        }
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('a plant with a battery is not touched', (tester) async {
      useNarrowPhone(tester, height: 9000);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        liveScreen(
          fixture('live_dashboard_grid.json'),
          FakeLiveApi(
            recent: fixture('live_recent_grid.json'),
            advisoriesData: fixture('advisories_ok.json'),
          ),
        ),
      );
      await _settle(tester);
      expect(find.textContaining('Atualizado'), findsOneWidget);
      expect(find.textContaining('Sem atualização'), findsNothing);
    });
  });

  // ---------------------------------------------------------------------
  // 5. A day without a single watt
  // ---------------------------------------------------------------------
  group('5. a day with the curve all at zero', () {
    Map<String, dynamic> zeroDay() {
      final report = fixture('growatt_report.json');
      final device =
          (report['generation_only_devices'] as List).first
              as Map<String, dynamic>;
      for (final key in [
        'local_pv_input_power_curve',
        'local_ac_power_curve',
        'local_pv1_power_curve',
        'local_pv2_power_curve',
      ]) {
        device[key] = [
          for (final hour in [9, 12, 15, 20, 23])
            {'measured_at': '2026-11-26T$hour:25:00+00:00', 'power_w': 0},
        ];
      }
      device['local_daily_generation_history'] = <Object?>[];
      return report;
    }

    Future<void> pump(WidgetTester tester, Map<String, dynamic> report) async {
      useNarrowPhone(tester, height: 4000);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: GenerationDayView(
                devices: GrowattDeviceReport.parseDevices(
                  report['generation_only_devices'],
                ),
                now: DateTime.utc(2026, 11, 29, 15),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }

    testWidgets('says so, with no peak and no hours', (tester) async {
      await pump(tester, zeroDay());
      expect(find.text('Ainda sem geração neste dia.'), findsOneWidget);
      expect(find.textContaining('pico'), findsNothing);
      expect(find.textContaining('Geraram das'), findsNothing);
      expect(find.textContaining('0 kW'), findsNothing);
      expect(find.byKey(const ValueKey('generation-day-range')), findsNothing);
      expect(find.textContaining('geraram'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a day with some power is told as before', (tester) async {
      await pump(tester, fixture('growatt_report.json'));
      expect(find.text('Ainda sem geração neste dia.'), findsNothing);
      expect(find.textContaining('Geraram das'), findsOneWidget);
    });
  });

  // ---------------------------------------------------------------------
  // 6. Sistema, a server with no freshness: one rule
  // ---------------------------------------------------------------------
  group('6. Sistema without the freshness of the server', () {
    final captured = DateTime.utc(2026, 11, 26, 20, 46, 48);

    Map<String, dynamic> device({
      String source = 'local_modbus',
      String? portal,
    }) {
      final base =
          (fixture('growatt_dashboard.json')['generation_devices'] as List)
                  .first
              as Map<String, dynamic>;
      final copy = Map<String, dynamic>.from(base);
      final energy = Map<String, dynamic>.from(copy['latest_energy'] as Map)
        ..['sample_source'] = source;
      if (portal != null) {
        energy
          ..['portal_status'] = portal
          ..['device_updated_at'] = captured.toIso8601String();
      }
      copy['latest_energy'] = energy;
      return copy;
    }

    test('a local sample 130 s old is live on both: the 150 s rule', () {
      final facts = gridDeviceFacts(
        device(),
        captured.add(const Duration(seconds: 130)),
      );
      expect(facts.live, isTrue);
      expect(facts.status, 'Atualizado agora');
      expect(facts.stats.first.label, 'Hoje');
      expect(facts.stats.first.label, isNot(startsWith('Gerado')));
    });

    test('never "Sem leitura desde" next to "Gerado agora"', () {
      for (final seconds in [60, 119, 120, 121, 130, 149, 151, 600, 3600]) {
        final facts = gridDeviceFacts(
          device(),
          captured.add(Duration(seconds: seconds)),
        );
        final says = facts.status.startsWith('Sem leitura desde');
        expect(facts.live, !says, reason: '$seconds s: ${facts.status}');
        expect(
          facts.stats.first.label,
          isNot(contains('Gerado agora')),
          reason: '$seconds s',
        );
        expect(
          facts.stats.first.label,
          facts.live ? 'Hoje' : startsWith('Gerado na última leitura'),
          reason: '$seconds s',
        );
      }
    });

    test('a portal sample of 5 minutes, online: live, as on the overview', () {
      final facts = gridDeviceFacts(
        device(source: 'shineserver', portal: '1'),
        captured.add(const Duration(minutes: 5)),
      );
      expect(facts.live, isTrue);
      expect(facts.status, 'Atualizado agora');
    });

    test('and a portal sample that is not online is not live', () {
      final facts = gridDeviceFacts(
        device(source: 'shineserver', portal: '-1'),
        captured.add(const Duration(minutes: 5)),
      );
      expect(facts.live, isFalse);
      expect(facts.status, startsWith('Sem leitura desde'));
    });
  });
}
