import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/core/network/api_client.dart';
import 'package:moebios_mobile/core/providers.dart';
import 'package:moebios_mobile/core/theme/app_theme.dart';
import 'package:moebios_mobile/features/dashboard/battery_cycle_models.dart';
import 'package:moebios_mobile/features/dashboard/dashboard_screen.dart';
import 'package:moebios_mobile/features/live/live_feed.dart';
import 'package:moebios_mobile/features/shell/live_refresh.dart';
import 'package:moebios_mobile/shared/animated_energy_flow.dart';
import 'package:moebios_mobile/shared/app_widgets.dart';
import 'package:moebios_mobile/shared/clock_builder.dart';

import 'fake_clock.dart';
import 'live_support.dart';
import 'support.dart';

Future<BatteryCycle> _noCycleRoute() async {
  final options = RequestOptions(path: '/plants/1/reports/battery-cycle');
  throw DioException(
    requestOptions: options,
    type: DioExceptionType.badResponse,
    response: Response<Object?>(requestOptions: options, statusCode: 404),
  );
}

/// What the server answers at the moment of [clock]: the readings were taken
/// [age] seconds before. (Invented data: the fixture of a plant on the grid.)
JsonMap _answerAt(FakeClock clock, {double age = 2, bool online = true}) {
  final data = fixture('live_dashboard_grid.json');
  final serverTime = clock.now.millisecondsSinceEpoch / 1000;
  data['server_time'] = serverTime;
  for (final inverter in (data['inverters'] as List).cast<JsonMap>()) {
    inverter['timestamp'] = serverTime - age;
    inverter['online'] = online;
  }
  return data;
}

DioException _tooMany() => DioException(
  requestOptions: RequestOptions(path: '/plants/1/dashboard'),
  response: Response(
    requestOptions: RequestOptions(path: '/plants/1/dashboard'),
    statusCode: 429,
  ),
  type: DioExceptionType.badResponse,
);

class _Overview {
  _Overview(this.clock) : answer = (() async => _answerAt(clock));

  final FakeClock clock;
  Future<JsonMap> Function() answer;
  int asked = 0;
}

Widget _screen(
  _Overview overview, {
  bool polling = false,
  bool reduceMotion = false,
}) {
  final screen = const DashboardScreen();
  return ProviderScope(
    overrides: [
      selectedPlantProvider.overrideWith(() => FixedPlant(1)),
      deviceClockProvider.overrideWithValue(overview.clock.call),
      dashboardProvider(1).overrideWith((ref) {
        overview.asked++;
        return overview.answer();
      }),
      batteryCycleProvider.overrideWith((ref, query) => _noCycleRoute()),
      // With fewer animations the size of the chart block changes without a
      // transition, which the framework's debug checks do not like: those
      // tests go without the last hour.
      apiClientProvider.overrideWithValue(
        reduceMotion
            ? FakeLiveApi()
            : FakeLiveApi(
                recent: fixture('live_recent_grid.json'),
                advisoriesData: fixture('advisories_ok.json'),
              ),
      ),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
        child: child!,
      ),
      home: Scaffold(
        body: polling ? LiveRefreshScope(active: true, child: screen) : screen,
      ),
    ),
  );
}

/// How far along the line the dots of every inverter are.
List<double> _dots(WidgetTester tester) => [
  for (final paint in tester.widgetList<CustomPaint>(
    find.descendant(
      of: find.byType(AnimatedEnergyFlow),
      matching: find.byType(CustomPaint),
    ),
  ))
    if (paint.painter.runtimeType.toString().contains('Flow'))
      (paint.painter! as dynamic).progress as double,
];

