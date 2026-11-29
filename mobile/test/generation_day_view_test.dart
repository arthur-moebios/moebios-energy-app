import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/core/theme/app_theme.dart';
import 'package:moebios_mobile/features/generation/generation_freshness.dart';
import 'package:moebios_mobile/features/live/live_palette.dart';
import 'package:moebios_mobile/features/reports/growatt/generation_day_view.dart';
import 'package:moebios_mobile/features/reports/growatt/growatt_report_models.dart';

import 'roboto_support.dart';
import 'support.dart';

Map<String, dynamic> _report() => fixture('growatt_report.json');

List<GrowattDeviceReport> _devices(Map<String, dynamic> report) =>
    GrowattDeviceReport.parseDevices(report['generation_only_devices']);

/// A copy of the report with one more day of sun: 25/11, no daily total.
Map<String, dynamic> _twoDays() {
  final report = _report();
  final device =
      (report['generation_only_devices'] as List).first as Map<String, dynamic>;
  final extra = [
    {'measured_at': '2026-11-25T09:00:00+00:00', 'power_w': 1200.0},
    {'measured_at': '2026-11-25T15:00:00+00:00', 'power_w': 3600.0},
    {'measured_at': '2026-11-25T20:00:00+00:00', 'power_w': 300.0},
  ];
  device['local_pv_input_power_curve'] = [
    ...extra,
    ...(device['local_pv_input_power_curve'] as List),
  ];
  return report;
}

GenerationFreshness _fresh(String state) => GenerationFreshness.of(
  ((fixture('growatt_dashboard_$state.json')['generation_devices'] as List)
          .first
      as Map<String, dynamic>),
);

// 29/11, three days after the last reading.
final _now = DateTime.utc(2026, 11, 29, 15);

Future<void> _pump(
  WidgetTester tester,
  Map<String, dynamic> report, {
  Map<int, GenerationFreshness> freshness = const {},
  DateTime? now,
  ThemeData? theme,
  double width = 360,
}) async {
  useNarrowPhone(tester, width: width, height: 4000);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: theme ?? AppTheme.light(),
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: GenerationDayView(
            devices: _devices(report),
            freshness: freshness,
            now: now ?? _now,
          ),
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 100));
}

List<String> _texts(WidgetTester tester) => [
  for (final text in tester.widgetList<Text>(find.byType(Text)))
    text.data ?? text.textSpan?.toPlainText() ?? '',
];

