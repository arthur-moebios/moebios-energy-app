import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/core/network/api_client.dart';
import 'package:moebios_mobile/core/providers.dart';
import 'package:moebios_mobile/core/theme/app_theme.dart';
import 'package:moebios_mobile/features/advisor/advisor_models.dart';
import 'package:moebios_mobile/features/alerts/alerts_screen.dart';
import 'package:moebios_mobile/features/live/live_feed.dart';
import 'package:moebios_mobile/features/shell/live_refresh.dart';
import 'package:moebios_mobile/features/system/system_screen.dart';
import 'package:moebios_mobile/shared/clock_builder.dart';

import 'fake_clock.dart';
import 'live_support.dart';
import 'support.dart';

Map<String, dynamic> _dash(String name) => fixture(name);

FakeLiveApi _api(String state) => FakeLiveApi(
  recent: {
    'server_time': 1,
    'bucket_seconds': 30,
    'minutes': 60,
    'inverters': [],
  },
  advisoriesData: fixture(
    state == 'stale'
        ? 'advisories_generation_stale.json'
        : 'advisories_generation_live.json',
  ),
);

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 400));
}

String _jargon =
    r'on-grid|\bFV\b|\bCC\b|\bCA\b|\bAC\b|\bDC\b|String|Modbus|ShineServer|\bVA\b|MPPT|registrador';

