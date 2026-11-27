import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/core/theme/app_theme.dart';
import 'package:moebios_mobile/features/live/live_chart.dart';
import 'package:moebios_mobile/features/live/live_models.dart';

import 'support.dart';

LiveRecent _recent(String name) => LiveRecent.fromJson(fixture(name));

Widget _chart(
  LiveSeries series,
  double serverTime, {
  ThemeData? theme,
  bool live = true,
  bool reduceMotion = false,
}) => MaterialApp(
  theme: theme ?? AppTheme.light(),
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: reduceMotion),
    child: Scaffold(
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: LastHourChart(
          series: series,
          serverTime: serverTime,
          live: live,
        ),
      ),
    ),
  ),
);

void main() {
  setUpAll(initPtBr);

  testWidgets('shows title, scale, time axis and the three sources', (
    tester,
  ) async {
    useNarrowPhone(tester);
    addTearDown(tester.view.reset);
    final recent = _recent('live_recent_grid.json');
    await tester.pumpWidget(_chart(recent.forInverter(1)!, recent.serverTime));

    expect(find.text('Última hora'), findsOneWidget);
    expect(find.text('Consumo'), findsOneWidget);
    expect(find.text('Sol'), findsNothing, reason: 'no sun in this hour');
    expect(find.text('há 60 min'), findsOneWidget);
    expect(find.text('há 30 min'), findsOneWidget);
    expect(find.text('agora'), findsOneWidget);
    expect(find.text('na rede'), findsOneWidget);
    expect(find.text('na bateria'), findsOneWidget);
    expect(find.text('sem rede'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the sun gets its own legend only when there was sun', (
    tester,
  ) async {
    useNarrowPhone(tester);
    addTearDown(tester.view.reset);
    final recent = _recent('live_recent_grid.json');
    final series = recent.forInverter(1)!;
    final sunny = LiveSeries(
      inverterId: 1,
      name: series.name,
      points: [
        for (final point in series.points)
          LivePoint(
            t: point.t,
            loadW: point.loadW,
            solarW: 900,
            onBattery: point.onBattery,
            gridPresent: point.gridPresent,
          ),
      ],
    );
    await tester.pumpWidget(_chart(sunny, recent.serverTime));
    expect(find.text('Sol'), findsOneWidget);
    expect(
      tester.getSemantics(find.byType(LastHourChart)).label,
      contains('sol até 900 W, agora 900 W'),
    );
  });

  testWidgets('a screen reader gets the same facts as the drawing', (
    tester,
  ) async {
    useNarrowPhone(tester);
    addTearDown(tester.view.reset);
    final recent = _recent('live_recent_transition.json');
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_chart(recent.forInverter(1)!, recent.serverTime));

    final label = tester.getSemantics(find.byType(LastHourChart)).label;
    expect(label, startsWith('Última hora: consumo da casa entre '));
    expect(label, contains('sem geração de sol'));
    expect(label, contains('min na rede'));
    expect(label, contains('min sem rede'));
    handle.dispose();
  });

  testWidgets('touching the chart tells the time and the values of a point', (
    tester,
  ) async {
    useNarrowPhone(tester);
    addTearDown(tester.view.reset);
    final recent = _recent('live_recent_grid.json');
    await tester.pumpWidget(_chart(recent.forInverter(1)!, recent.serverTime));
    expect(find.byKey(const ValueKey('live-chart-tip')), findsNothing);

    final area = find.byKey(const ValueKey('live-chart-area'));
    final box = tester.getRect(area);
    await tester.tapAt(Offset(box.right - 1, box.center.dy));
    await tester.pump();

    // The last bucket: 11:27, on the grid, battery 77%, 2.128 W, no sun.
    expect(find.text('11:27 · Na rede · bateria 77%'), findsOneWidget);
    expect(find.text('Consumo 2.128 W · Sol 0 W'), findsOneWidget);

    // It goes away by itself.
    await tester.pump(const Duration(seconds: 3));
    expect(find.byKey(const ValueKey('live-chart-tip')), findsNothing);
  });

  testWidgets('dragging along the chart follows the finger', (tester) async {
    useNarrowPhone(tester);
    addTearDown(tester.view.reset);
    final recent = _recent('live_recent_grid.json');
    await tester.pumpWidget(_chart(recent.forInverter(1)!, recent.serverTime));

    final box = tester.getRect(find.byKey(const ValueKey('live-chart-area')));
    final gesture = await tester.startGesture(
      Offset(box.left + 2, box.center.dy),
    );
    await gesture.moveBy(const Offset(30, 0));
    await tester.pump();
    final early = tester
        .widgetList<Text>(
          find.descendant(
            of: find.byKey(const ValueKey('live-chart-tip')),
            matching: find.byType(Text),
          ),
        )
        .first
        .data!;
    expect(early, startsWith('10:3'));

    await gesture.moveTo(Offset(box.right - 2, box.center.dy));
    await tester.pump();
    final late = tester
        .widgetList<Text>(
          find.descendant(
            of: find.byKey(const ValueKey('live-chart-tip')),
            matching: find.byType(Text),
          ),
        )
        .first
        .data!;
    expect(late, startsWith('11:27 · Na rede'));
    await gesture.up();
    await tester.pump(const Duration(seconds: 3));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the tip tells when the house was without grid', (tester) async {
    useNarrowPhone(tester);
    addTearDown(tester.view.reset);
    final recent = _recent('live_recent_outage.json');
    await tester.pumpWidget(_chart(recent.forInverter(1)!, recent.serverTime));

    final box = tester.getRect(find.byKey(const ValueKey('live-chart-area')));
    await tester.tapAt(Offset(box.center.dx, box.center.dy));
    await tester.pump();
    expect(find.textContaining('Sem rede, na bateria'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('no points: says so instead of drawing nothing', (tester) async {
    useNarrowPhone(tester);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _chart(const LiveSeries(inverterId: 1, name: 'A', points: []), 1000),
    );
    expect(find.text('Ainda sem dados da última hora.'), findsOneWidget);
    expect(find.byKey(const ValueKey('live-chart-area')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a hole in the readings and a silent inverter draw fine', (
    tester,
  ) async {
    useNarrowPhone(tester);
    addTearDown(tester.view.reset);
    final points = [
      for (var t = 0.0; t < 900; t += 30)
        LivePoint(t: t, loadW: 400 + t / 10, solarW: 0, gridPresent: true),
      // 15 minutes of silence, then it comes back with a missing value.
      for (var t = 1800.0; t < 2400; t += 30)
        LivePoint(
          t: t,
          loadW: t > 2100 ? null : 900,
          solarW: 0,
          onBattery: true,
          gridPresent: false,
        ),
    ];
    await tester.pumpWidget(
      _chart(
        LiveSeries(inverterId: 1, name: 'A', points: points),
        3600,
        live: false,
        theme: AppTheme.dark(),
        reduceMotion: true,
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Última hora'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('the spoken description handles an empty and a plain series', () {
    expect(
      lastHourDescription(
        const LiveSeries(inverterId: 1, name: 'A', points: []),
        bucketSeconds: 30,
      ),
      'Última hora: ainda sem dados.',
    );
    final recent = _recent('live_recent_grid.json');
    final text = lastHourDescription(
      recent.forInverter(1)!,
      bucketSeconds: recent.bucketSeconds,
    );
    expect(text, contains('consumo da casa entre'));
    expect(text, contains('a casa ficou'));
    for (final word in ['SoC', 'BMS', 'bypass', 'PV', 'kWp']) {
      expect(text, isNot(contains(word)));
    }
  });
}