void main() {
  setUpAll(() async {
    await initPtBr();
    await loadRoboto();
  });

  testWidgets('the number and the two sentences of the day', (tester) async {
    await _pump(tester, _report());

    expect(find.text('18,6'), findsOneWidget);
    expect(find.text('kWh'), findsOneWidget);
    expect(find.text('Em 26/11 as placas geraram 18,6 kWh.'), findsOneWidget);
    expect(
      find.text('Geraram das 05:20 às 17:46, com pico de 4,8 kW às 12:30.'),
      findsOneWidget,
    );
    expect(find.text('26/11'), findsWidgets);
    expect(find.text('MIN 8000tl-x'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('"hoje" only when it is today in Brasília', (tester) async {
    // 26/11 at 23:30 in Brasília is already 27/11 02:30 in UTC.
    await _pump(tester, _report(), now: DateTime.utc(2026, 11, 27, 2, 30));
    expect(find.text('Hoje as placas geraram 18,6 kWh.'), findsOneWidget);
    expect(find.text('26/11 · hoje'), findsOneWidget);
    expect(find.textContaining('Em 26/11'), findsNothing);

    // Three days later it is "Em 26/11", never "hoje".
    await _pump(tester, _report());
    expect(find.text('Em 26/11 as placas geraram 18,6 kWh.'), findsOneWidget);
    expect(find.text('26/11'), findsWidgets);
    expect(find.textContaining('hoje'), findsNothing);
    expect(find.textContaining('Hoje'), findsNothing);
  });

  testWidgets('the curve is in the color of the sun, with hours and kW', (
    tester,
  ) async {
    await _pump(tester, _report());

    final chart = find.byKey(const ValueKey('generation-day-chart'));
    expect(chart, findsOneWidget);
    final paint = tester.widget<CustomPaint>(
      find.descendant(of: chart, matching: find.byType(CustomPaint)),
    );
    final canvas = TestRecordingCanvas();
    paint.painter!.paint(canvas, tester.getSize(chart));
    final paths = canvas.invocations
        .where((call) => call.invocation.memberName == #drawPath)
        .map((call) => call.invocation.positionalArguments[1] as Paint)
        .toList();
    // The area under the line and the line, both in the sun's color.
    expect(paths, hasLength(2));
    expect(
      paths.first.color.withValues(alpha: 1).toARGB32(),
      LivePalette.light.sun.toARGB32(),
    );
    expect(paths.first.color.a, lessThan(0.5));
    expect(paths.last.color.toARGB32(), LivePalette.light.sun.toARGB32());
    expect(LivePalette.light.sun, const Color(0xFFC9962B));
    // The hours 06h to 18h, the scale in kW and the peak.
    final words = canvas.invocations
        .where((call) => call.invocation.memberName == #drawParagraph)
        .length;
    expect(words, greaterThanOrEqualTo(5 + 3 + 1));

    final semantics = tester.getSemantics(chart);
    expect(
      semantics.label,
      'Potência das placas em 26/11, das 05:20 às 17:46, com pico de 4,8 kW.',
    );
  });

  testWidgets('the dark theme draws the same curve in its own sun', (
    tester,
  ) async {
    await _pump(tester, _report(), theme: AppTheme.dark());
    await tester.pump(const Duration(milliseconds: 500));
    final chart = find.byKey(const ValueKey('generation-day-chart'));
    final paint = tester.widget<CustomPaint>(
      find.descendant(of: chart, matching: find.byType(CustomPaint)),
    );
    final canvas = TestRecordingCanvas();
    paint.painter!.paint(canvas, tester.getSize(chart));
    final line = canvas.invocations
        .where((call) => call.invocation.memberName == #drawPath)
        .map((call) => call.invocation.positionalArguments[1] as Paint)
        .last;
    expect(line.color.toARGB32(), LivePalette.dark.sun.toARGB32());
  });

  testWidgets('the groups of panels are one tap away, closed', (tester) async {
    await _pump(tester, _report());
    expect(find.text('Ver por grupo de placas'), findsOneWidget);
    expect(find.text('Grupo de placas 1'), findsNothing);

    await tester.tap(find.text('Ver por grupo de placas'));
    await tester.pumpAndSettle();
    expect(find.text('Grupo de placas 1'), findsOneWidget);
    expect(find.text('Grupo de placas 2'), findsOneWidget);
  });

  testWidgets('the days before, as bars in kWh, the chosen one marked', (
    tester,
  ) async {
    await _pump(tester, _report());
    expect(find.text('Energia gerada por dia'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('generation-bar-2026-11-26')),
      findsOneWidget,
    );
    expect(find.text('18,6 kWh'), findsOneWidget);
    expect(find.text('16/11'), findsOneWidget);
    expect(find.text('19,0 kWh'), findsOneWidget);
    expect(find.text('15/11'), findsOneWidget);
    expect(find.text('24,4 kWh'), findsOneWidget);
    expect(
      find.textContaining('Só os dias em que o inversor mandou leitura'),
      findsOneWidget,
    );
  });

  testWidgets('with two days the arrows move between them', (tester) async {
    await _pump(tester, _twoDays());
    expect(
      find.byKey(const ValueKey('generation-day-previous')),
      findsOneWidget,
    );
    expect(
      tester
          .widget<IconButton>(find.byKey(const ValueKey('generation-day-next')))
          .onPressed,
      isNull,
      reason: 'it opens on the last day',
    );

    await tester.tap(find.byKey(const ValueKey('generation-day-previous')));
    await tester.pump();
    // 25/11 has no daily total: the number is the peak, said as such.
    expect(
      find.text('Em 25/11 o pico das placas foi de 3,6 kW.'),
      findsOneWidget,
    );
    expect(find.text('3,6'), findsOneWidget);
    expect(find.text('kW'), findsOneWidget);
    expect(
      find.text('Geraram das 06:00 às 17:00, com pico de 3,6 kW às 12:00.'),
      findsOneWidget,
    );
    expect(
      tester
          .widget<IconButton>(
            find.byKey(const ValueKey('generation-day-previous')),
          )
          .onPressed,
      isNull,
    );

    await tester.tap(find.byKey(const ValueKey('generation-day-next')));
    await tester.pump();
    expect(find.text('Em 26/11 as placas geraram 18,6 kWh.'), findsOneWidget);
  });

  testWidgets('a silent inverter is said on top, the day stays as it was', (
    tester,
  ) async {
    await _pump(tester, _report(), freshness: {1: _fresh('stale')});
    expect(
      find.text('Sem leitura há 3 dias. A última chegou em 26/11 às 17:46.'),
      findsOneWidget,
    );
    expect(find.text('Em 26/11 as placas geraram 18,6 kWh.'), findsOneWidget);

    // Live and night say nothing of the sort.
    await _pump(tester, _report(), freshness: {1: _fresh('night')});
    expect(find.byKey(const ValueKey('generation-day-silent')), findsNothing);
  });

  testWidgets('no curve yet: says so and when the last reading came', (
    tester,
  ) async {
    final report = _report();
    final device =
        (report['generation_only_devices'] as List).first
            as Map<String, dynamic>;
    for (final key in [
      'local_pv_input_power_curve',
      'local_ac_power_curve',
      'local_pv1_power_curve',
      'local_pv2_power_curve',
      'local_daily_generation_history',
    ]) {
      device[key] = <Object?>[];
    }
    await _pump(tester, report, freshness: {1: _fresh('stale')});
    expect(find.text('Ainda não há curva de geração guardada'), findsOneWidget);
    expect(
      find.text('A última leitura chegou em 26/11 às 17:46.'),
      findsOneWidget,
    );

    await _pump(tester, report);
    expect(
      find.text('Ainda não chegou nenhuma leitura deste inversor.'),
      findsOneWidget,
    );
  });

  testWidgets('no jargon in the view of the day', (tester) async {
    await _pump(tester, _report(), freshness: {1: _fresh('stale')});
    await tester.tap(find.text('Ver por grupo de placas'));
    await tester.pumpAndSettle();
    final jargon = RegExp(
      r'on-grid|\bFV\b|\bCC\b|\bCA\b|\bAC\b|\bDC\b|String|Modbus|ShineServer|\bVA\b|MPPT|registrador|portal|Relato do inversor',
      caseSensitive: false,
    );
    for (final text in _texts(tester)) {
      expect(text, isNot(matches(jargon)), reason: text);
    }
  });

  testWidgets('nothing is cut on 320 dp with big letters', (tester) async {
    for (final scale in [1.0, 1.3, 2.0]) {
      useNarrowPhone(tester, width: 320, height: 4000);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: GenerationDayView(
                  devices: _devices(_report()),
                  freshness: {1: _fresh('stale')},
                  now: _now,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      for (final element in find.byType(Text).evaluate()) {
        final paragraph = element.renderObject! as RenderParagraph;
        expect(
          paragraph.didExceedMaxLines,
          isFalse,
          reason: '"${paragraph.text.toPlainText()}" x$scale',
        );
        expect(paragraph.text.toPlainText(), isNot(contains('…')));
      }
      expect(tester.takeException(), isNull, reason: 'x$scale');
    }
  });
}