void main() {
  setUpAll(initPtBr);

  group('Início, a plant that only generates', () {
    Future<FakeLiveApi> show(
      WidgetTester tester,
      String state, {
      ThemeData? theme,
    }) async {
      useNarrowPhone(tester, height: 9000);
      addTearDown(tester.view.reset);
      final api = _api(state);
      await tester.pumpWidget(
        liveScreen(
          _dash('growatt_dashboard_$state.json'),
          api,
          plantId: 2,
          theme: theme,
        ),
      );
      await _settle(tester);
      return api;
    }

    testWidgets('live: "Geração solar", the sentence and the flow, no alert', (
      tester,
    ) async {
      await show(tester, 'live');

      expect(find.text('Geração solar'), findsOneWidget);
      expect(find.textContaining('on-grid'), findsNothing);
      expect(
        find.byKey(const ValueKey('generation-state-live')),
        findsOneWidget,
      );
      expect(find.text('As placas estão gerando 4.428 W.'), findsOneWidget);
      expect(find.byKey(const ValueKey('on-grid-flow')), findsOneWidget);
      expect(find.byKey(const ValueKey('advisory-banner')), findsNothing);
      expect(find.text('AVISOS DO MOMENTO'), findsNothing);
      expect(find.text('Tudo certo'), findsNothing);
      expect(find.text('Nenhum inversor cadastrado'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the header says when the inverter last spoke, not "Atualizado '
        'agora"', (tester) async {
      for (final state in ['live', 'night', 'stale']) {
        await show(tester, state);
        expect(
          find.byKey(const ValueKey('generation-header-line')),
          findsOneWidget,
          reason: state,
        );
        expect(
          find.text('Última leitura 26/11 às 17:46 · puxe para atualizar'),
          findsOneWidget,
          reason: state,
        );
        expect(find.textContaining('Atualizado'), findsNothing, reason: state);
      }
    });

    testWidgets('night: the energy of the day and nothing red', (tester) async {
      await show(tester, 'night');
      expect(
        find.byKey(const ValueKey('generation-state-night')),
        findsOneWidget,
      );
      expect(find.text('É noite: as placas não geram agora.'), findsOneWidget);
      expect(find.text('18,6 kWh'), findsOneWidget);
      expect(find.byKey(const ValueKey('on-grid-flow')), findsNothing);
      expect(find.byKey(const ValueKey('advisory-banner')), findsNothing);
      expect(find.byIcon(Icons.wifi_off_rounded), findsNothing);
    });

    testWidgets('stale: the alert on the top and in the card, with what to '
        'do', (tester) async {
      await show(tester, 'stale');

      // The strip on the top, with the whole text (the advice is not cut).
      final banner = find.byKey(const ValueKey('advisory-banner'));
      expect(banner, findsOneWidget);
      expect(
        find.descendant(
          of: banner,
          matching: find.text('Sem leitura do inversor há 3 dias'),
        ),
        findsOneWidget,
      );
      final bannerText = find.descendant(
        of: banner,
        matching: find.textContaining(
          'Confira se ele está ligado e com internet.',
        ),
      );
      expect(bannerText, findsOneWidget);
      expect(
        tester.renderObject<RenderParagraph>(bannerText).didExceedMaxLines,
        isFalse,
      );
      // The card says what happened; what to do is on the strip, not twice.
      expect(
        find.byKey(const ValueKey('generation-state-stale')),
        findsOneWidget,
      );
      expect(find.text('Sem leitura há 3 dias'), findsOneWidget);
      expect(find.byKey(const ValueKey('generation-advice')), findsNothing);
      expect(find.textContaining('Confira se ele está ligado'), findsOneWidget);
      // The card of the advisory is the sentence of the strip: not listed
      // again in the block below.
      expect(
        find.byKey(const ValueKey('advisory--1-generation_stale')),
        findsNothing,
      );
      expect(find.text('AVISOS DO MOMENTO'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('stale and the advisories did not come: the card says what to '
        'do itself', (tester) async {
      useNarrowPhone(tester, height: 9000);
      addTearDown(tester.view.reset);
      final api = FakeLiveApi(recent: null, advisoriesData: null);
      await tester.pumpWidget(
        liveScreen(_dash('growatt_dashboard_stale.json'), api, plantId: 2),
      );
      await _settle(tester);
      expect(find.byKey(const ValueKey('advisory-banner')), findsNothing);
      expect(find.byKey(const ValueKey('generation-advice')), findsOneWidget);
      expect(
        find.textContaining('Confira se ele está ligado e com internet'),
        findsOneWidget,
      );
    });

    testWidgets('stale, dark theme', (tester) async {
      await show(tester, 'stale', theme: AppTheme.dark());
      expect(find.byKey(const ValueKey('advisory-banner')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('generation-state-stale')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('the numbers say of when, outside "Para o instalador" no '
        'jargon', (tester) async {
      await show(tester, 'stale');
      final re = RegExp(_jargon, caseSensitive: false);
      for (final text in tester.widgetList<Text>(find.byType(Text))) {
        final value = text.data ?? text.textSpan?.toPlainText() ?? '';
        expect(value, isNot(matches(re)), reason: value);
        expect(
          value,
          isNot(matches(RegExp(r'\b(agora|hoje)\b'))),
          reason: value,
        );
      }
    });

    testWidgets('the Início of a plant with a battery is not touched', (
      tester,
    ) async {
      useNarrowPhone(tester, height: 9000);
      addTearDown(tester.view.reset);
      final api = FakeLiveApi(
        recent: fixture('live_recent_grid.json'),
        advisoriesData: fixture('advisories_ok.json'),
      );
      await tester.pumpWidget(
        liveScreen(fixture('live_dashboard_grid.json'), api),
      );
      await _settle(tester);
      expect(find.textContaining('Atualizado'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('generation-header-line')),
        findsNothing,
      );
      expect(find.text('Geração solar'), findsNothing);
      expect(find.text('AVISOS DO MOMENTO'), findsOneWidget);
      expect(find.text('Última hora'), findsWidgets);
    });
  });

  group('what the overview asks for a plant that only generates', () {
    Future<(FakeLiveApi, ProviderContainer)> feed(
      Map<String, dynamic> dashboard,
    ) async {
      final api = _api('stale');
      final container = ProviderContainer(
        overrides: [
          apiClientProvider.overrideWithValue(api),
          dashboardProvider(2).overrideWith((ref) async => dashboard),
          liveMinRefreshProvider.overrideWithValue(Duration.zero),
        ],
      );
      addTearDown(container.dispose);
      // The overview is already on screen when the block starts.
      await container.read(dashboardProvider(2).future);
      container.listen(liveFeedProvider(2), (previous, next) {});
      await Future<void>.delayed(const Duration(milliseconds: 50));
      return (api, container);
    }

    test('only the advisories: there is no last hour to draw', () async {
      final (api, container) = await feed(
        _dash('growatt_dashboard_stale.json'),
      );
      expect(api.advisoriesCalls, 1);
      expect(api.recentCalls, 0);
      final bundle = container.read(liveFeedProvider(2));
      expect(bundle.advisories!.generation, hasLength(1));
      expect(bundle.recent, isNull);
    });

    test('a plant with a battery inverter asks for both, as always', () async {
      final api = _api('live');
      final container = ProviderContainer(
        overrides: [
          apiClientProvider.overrideWithValue(api),
          dashboardProvider(1)
              .overrideWith((ref) async => fixture('live_dashboard_grid.json')),
          liveMinRefreshProvider.overrideWithValue(Duration.zero),
        ],
      );
      addTearDown(container.dispose);
      await container.read(dashboardProvider(1).future);
      container.listen(liveFeedProvider(1), (previous, next) {});
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(api.advisoriesCalls, 1);
      expect(api.recentCalls, 1);
    });

    test('a plant with nothing at all asks for nothing', () async {
      final (api, _) = await feed({'inverters': [], 'generation_devices': []});
      expect(api.advisoriesCalls, 0);
      expect(api.recentCalls, 0);
    });
  });

  group('Alertas, a plant that only generates', () {
    Future<void> show(
      WidgetTester tester, {
      required Map<String, dynamic> dashboard,
      Future<JsonMap> Function()? advisories,
      List<Map<String, dynamic>> events = const [],
    }) async {
      useNarrowPhone(tester, height: 3000);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        app(
          const AlertsScreen(),
          overrides: [
            selectedPlantProvider.overrideWith(() => FixedPlant(2)),
            dashboardProvider(2).overrideWith((ref) async => dashboard),
            eventsProvider(2).overrideWith((ref) async => {'events': events}),
            generationAdvisoriesProvider(2).overrideWith(
              (ref) async => Advisories.fromJson(
                await (advisories ??
                    () async => fixture('advisories_generation_stale.json'))(),
              ),
            ),
          ],
        ),
      );
      await _settle(tester);
    }

    testWidgets('stale: the alert card on the top, never "Tudo tranquilo"', (
      tester,
    ) async {
      await show(tester, dashboard: _dash('growatt_dashboard_stale.json'));

      expect(find.text('Sem leitura do inversor há 3 dias'), findsOneWidget);
      expect(
        find.textContaining('Confira se ele está ligado e com internet.'),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('advisory-0-generation_stale')),
        findsOneWidget,
      );
      expect(find.text('Tudo tranquilo por aqui'), findsNothing);
      expect(
        find.text('Não há outros eventos recentes para esta planta.'),
        findsOneWidget,
      );
      // The card is above the line about the events.
      expect(
        tester.getTopLeft(find.text('Sem leitura do inversor há 3 dias')).dy,
        lessThan(
          tester
              .getTopLeft(
                find.text('Não há outros eventos recentes para esta planta.'),
              )
              .dy,
        ),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('stale and the advisories did not come: the card is made from '
        'the overview', (tester) async {
      await show(
        tester,
        dashboard: _dash('growatt_dashboard_stale.json'),
        advisories: () async => throw DioException(
          requestOptions: RequestOptions(path: '/advisories'),
          type: DioExceptionType.connectionError,
        ),
      );
      expect(find.text('Sem leitura há 3 dias'), findsOneWidget);
      expect(
        find.textContaining('A última chegou em 26/11 às 17:46.'),
        findsOneWidget,
      );
      expect(find.text('Tudo tranquilo por aqui'), findsNothing);
    });

    testWidgets('live and night: all quiet, as it was', (tester) async {
      for (final state in ['live', 'night']) {
        await show(
          tester,
          dashboard: _dash('growatt_dashboard_$state.json'),
          advisories: () async => fixture('advisories_generation_live.json'),
        );
        expect(
          find.text('Tudo tranquilo por aqui'),
          findsOneWidget,
          reason: state,
        );
        expect(
          find.byKey(const ValueKey('advisory-0-generation_stale')),
          findsNothing,
        );
      }
    });

    testWidgets('events are still listed under the alert', (tester) async {
      await show(
        tester,
        dashboard: _dash('growatt_dashboard_stale.json'),
        events: [
          {
            'id': 1,
            'type': 'grid_loss',
            'inverter_id': 9,
            'ts_epoch': 1795779900,
            'ts': '2026-11-26T10:00:00+00:00',
            'message': 'Evento antigo',
          },
        ],
      );
      expect(find.text('Sem leitura do inversor há 3 dias'), findsOneWidget);
      expect(
        find.text('Não há outros eventos recentes para esta planta.'),
        findsNothing,
      );
      expect(find.text('Tudo tranquilo por aqui'), findsNothing);
    });

    testWidgets('a plant with a battery asks for no advisories here', (
      tester,
    ) async {
      var asked = 0;
      useNarrowPhone(tester, height: 3000);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        app(
          const AlertsScreen(),
          overrides: [
            selectedPlantProvider.overrideWith(() => FixedPlant(1)),
            dashboardProvider(
              1,
            ).overrideWith((ref) async => fixture('live_dashboard_grid.json')),
            eventsProvider(1).overrideWith((ref) async => {'events': []}),
            generationAdvisoriesProvider(1).overrideWith((ref) async {
              asked++;
              return Advisories.fromJson(const {});
            }),
          ],
        ),
      );
      await _settle(tester);
      expect(find.text('Tudo tranquilo por aqui'), findsOneWidget);
      expect(asked, 0);
    });
  });

  group('the rhythm of the overview of a plant that only generates', () {
    var asked = 0;
    late FakeClock clock;
    var state = 'live';

    Widget scope() => ProviderScope(
      overrides: [
        selectedPlantProvider.overrideWith(() => FixedPlant(2)),
        deviceClockProvider.overrideWithValue(clock.call),
        dashboardProvider(2).overrideWith((ref) async {
          asked++;
          return _dash('growatt_dashboard_$state.json');
        }),
      ],
      child: MaterialApp(
        home: LiveRefreshScope(
          active: true,
          child: Consumer(
            builder: (context, ref, _) {
              ref.watch(dashboardProvider(2));
              return const SizedBox();
            },
          ),
        ),
      ),
    );

    setUp(() {
      asked = 0;
      clock = FakeClock();
      state = 'live';
    });

    testWidgets('live: every 5 s as always', (tester) async {
      await tester.pumpWidget(scope());
      await tester.pump();
      expect(asked, 1);
      await clock.pass(tester, const Duration(seconds: 30));
      expect(asked, 7);
    });

    testWidgets('night or silent: once a minute, and back to 5 s with the '
        'first live answer', (tester) async {
      for (final quiet in ['night', 'stale']) {
        asked = 0;
        state = quiet;
        await tester.pumpWidget(scope());
        await tester.pump();
        expect(asked, 1, reason: quiet);
        await clock.pass(tester, const Duration(seconds: 5));
        expect(asked, 2, reason: '$quiet: the first round, at 5 s');
        await clock.pass(tester, const Duration(seconds: 55));
        expect(asked, 2, reason: '$quiet: nothing for a minute');
        await clock.pass(tester, const Duration(seconds: 5));
        expect(asked, 3, reason: '$quiet: the next, 60 s later');
        await clock.pass(tester, const Duration(seconds: 55));
        expect(asked, 3);
        await clock.pass(tester, const Duration(seconds: 5));
        expect(asked, 4);

        // The inverter wakes: the next answer is live, so 5 s again.
        state = 'live';
        await clock.pass(tester, const Duration(seconds: 60));
        expect(asked, 5, reason: '$quiet: this round gets the live answer');
        await clock.pass(tester, const Duration(seconds: 5));
        expect(asked, 6, reason: '$quiet: 5 s after');
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('a plant with a battery inverter keeps its 5 s', (
      tester,
    ) async {
      var plant1 = 0;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            selectedPlantProvider.overrideWith(() => FixedPlant(1)),
            deviceClockProvider.overrideWithValue(clock.call),
            dashboardProvider(1).overrideWith((ref) async {
              plant1++;
              return fixture('live_dashboard_grid.json');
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
      expect(plant1, 7);
    });
  });

  testWidgets('the Sistema tab of a plant that only generates does not ask '
      'for the diagram, one with a battery inverter does', (tester) async {
    final calls = <String>[];
    useNarrowPhone(tester, height: 3000);
    addTearDown(tester.view.reset);
    Future<void> open(int plant, String dashboard) async {
      await tester.pumpWidget(
        app(
          const SystemScreen(),
          overrides: [
            selectedPlantProvider.overrideWith(() => FixedPlant(plant)),
            dashboardProvider(plant)
                .overrideWith((ref) async => fixture(dashboard)),
            diagramProvider(plant).overrideWith((ref) async {
              calls.add('diagram $plant');
              return <String, dynamic>{'draft': null, 'versions': []};
            }),
          ],
        ),
      );
      await _settle(tester);
    }

    await open(2, 'growatt_dashboard_stale.json');
    expect(calls, isEmpty);
    expect(find.text('Sem leitura desde 26/11 às 17:46'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await open(1, 'live_dashboard_grid.json');
    expect(calls, ['diagram 1']);
  });
}
