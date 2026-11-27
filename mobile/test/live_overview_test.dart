import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/core/providers.dart';
import 'package:moebios_mobile/core/theme/app_theme.dart';
import 'package:moebios_mobile/features/dashboard/dashboard_screen.dart';
import 'package:moebios_mobile/features/live/live_chart.dart';

import 'live_support.dart';
import 'support.dart';

Map<String, dynamic> _gridDashboard() => fixture('live_dashboard_grid.json');

Map<String, dynamic> _outageDashboard() =>
    renamedInverters(fixture('hybrid_dashboard.json'));

FakeLiveApi _gridApi() => FakeLiveApi(
  recent: fixture('live_recent_grid.json'),
  advisoriesData: fixture('advisories_ok.json'),
);

FakeLiveApi _outageApi() => FakeLiveApi(
  recent: fixture('live_recent_outage.json'),
  advisoriesData: fixture('advisories_outage_late.json'),
);

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 400));
}

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(DashboardScreen)));

void main() {
  setUpAll(initPtBr);

  testWidgets('on the grid: sentence, last hour and advisories, per inverter', (
    tester,
  ) async {
    useNarrowPhone(tester, height: 9000);
    addTearDown(tester.view.reset);
    final api = _gridApi();
    await tester.pumpWidget(liveScreen(_gridDashboard(), api));
    await _settle(tester);

    // "Ao vivo": one sentence per inverter, never summed.
    expect(find.text('AO VIVO'), findsNWidgets(2));
    expect(find.textContaining('A casa está na rede.'), findsNWidgets(2));
    expect(
      find.textContaining(
        'A bateria está carregando (77%). Consumo de 2.128 W agora.',
      ),
      findsOneWidget,
    );
    expect(
      find.text(
        'Se a rede cair, a bateria dura cerca de 2 h 59 min no consumo de '
        'agora (até ~14:26).',
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining(
        'A bateria está cheia (100%). Consumo de 96 W agora.',
      ),
      findsOneWidget,
    );

    // The animated flow and the numbers stay.
    expect(find.text('Energia solar agora'), findsNWidgets(2));
    expect(find.text('Autonomia da bateria'), findsNWidgets(2));

    // "Última hora": one chart each, with its own series.
    expect(find.text('Última hora'), findsNWidgets(2));
    final charts = tester
        .widgetList<LastHourChart>(find.byType(LastHourChart))
        .toList();
    expect(charts.map((c) => c.series.inverterId), [1, 2]);
    expect(charts[0].series.last!.loadW, 2128);
    expect(charts[1].series.last!.loadW, 96);
    expect(charts.every((c) => c.live), isTrue);
    expect(api.minutesAsked, [60]);

    // Advisories after the inverter cards.
    expect(find.text('AVISOS DO MOMENTO'), findsOneWidget);
    expect(find.text('Tudo certo'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('AVISOS DO MOMENTO')).dy,
      greaterThan(tester.getBottomLeft(find.byType(LastHourChart).last).dy),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the chart sits between the flow and the numbers', (
    tester,
  ) async {
    useNarrowPhone(tester, height: 9000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(liveScreen(_gridDashboard(), _gridApi()));
    await _settle(tester);

    final sentence = tester
        .getTopLeft(find.byKey(const ValueKey('live-situation')).first)
        .dy;
    final chart = tester.getTopLeft(find.byType(LastHourChart).first).dy;
    final tile = tester
        .getTopLeft(find.byKey(const ValueKey('tile-solar')).first)
        .dy;
    expect(sentence, lessThan(chart));
    expect(chart, lessThan(tile));
  });

  testWidgets('no grid: since when, from the server, and the urgent notice', (
    tester,
  ) async {
    useNarrowPhone(tester, height: 9000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(liveScreen(_outageDashboard(), _outageApi()));
    await _settle(tester);

    expect(find.text('AO VIVO · SEM REDE'), findsNWidgets(2));
    expect(
      find.textContaining(
        'Sem rede desde 14:22: a casa está na bateria (32%). '
        'No consumo de agora dura cerca de 3 h 35 min, até ~03:22 da madrugada.',
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining(
        'Sem rede desde 14:22: a casa está na bateria (31%).',
      ),
      findsOneWidget,
    );

    // The whole hour was without grid.
    expect(find.text('Última hora'), findsNWidgets(2));
    expect(find.text('sem rede'), findsNWidgets(2));

    // The urgent notice of the moment.
    expect(find.text('URGENTE'), findsOneWidget);
    expect(find.text('Rede fora: Inversor B'), findsOneWidget);
    expect(find.text('Gerador: Inversor B'), findsOneWidget);
    expect(find.text('Recomendado'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an old reading is said to be old and the chart stops "now"', (
    tester,
  ) async {
    useNarrowPhone(tester, height: 9000);
    addTearDown(tester.view.reset);
    final dashboard = _gridDashboard();
    final reading = (dashboard['server_time'] as num).toDouble();
    dashboard['server_time'] = reading + 150;
    await tester.pumpWidget(liveScreen(dashboard, _gridApi()));
    await _settle(tester);

    expect(find.text('SEM ATUALIZAÇÃO'), findsNWidgets(2));
    expect(find.textContaining('Sem atualização há 2 min.'), findsNWidgets(2));
    expect(
      tester
          .widgetList<LastHourChart>(find.byType(LastHourChart))
          .every((chart) => !chart.live),
      isTrue,
    );

    dashboard['server_time'] = reading + 4000;
    await tester.pumpWidget(liveScreen(dashboard, _gridApi()));
    await _settle(tester);
    expect(find.text('SEM COMUNICAÇÃO'), findsNWidgets(2));
    expect(
      find.textContaining('Última leitura há 1 h 6 min.'),
      findsNWidgets(2),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('an on-grid plant keeps its card and gets no empty block', (
    tester,
  ) async {
    useNarrowPhone(tester, height: 6000);
    addTearDown(tester.view.reset);
    final api = FakeLiveApi(
      recent: {
        'server_time': 1,
        'bucket_seconds': 30,
        'minutes': 60,
        'inverters': [],
      },
      advisoriesData: fixture('advisories_none.json'),
    );
    await tester.pumpWidget(
      liveScreen(fixture('growatt_dashboard.json'), api, plantId: 2),
    );
    await _settle(tester);

    expect(find.byKey(const ValueKey('on-grid-card')), findsOneWidget);
    expect(find.text('Geração do sistema on-grid'), findsOneWidget);
    expect(find.text('AVISOS DO MOMENTO'), findsNothing);
    expect(find.text('Última hora'), findsNothing);
    expect(find.text('AO VIVO'), findsNothing);
    expect(find.byKey(const ValueKey('advisories-2')), findsNothing);
    expect(
      api.recentCalls,
      lessThanOrEqualTo(1),
      reason: 'no inverter, so nothing to ask once the plant is known',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a battery plant whose server has no series shows the rest', (
    tester,
  ) async {
    useNarrowPhone(tester, height: 9000);
    addTearDown(tester.view.reset);
    final api = FakeLiveApi(
      recent: {
        'server_time': 1,
        'bucket_seconds': 30,
        'minutes': 60,
        'inverters': [],
      },
      advisoriesData: fixture('advisories_none.json'),
    );
    await tester.pumpWidget(liveScreen(_gridDashboard(), api));
    await _settle(tester);

    expect(find.text('AO VIVO'), findsNWidgets(2));
    expect(find.text('Última hora'), findsNothing);
    expect(find.text('AVISOS DO MOMENTO'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  group('one call failing never takes the screen down', () {
    testWidgets('the last hour fails: sentence and advisories stay', (
      tester,
    ) async {
      useNarrowPhone(tester, height: 9000);
      addTearDown(tester.view.reset);
      final api = _gridApi()..recent = null;
      await tester.pumpWidget(liveScreen(_gridDashboard(), api));
      await _settle(tester);

      expect(api.recentCalls, 1);
      expect(find.text('AO VIVO'), findsNWidgets(2));
      expect(find.text('Última hora'), findsNothing);
      expect(find.text('AVISOS DO MOMENTO'), findsOneWidget);
      expect(find.text('Consumo da casa'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });

    testWidgets('the advisories fail: sentence and chart stay', (tester) async {
      useNarrowPhone(tester, height: 9000);
      addTearDown(tester.view.reset);
      final api = _gridApi()..advisoriesData = null;
      await tester.pumpWidget(liveScreen(_gridDashboard(), api));
      await _settle(tester);

      expect(find.text('Última hora'), findsNWidgets(2));
      expect(find.text('AVISOS DO MOMENTO'), findsNothing);
      expect(find.text('AO VIVO'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });

    testWidgets('both fail: the overview is the one it always was', (
      tester,
    ) async {
      useNarrowPhone(tester, height: 9000);
      addTearDown(tester.view.reset);
      final api = FakeLiveApi();
      await tester.pumpWidget(liveScreen(_gridDashboard(), api));
      await _settle(tester);

      expect(find.text('Como está sua energia?'), findsOneWidget);
      expect(find.text('AO VIVO'), findsNWidgets(2));
      expect(find.text('Inversor A'), findsWidgets);
      expect(find.text('Última hora'), findsNothing);
      expect(find.text('AVISOS DO MOMENTO'), findsNothing);
      expect(find.textContaining('Exception'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('refreshing together with the overview', () {
    testWidgets('a new round keeps the old answers while it loads and fails', (
      tester,
    ) async {
      useNarrowPhone(tester, height: 9000);
      addTearDown(tester.view.reset);
      final api = _gridApi();
      await tester.pumpWidget(liveScreen(_gridDashboard(), api));
      await _settle(tester);
      expect(api.recentCalls, 1);
      expect(api.advisoriesCalls, 1);

      // The overview refreshes (30 s timer, pull, button) and the server is
      // unreachable now: nothing on screen changes.
      api
        ..recent = null
        ..advisoriesData = null;
      _container(tester).invalidate(dashboardProvider(1));
      await _settle(tester);
      expect(api.recentCalls, 2);
      expect(api.advisoriesCalls, 2);
      expect(find.text('Última hora'), findsNWidgets(2));
      expect(find.text('Tudo certo'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Then it comes back with news: the block follows.
      api
        ..recent = fixture('live_recent_outage.json')
        ..advisoriesData = fixture('advisories_outage_late.json');
      _container(tester).invalidate(dashboardProvider(1));
      await _settle(tester);
      expect(api.recentCalls, 3);
      expect(find.text('URGENTE'), findsOneWidget);
      expect(find.text('Tudo certo'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('never faster than every 15 seconds', (tester) async {
      useNarrowPhone(tester, height: 9000);
      addTearDown(tester.view.reset);
      final api = _gridApi();
      await tester.pumpWidget(
        liveScreen(
          _gridDashboard(),
          api,
          minRefresh: const Duration(seconds: 15),
        ),
      );
      await _settle(tester);
      expect(api.recentCalls, 1);

      for (var i = 0; i < 3; i++) {
        _container(tester).invalidate(dashboardProvider(1));
        await _settle(tester);
      }
      expect(api.recentCalls, 1, reason: 'the overview refreshed 3 times');
      expect(api.advisoriesCalls, 1);
      expect(find.text('Última hora'), findsNWidgets(2));
    });
  });

  testWidgets('the dark theme shows the same things', (tester) async {
    useNarrowPhone(tester, height: 9000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      liveScreen(_outageDashboard(), _outageApi(), theme: AppTheme.dark()),
    );
    await _settle(tester);
    expect(find.text('AO VIVO · SEM REDE'), findsNWidgets(2));
    expect(find.text('URGENTE'), findsOneWidget);
    expect(find.text('Última hora'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the texts of the card and the chart have no jargon', (
    tester,
  ) async {
    useNarrowPhone(tester, height: 9000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(liveScreen(_outageDashboard(), _outageApi()));
    await _settle(tester);

    final texts = <String>[
      for (final text in tester.widgetList<Text>(
        find.descendant(
          of: find.byKey(const ValueKey('live-situation')),
          matching: find.byType(Text),
        ),
      ))
        text.data ?? text.textSpan?.toPlainText() ?? '',
      for (final text in tester.widgetList<Text>(
        find.descendant(
          of: find.byType(LastHourChart),
          matching: find.byType(Text),
        ),
      ))
        text.data ?? '',
    ];
    expect(texts, isNotEmpty);
    for (final text in texts) {
      for (final word in ['SoC', 'BMS', 'bypass', 'PV ', 'kWp', 'SUB']) {
        expect(text, isNot(contains(word)), reason: text);
      }
    }
  });

  group('the strip on the top for attention and urgent', () {
    testWidgets('urgent: first thing under the title, before the cards', (
      tester,
    ) async {
      useNarrowPhone(tester, height: 9000);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(liveScreen(_outageDashboard(), _outageApi()));
      await _settle(tester);

      final banner = find.byKey(const ValueKey('advisory-banner'));
      expect(banner, findsOneWidget);
      expect(
        tester.getTopLeft(banner).dy,
        lessThan(
          tester
              .getTopLeft(find.byKey(const ValueKey('live-situation')).first)
              .dy,
        ),
      );
      expect(
        tester.getTopLeft(banner).dy,
        greaterThan(
          tester.getBottomLeft(find.text('Como está sua energia?')).dy,
        ),
      );
      expect(
        find.descendant(of: banner, matching: find.text('URGENTE')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: banner,
          matching: find.text('Rede fora: Inversor B'),
        ),
        findsOneWidget,
      );

      // Said once: the block below has no summary of its own and does not
      // list the card the summary came from, only the others.
      expect(find.text('URGENTE'), findsOneWidget);
      expect(find.text('Rede fora: Inversor B'), findsOneWidget);
      expect(find.text('Gerador: Inversor B'), findsOneWidget);
      expect(find.text('AVISOS DO MOMENTO'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('attention shows the strip in the dark theme too', (
      tester,
    ) async {
      useNarrowPhone(tester, height: 9000);
      addTearDown(tester.view.reset);
      final api = FakeLiveApi(
        recent: fixture('live_recent_transition.json'),
        advisoriesData: fixture('advisories_attention.json'),
      );
      await tester.pumpWidget(
        liveScreen(_outageDashboard(), api, theme: AppTheme.dark()),
      );
      await _settle(tester);

      final banner = find.byKey(const ValueKey('advisory-banner'));
      expect(
        find.descendant(of: banner, matching: find.text('ATENÇÃO')),
        findsOneWidget,
      );
      expect(find.text('Rede fora: Inversor A'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('everything fine: nothing changes on the top', (tester) async {
      useNarrowPhone(tester, height: 9000);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(liveScreen(_gridDashboard(), _gridApi()));
      await _settle(tester);
      expect(find.byKey(const ValueKey('advisory-banner')), findsNothing);
      expect(find.text('URGENTE'), findsNothing);
      expect(find.text('ATENÇÃO'), findsNothing);
      expect(find.text('Tudo certo'), findsOneWidget);
    });

    testWidgets('touching it takes the screen down to "Avisos do momento"', (
      tester,
    ) async {
      useNarrowPhone(tester, height: 700);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(liveScreen(_outageDashboard(), _outageApi()));
      await _settle(tester);
      expect(
        find.text('AVISOS DO MOMENTO'),
        findsNothing,
        reason: 'far below, not even built yet',
      );

      await tester.tap(find.byKey(const ValueKey('advisory-banner')));
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      final heading = find.text('AVISOS DO MOMENTO');
      expect(heading, findsOneWidget);
      final top = tester.getTopLeft(heading).dy;
      expect(top, greaterThanOrEqualTo(0));
      expect(top, lessThan(700 / 2), reason: 'it is up on the screen');
      expect(tester.takeException(), isNull);
    });

    testWidgets('with reduced motion it just goes there', (tester) async {
      useNarrowPhone(tester, height: 700);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: liveScreen(_outageDashboard(), _outageApi()),
        ),
      );
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('advisory-banner')));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('AVISOS DO MOMENTO'), findsOneWidget);
    });

    testWidgets('nothing more to list: the strip says it all, no button', (
      tester,
    ) async {
      useNarrowPhone(tester, height: 9000);
      addTearDown(tester.view.reset);
      final advisories = fixture('advisories_attention.json');
      final inverter = (advisories['inverters'] as List).first as Map;
      inverter['cards'] = [(inverter['cards'] as List).first];
      advisories['inverters'] = [inverter];
      final api = FakeLiveApi(
        recent: fixture('live_recent_transition.json'),
        advisoriesData: advisories,
      );
      await tester.pumpWidget(liveScreen(_outageDashboard(), api));
      await _settle(tester);

      expect(find.byKey(const ValueKey('advisory-banner')), findsOneWidget);
      expect(find.byIcon(Icons.keyboard_arrow_down_rounded), findsNothing);
      expect(find.text('AVISOS DO MOMENTO'), findsNothing);
      expect(find.text('Rede fora: Inversor A'), findsOneWidget);
    });
  });
}