void main() {
  setUpAll(initPtBr);

  testWidgets('"Atualizado" and "Última leitura" count in words, by the '
      'second', (tester) async {
    useNarrowPhone(tester, height: 9000);
    addTearDown(tester.view.reset);
    final overview = _Overview(FakeClock());
    await tester.pumpWidget(_screen(overview));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Atualizado agora · puxe para atualizar'), findsOneWidget);
    expect(find.text('Última leitura · agora'), findsNWidgets(2));

    await overview.clock.pass(tester, const Duration(seconds: 6));
    expect(
      find.text('Atualizado há 6 s · puxe para atualizar'),
      findsOneWidget,
    );
    expect(find.text('Última leitura · há 8 s'), findsNWidgets(2));

    await overview.clock.pass(tester, const Duration(seconds: 114));
    expect(
      find.text('Atualizado há 2 min · puxe para atualizar'),
      findsOneWidget,
    );
    expect(find.text('Última leitura · há 2 min'), findsNWidgets(2));
    expect(find.textContaining('Horário indisponível'), findsNothing);
  });

  testWidgets('every 5 s a new answer: the age goes back to "agora" and the '
      'screen never blinks', (tester) async {
    useNarrowPhone(tester, height: 9000);
    addTearDown(tester.view.reset);
    final overview = _Overview(FakeClock());
    await tester.pumpWidget(_screen(overview, polling: true));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(overview.asked, 1);

    for (var second = 1; second <= 60; second++) {
      await overview.clock.pass(tester, const Duration(seconds: 1));
      expect(
        find.byType(LoadingPanel),
        findsNothing,
        reason: 'no spinner over the data, second $second',
      );
      expect(find.text('Inversor A'), findsOneWidget, reason: 'second $second');
    }
    expect(overview.asked, 13, reason: 'the load and a round every 5 s');
    expect(find.text('Atualizado agora · puxe para atualizar'), findsOneWidget);
  });

  testWidgets('a round that fails keeps the data, the age keeps growing and '
      'the first answer puts it right', (tester) async {
    useNarrowPhone(tester, height: 9000);
    addTearDown(tester.view.reset);
    final overview = _Overview(FakeClock());
    await tester.pumpWidget(_screen(overview, polling: true));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    overview.answer = () async => throw _tooMany();
    await overview.clock.pass(tester, const Duration(seconds: 5));
    expect(overview.asked, 2, reason: 'the round that failed');
    overview.answer = () async => _answerAt(overview.clock);

    // The next round waits 10 s, not 5: the screen says how old it is.
    await overview.clock.pass(tester, const Duration(seconds: 9));
    expect(overview.asked, 2);
    expect(find.text('Inversor A'), findsOneWidget);
    expect(find.text('Tentar novamente'), findsNothing);
    expect(find.byType(LoadingPanel), findsNothing);
    expect(
      find.text('Atualizado há 14 s · puxe para atualizar'),
      findsOneWidget,
    );
    expect(find.text('Última leitura · há 16 s'), findsNWidgets(2));

    await overview.clock.pass(tester, const Duration(seconds: 1));
    expect(overview.asked, 3);
    expect(find.text('Atualizado agora · puxe para atualizar'), findsOneWidget);

    // And back to every 5 s.
    await overview.clock.pass(tester, const Duration(seconds: 5));
    expect(overview.asked, 4);
  });

  testWidgets('the first load that fails still shows the error to retry', (
    tester,
  ) async {
    useNarrowPhone(tester, height: 9000);
    addTearDown(tester.view.reset);
    final overview = _Overview(FakeClock())
      ..answer = () async => throw _tooMany();
    await tester.pumpWidget(_screen(overview));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Tentar novamente'), findsOneWidget);
    expect(overview.asked, 1, reason: 'no hidden retries');
  });

  group('the dots of the flow, in the overview', () {
    testWidgets('run with fewer animations while the reading is recent, and '
        'stop when it gets old', (tester) async {
      useNarrowPhone(tester, height: 9000);
      addTearDown(tester.view.reset);
      final overview = _Overview(FakeClock());
      await tester.pumpWidget(_screen(overview, reduceMotion: true));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 300));

      expect(_dots(tester), hasLength(2));
      expect(_dots(tester).every((progress) => progress > 0), isTrue);
      expect(tester.binding.hasScheduledFrame, isTrue);

      // No new answer: after 90 s the reading is old and everything stops.
      await overview.clock.pass(tester, const Duration(seconds: 80));
      expect(_dots(tester).every((progress) => progress > 0), isTrue);
      await overview.clock.pass(tester, const Duration(seconds: 12));
      await tester.pump(const Duration(milliseconds: 300));
      expect(_dots(tester), everyElement(0));
      await overview.clock.pass(tester, const Duration(seconds: 2));
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('start again with the next answer', (tester) async {
      useNarrowPhone(tester, height: 9000);
      addTearDown(tester.view.reset);
      final overview = _Overview(FakeClock());
      overview.answer = () async =>
          _answerAt(overview.clock, age: overview.asked == 1 ? 200 : 2);
      await tester.pumpWidget(
        _screen(overview, polling: true, reduceMotion: true),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(_dots(tester), everyElement(0), reason: 'a reading 200 s old');

      await overview.clock.pass(tester, const Duration(seconds: 5));
      await tester.pump(const Duration(milliseconds: 300));
      expect(_dots(tester).every((progress) => progress > 0), isTrue);
    });

    testWidgets('stand still for an inverter without signal', (tester) async {
      useNarrowPhone(tester, height: 9000);
      addTearDown(tester.view.reset);
      final clock = FakeClock();
      final overview = _Overview(clock)
        ..answer = () async => _answerAt(clock, online: false);
      await tester.pumpWidget(_screen(overview, reduceMotion: true));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 300));

      expect(_dots(tester), everyElement(0));
    });
  });

  test('the last hour and the advisories follow no faster than every 30 s', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(liveMinRefreshProvider), const Duration(seconds: 30));
  });
}
