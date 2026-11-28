import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/core/auth/auth_repository.dart';
import 'package:moebios_mobile/core/network/api_client.dart';
import 'package:moebios_mobile/core/providers.dart';
import 'package:moebios_mobile/core/theme/app_theme.dart';
import 'package:moebios_mobile/features/reports/battery/battery_view.dart';
import 'package:moebios_mobile/features/reports/battery/battery_view_charts.dart';
import 'package:moebios_mobile/features/reports/battery/battery_view_models.dart';

import 'support.dart';

/// Answers `batteryView` with fixtures, in order; a number throws that status.
class _FakeApi extends ApiClient {
  _FakeApi(this.answers) : super(AuthRepository());

  final List<Object> answers;
  final calls = <({int? start, int? end, String? night})>[];

  @override
  Future<JsonMap> batteryView(
    int plantId, {
    int? dayStartHour,
    int? dayEndHour,
    String? nightDate,
  }) async {
    calls.add((start: dayStartHour, end: dayEndHour, night: nightDate));
    final answer =
        answers[calls.length > answers.length
            ? answers.length - 1
            : calls.length - 1];
    if (answer is int) {
      throw DioException(
        requestOptions: RequestOptions(path: '/battery-view'),
        response: Response(
          requestOptions: RequestOptions(path: '/battery-view'),
          statusCode: answer,
        ),
      );
    }
    return answer as JsonMap;
  }
}

final _jargon = RegExp(
  r'SoC|BMS|bypass|\bPV\b|kWp|reserva operacional|irradi|DioException|Exception',
  caseSensitive: false,
);

Future<_FakeApi> _pump(
  WidgetTester tester,
  List<Object> answers, {
  bool dark = false,
  double width = 700,
  void Function(String date, int inverterId)? onOpenDay,
  bool disableAnimations = false,
  int? inverterId,
  ValueChanged<int>? onInverterChanged,
}) async {
  useNarrowPhone(tester, width: width, height: 14000);
  addTearDown(tester.view.reset);
  final api = _FakeApi(answers);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [apiClientProvider.overrideWithValue(api)],
      child: MaterialApp(
        theme: dark ? AppTheme.dark() : AppTheme.light(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(disableAnimations: disableAnimations),
          child: child!,
        ),
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: BatteryView(
              plantId: 1,
              dayStartHour: 10,
              dayEndHour: 16,
              inverterId: inverterId,
              onInverterChanged: onInverterChanged,
              onOpenDay: onOpenDay,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return api;
}

List<String> _allTexts(WidgetTester tester) => [
  for (final text in tester.widgetList<Text>(find.byType(Text)))
    text.data ?? text.textSpan?.toPlainText() ?? '',
];

/// A text inside the "Bateria agora" card (the legends below also say
/// "Carregando").
Finder _inNow(String text) => find.descendant(
  of: find.byKey(const ValueKey('battery-now')),
  matching: find.text(text),
);

Finder get _outagePlot => find.byWidgetPredicate(
  (widget) => widget is CustomPaint && widget.painter is BatteryOutagePainter,
);

Finder get _historyPlot => find.byWidgetPredicate(
  (widget) => widget is CustomPaint && widget.painter is BatteryHistoryPainter,
);

void main() {
  setUpAll(initPtBr);

  group('reading the contract', () {
    test('a normal answer: now, projection, history, outages, night', () {
      final data = BatteryViewData.fromJson(
        fixture('battery_view_normal.json'),
      );
      expect(data.status, BatteryViewStatus.ok);
      expect(data.loading, isFalse);
      expect(data.offsetMinutes, -180);
      expect(data.inverters.map((i) => i.name), ['Inversor A', 'Inversor B']);
      final a = data.inverters.first;
      expect(a.state, 'ok');
      expect(a.now!.percent, 82);
      expect(a.now!.state, 'charging');
      expect(a.now!.storedKwh, 7.9);
      expect(a.now!.loadW, 561);
      expect(a.reserve!.percent, 5);
      final o = a.outage;
      expect(o.status, BlockStatus.ok);
      expect(o.gridDown, isFalse);
      expect(o.main!.minutes, 744);
      expect(o.normal!.durationLabel, '10 h 50 min');
      expect(o.chart!.curves.map((c) => c.key), ['current', 'normal']);
      expect(o.chart!.curves.first.points.first, (o.chart!.now, 82.0));
      expect(o.chart!.sun.available, isTrue);
      expect(o.bars.map((b) => b.watts), [561, 644]);
      expect(o.tips.where((t) => t.kind == 'appliance'), hasLength(4));
      final h = a.history;
      expect(h.ranges.map((r) => r.key), ['24h', '3d', '7d']);
      expect(h.rangeFor(null)!.key, '24h');
      expect(h.rangeFor('7d')!.label, '7 dias');
      expect(h.rangeFor('24h')!.gridOut, hasLength(1));
      expect(h.rangeFor('24h')!.min!.percent, 14);
      expect(a.outages.strip, hasLength(30));
      expect(a.outages.list.first.held, isTrue);
      expect(a.outages.list.first.date, '2026-11-26');
      expect(a.night.title, 'Desde as 16h de ontem');
      expect(a.night.previousDate, '2026-11-25');
      expect(a.night.nextDate, isNull);
      expect(a.night.totalHours, 18);
      expect(a.night.fullBattery!.minutes, 874);
      expect(a.sources.map((s) => s.title).first, 'Bateria cadastrada');
      // The inverter that lasts longer than the horizon.
      final b = data.inverters.last;
      expect(b.outage.main!.beyondHorizon, isTrue);
      expect(b.outage.chart!.sun.available, isFalse);
      expect(b.now!.state, 'full_idle');
    });

    test('the grid is out: the charge measured so far comes with it', () {
      final data = BatteryViewData.fromJson(
        fixture('battery_view_outage.json'),
      );
      final o = data.inverters.first.outage;
      expect(o.gridDown, isTrue);
      expect(o.title, 'A rede está fora desde 14:22');
      expect(o.chart!.past.length, greaterThan(10));
      expect(o.chart!.from, o.chart!.past.first.$1);
      expect(data.inverters.last.now!.level, 'low');
    });

    test('stale and on-grid answers', () {
      final stale = BatteryViewData.fromJson(
        fixture('battery_view_stale.json'),
      );
      final a = stale.inverters.first;
      expect(stale.status, BatteryViewStatus.ok);
      expect(a.state, 'stale');
      expect(a.now, isNull);
      expect(a.isOld, isTrue);
      expect(a.outage.status, BlockStatus.empty);
      expect(a.history.status, BlockStatus.ok);

      final onGrid = BatteryViewData.fromJson(
        fixture('battery_view_on_grid.json'),
      );
      expect(onGrid.status, BatteryViewStatus.noBattery);
      expect(onGrid.message, contains('só gera energia ligada à rede'));
      expect(
        BatteryViewData.fromJson({'status': 'no_inverters'}).status,
        BatteryViewStatus.noBattery,
      );
      expect(
        BatteryViewData.fromJson({'status': 'unavailable'}).status,
        BatteryViewStatus.unavailable,
      );
      expect(
        BatteryViewData.fromJson(null).status,
        BatteryViewStatus.unavailable,
      );
    });

    test('a block the server is still building is "loading"', () {
      final data = BatteryViewData.fromJson(
        fixture('battery_view_loading.json'),
      );
      expect(data.loading, isTrue);
      final a = data.inverters.first;
      expect(a.history.status, BlockStatus.loading);
      expect(a.outage.status, BlockStatus.loading);
      expect(a.outages.status, BlockStatus.loading);
      expect(a.night.status, BlockStatus.loading);
      // A missing block reads the same way.
      expect(
        BatteryInverter.fromJson({'inverter_id': 3}).night.status,
        BlockStatus.loading,
      );
    });

    test('axis ticks and the clock follow the plant, not the phone', () {
      // 2026-11-27 12:10 -03:00 .. +24 h, every 6 hours.
      final ticks = axisTicks(1795792200, 1795878600, 5, -180);
      expect(ticks.map((t) => t.hour), [18, 0, 6, 12]);
      expect(dayClockText(1795792200, 1795792200, -180), '12:10');
      expect(dayClockText(1795792200 - 86400, 1795792200, -180), 'ontem 12:10');
      expect(
        dayClockText(1795792200 + 86400, 1795792200, -180),
        'amanhã 12:10',
      );
      expect(valueAt([(0, 100.0), (100, 0.0)], 25), 75);
      expect(valueAt([(0, 100.0), (100, 0.0)], 150), isNull);
    });
  });

  group('the screen', () {
    testWidgets('level now: meter, state in one sentence, energy and use', (
      tester,
    ) async {
      await _pump(tester, [fixture('battery_view_normal.json')]);

      expect(find.text('Atualizado às 12:10'), findsOneWidget);
      expect(find.text('Bateria agora'), findsOneWidget);
      expect(find.text('82%', findRichText: true), findsOneWidget);
      expect(_inNow('Carregando'), findsOneWidget);
      expect(find.text('A rede está carregando a bateria.'), findsOneWidget);
      expect(find.text('Energia utilizável'), findsOneWidget);
      expect(find.text('7,9 kWh', findRichText: true), findsOneWidget);
      expect(
        find.text(
          'de 10,2 kWh no total; ~7,1 kWh chegam à casa, já sem as perdas',
        ),
        findsOneWidget,
      );
      expect(find.text('Consumo da casa agora'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('battery-now')),
          matching: find.text('561 W', findRichText: true),
        ),
        findsOneWidget,
      );
      expect(
        find.text('Reserva de 5%: a bateria não é usada abaixo disso.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('if the grid falls now: the big number, until when, the bars', (
      tester,
    ) async {
      await _pump(tester, [fixture('battery_view_normal.json')]);

      expect(find.text('Se a rede cair agora'), findsOneWidget);
      expect(find.text('A bateria dura'), findsOneWidget);
      expect(find.text('12 h 24 min', findRichText: true), findsOneWidget);
      expect(find.text('até ~00:34 da madrugada'), findsOneWidget);
      expect(
        find.text(
          'no consumo de agora (561 W) · no normal destas horas: 10 h 50 min até ~23:00',
        ),
        findsOneWidget,
      );
      expect(find.text('Consumo da casa: agora × normal'), findsOneWidget);
      expect(find.text('Agora'), findsOneWidget);
      expect(find.text('561 W'), findsWidgets);
      expect(find.text('644 W'), findsOneWidget);
      expect(
        find.textContaining('Agora a casa gasta perto do normal desta hora.'),
        findsOneWidget,
      );
      expect(find.text('O que mais gasta a bateria'), findsOneWidget);
      expect(find.text('Chuveiro elétrico'), findsOneWidget);
      expect(find.text('20 min ≈ 1,0 kWh'), findsOneWidget);
      expect(find.textContaining('−11%', findRichText: true), findsOneWidget);
      expect(
        find.text(
          'Se você ligar as placas neste inversor, o sol já cobre o consumo agora.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('touching the projection says the level hour by hour', (
      tester,
    ) async {
      await _pump(tester, [fixture('battery_view_normal.json')]);
      await tester.ensureVisible(_outagePlot);
      await tester.pumpAndSettle();
      final box = find.byKey(const ValueKey('battery-outage-instant'));
      expect(
        find.descendant(
          of: box,
          matching: find.text('Veja o nível da bateria em cada hora'),
        ),
        findsOneWidget,
      );
      final rect = tester.getRect(_outagePlot);
      await tester.tapAt(Offset(rect.left + rect.width * 0.5, rect.center.dy));
      await tester.pump();
      expect(
        find.descendant(of: box, matching: find.textContaining('daqui a')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: box,
          matching: find.textContaining('Consumo de agora:'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: box,
          matching: find.textContaining('Consumo normal:'),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('the grid is out: since when, and the measured line', (
      tester,
    ) async {
      await _pump(tester, [fixture('battery_view_outage.json')]);

      expect(find.text('A rede está fora desde 14:22'), findsOneWidget);
      expect(
        find.text(
          'Veja até quando a bateria segura a casa se continuar assim.',
        ),
        findsOneWidget,
      );
      expect(find.text('A bateria segura a casa por mais'), findsOneWidget);
      expect(find.text('Alimentando a casa'), findsOneWidget);
      expect(
        find.text('Falta de energia: a casa está funcionando na bateria.'),
        findsOneWidget,
      );
      expect(find.text('Nível medido até agora'), findsOneWidget);
      expect(find.text('6 h 37 min', findRichText: true), findsOneWidget);
      expect(find.text('até ~04:07 da madrugada'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('each inverter has its own screen, never a sum', (
      tester,
    ) async {
      final chosen = <int>[];
      await _pump(tester, [
        fixture('battery_view_normal.json'),
      ], onInverterChanged: chosen.add);
      expect(find.text('Inversor A'), findsOneWidget);
      expect(find.text('Inversor B'), findsOneWidget);
      expect(_inNow('Carregando'), findsOneWidget);
      expect(find.text('Cheia e parada'), findsNothing);

      await tester.tap(find.text('Inversor B'));
      await tester.pumpAndSettle();
      expect(chosen, [2]);
      expect(find.text('Cheia e parada'), findsOneWidget);
      expect(find.text('100%', findRichText: true), findsOneWidget);
      expect(find.text('Mais de 36', findRichText: true), findsNothing);
      expect(find.textContaining('Mais de 36'), findsWidgets);
      expect(
        find.text(
          'Cadastre as placas deste inversor em Sistema para ver quando o sol ajuda.',
        ),
        findsOneWidget,
      );
      expect(_inNow('Carregando'), findsNothing);
      expect(find.textContaining('7,9'), findsNothing);
    });

    testWidgets('the inverter chosen by the screen is the one shown', (
      tester,
    ) async {
      await _pump(tester, [fixture('battery_view_normal.json')], inverterId: 2);
      expect(find.text('Cheia e parada'), findsOneWidget);
    });

    testWidgets('the last hours: range switch and the sentence of the server', (
      tester,
    ) async {
      await _pump(tester, [fixture('battery_view_normal.json')]);
      expect(find.text('Como a bateria se comportou'), findsOneWidget);
      expect(
        find.text(
          'Nas últimas 24 horas o nível da bateria foi de 14% a 100%. A casa usou a bateria por 12 h 25 min.',
        ),
        findsOneWidget,
      );
      expect(find.text('24 h'), findsOneWidget);
      expect(find.text('3 dias'), findsOneWidget);

      await tester.tap(find.text('7 dias'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Nos últimos 7 dias o nível da bateria foi de 14% a 100%. A casa usou a bateria por 12 h 25 min.',
        ),
        findsOneWidget,
      );

      // A finger on the chart: the level and what the house was doing.
      await tester.ensureVisible(_historyPlot);
      await tester.pumpAndSettle();
      final rect = tester.getRect(_historyPlot);
      await tester.tapAt(Offset(rect.left + rect.width * 0.97, rect.center.dy));
      await tester.pump();
      final box = find.byKey(const ValueKey('battery-history-instant'));
      expect(
        find.descendant(of: box, matching: find.textContaining('Bateria')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('outages of the month: strip, list and "Ver esse dia"', (
      tester,
    ) async {
      final opened = <(String, int)>[];
      await _pump(tester, [
        fixture('battery_view_normal.json'),
      ], onOpenDay: (date, id) => opened.add((date, id)));
      expect(find.text('Quedas de rede (30 dias)'), findsOneWidget);
      expect(
        find.textContaining(
          'Nos últimos 30 dias a rede caiu 4 vezes, 13 h 54 min no total.',
        ),
        findsOneWidget,
      );
      expect(find.text('ontem 14:22 – hoje 02:44'), findsOneWidget);
      expect(find.text('12 h 22 min'), findsWidgets);
      expect(find.text('de 100% a 14%'), findsOneWidget);
      expect(find.text('A bateria segurou a casa'), findsWidgets);

      // A day of the strip tells how long the grid was out.
      await tester.tap(find.byKey(const ValueKey('battery-day-2026-11-26')));
      await tester.pumpAndSettle();
      final info = find.byKey(const ValueKey('battery-day-info'));
      expect(info, findsOneWidget);
      expect(
        find.descendant(of: info, matching: find.textContaining('qui 26/11')),
        findsOneWidget,
      );
      await tester.tap(
        find.descendant(of: info, matching: find.text('Ver esse dia ›')),
      );
      await tester.pumpAndSettle();
      expect(opened, [('2026-11-26', 1)]);

      // A day without outage says so and offers nothing to open.
      await tester.tap(find.byKey(const ValueKey('battery-day-2026-11-20')));
      await tester.pumpAndSettle();
      expect(find.textContaining('a rede não caiu.'), findsOneWidget);
    });

    testWidgets('the period without sun: how long a full battery lasts', (
      tester,
    ) async {
      final api = await _pump(tester, [fixture('battery_view_normal.json')]);
      expect(find.text('Desde as 16h de ontem'), findsOneWidget);
      expect(
        find.text('Consumo da casa hora a hora, até as 10h'),
        findsOneWidget,
      );
      expect(find.text('14 h 34 min', findRichText: true), findsOneWidget);
      expect(
        find.text('é quanto uma bateria cheia teria durado'),
        findsOneWidget,
      );
      expect(find.text('Ela acabaria às 06:34.'), findsOneWidget);
      expect(find.text('10,8 kWh', findRichText: true), findsOneWidget);
      expect(find.text('média de 601 W'), findsOneWidget);
      expect(find.text('7,4 kWh', findRichText: true), findsOneWidget);
      expect(find.text('o resto veio da rede'), findsOneWidget);
      // Only the previous night can be asked for: there is no next one yet.
      expect(
        tester
            .widget<IconButton>(
              find.byKey(const ValueKey('battery-night-next')),
            )
            .onPressed,
        isNull,
      );
      expect(api.calls.single.night, isNull);
      expect(api.calls.single.start, 10);
      expect(api.calls.single.end, 16);

      // The server answers for the night asked.
      final earlier = fixture('battery_view_normal.json');
      for (final inv
          in (earlier['inverters'] as List).cast<Map<String, dynamic>>()) {
        (inv['night'] as Map<String, dynamic>)
          ..['title'] = 'Desde as 16h de 25/11'
          ..['next_date'] = '2026-11-26'
          ..['previous_date'] = '2026-11-24';
      }
      api.answers.add(earlier);
      await tester.tap(find.byKey(const ValueKey('battery-night-previous')));
      await tester.pumpAndSettle();
      expect(api.calls.last.night, '2026-11-25');
      expect(find.text('Desde as 16h de 25/11'), findsOneWidget);
      expect(
        tester
            .widget<IconButton>(
              find.byKey(const ValueKey('battery-night-next')),
            )
            .onPressed,
        isNotNull,
      );
    });

    testWidgets('"De onde vêm esses números" is folded and plain', (
      tester,
    ) async {
      await _pump(tester, [fixture('battery_view_normal.json')]);
      expect(
        find.text('2 baterias de 100 Ah, ao todo 10,2 kWh.'),
        findsNothing,
      );
      await tester.tap(find.text('De onde vêm esses números'));
      await tester.pumpAndSettle();
      expect(find.text('Bateria cadastrada'), findsOneWidget);
      expect(
        find.text('2 baterias de 100 Ah, ao todo 10,2 kWh.'),
        findsOneWidget,
      );
      expect(_allTexts(tester).where(_jargon.hasMatch), isEmpty);
    });

    testWidgets('no jargon in any state of the page', (tester) async {
      for (final name in [
        'battery_view_normal.json',
        'battery_view_outage.json',
        'battery_view_stale.json',
      ]) {
        await _pump(tester, [fixture(name)]);
        await tester.tap(find.text('De onde vêm esses números'));
        await tester.pumpAndSettle();
        expect(
          _allTexts(tester).where(_jargon.hasMatch),
          isEmpty,
          reason: name,
        );
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('no recent reading: says so, the history keeps working', (
      tester,
    ) async {
      await _pump(tester, [fixture('battery_view_stale.json')]);
      expect(find.textContaining('Última leitura às'), findsOneWidget);
      expect(find.text('Sem leitura de agora'), findsOneWidget);
      expect(
        find.textContaining('Sem leitura nova deste inversor desde as'),
        findsOneWidget,
      );
      expect(
        find.text(
          'Sem leitura nova do inversor, não dá para projetar a bateria.',
        ),
        findsOneWidget,
      );
      expect(find.text('Como a bateria se comportou'), findsOneWidget);
      expect(find.textContaining('Nas últimas 24 horas'), findsOneWidget);
      expect(_inNow('Carregando'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a plant with only an on-grid inverter: friendly message', (
      tester,
    ) async {
      await _pump(tester, [fixture('battery_view_on_grid.json')]);
      expect(
        find.text('Esta planta não tem bateria para mostrar'),
        findsOneWidget,
      );
      expect(
        find.textContaining('só gera energia ligada à rede'),
        findsOneWidget,
      );
      expect(find.text('Bateria agora'), findsNothing);
      expect(_allTexts(tester).where(_jargon.hasMatch), isEmpty);
    });

    testWidgets('no battery registered: the server message', (tester) async {
      await _pump(tester, [fixture('battery_view_no_battery.json')]);
      expect(
        find.text('Esta planta não tem bateria para mostrar'),
        findsOneWidget,
      );
      expect(
        find.textContaining('esta tela mostra o nível da bateria'),
        findsOneWidget,
      );
    });

    testWidgets('could not build the screen: message and retry', (
      tester,
    ) async {
      final api = await _pump(tester, [
        fixture('battery_view_unavailable.json'),
        fixture('battery_view_normal.json'),
      ]);
      expect(find.text('Não foi possível montar a bateria'), findsOneWidget);
      expect(find.textContaining('Tente de novo em instantes.'), findsWidgets);
      await tester.tap(find.text('Tentar novamente'));
      await tester.pumpAndSettle();
      expect(api.calls, hasLength(2));
      expect(find.text('Bateria agora'), findsOneWidget);
    });

    testWidgets('a server failure is a friendly message with retry', (
      tester,
    ) async {
      await _pump(tester, [500]);
      expect(find.text('Não foi possível carregar agora'), findsOneWidget);
      expect(find.text('Tentar novamente'), findsOneWidget);
      expect(_allTexts(tester).where(_jargon.hasMatch), isEmpty);
    });

    testWidgets('blocks still being built: waits, asks again, then shows', (
      tester,
    ) async {
      useNarrowPhone(tester, width: 700, height: 14000);
      addTearDown(tester.view.reset);
      final api = _FakeApi([
        fixture('battery_view_loading.json'),
        fixture('battery_view_normal.json'),
      ]);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [apiClientProvider.overrideWithValue(api)],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const Scaffold(
              body: SingleChildScrollView(
                child: BatteryView(
                  plantId: 1,
                  dayStartHour: 10,
                  dayEndHour: 16,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      // The level of now is there, the slow blocks wait.
      expect(find.text('Bateria agora'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsWidgets);
      expect(find.textContaining('Nas últimas 24 horas'), findsNothing);
      expect(api.calls, hasLength(1));

      await tester.pump(const Duration(milliseconds: 2600));
      await tester.pumpAndSettle();
      expect(api.calls, hasLength(2));
      expect(find.textContaining('Nas últimas 24 horas'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('reduced motion: the meter is already at its level', (
      tester,
    ) async {
      useNarrowPhone(tester, width: 700, height: 14000);
      addTearDown(tester.view.reset);
      final api = _FakeApi([fixture('battery_view_normal.json')]);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [apiClientProvider.overrideWithValue(api)],
          child: MaterialApp(
            theme: AppTheme.light(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: child!,
            ),
            home: const Scaffold(
              body: SingleChildScrollView(
                child: BatteryView(
                  plantId: 1,
                  dayStartHour: 10,
                  dayEndHour: 16,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('82%', findRichText: true), findsOneWidget);
    });

    testWidgets('the meter sweeps up to the level, then stays', (tester) async {
      await _pump(tester, [fixture('battery_view_normal.json')]);
      expect(find.text('82%', findRichText: true), findsOneWidget);
    });

    testWidgets('charts have equivalent sentences for screen readers', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, [fixture('battery_view_normal.json')]);
      expect(
        find.bySemanticsLabel(
          RegExp(r'Bateria com nível de 82%; reserva de 5%\. Carregando\.'),
        ),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(
          RegExp(
            r'Nível da bateria projetado\. No consumo de agora: acaba às 00:34\. No consumo normal: acaba às 23:00\.',
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(
          RegExp(r'Nível da bateria 24 horas\. Nas últimas 24 horas'),
        ),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(
          RegExp(
            r'Consumo da casa por hora desde as 16 horas\. Total 10,8 kWh\.',
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(RegExp(r'Duração: 12 h 22 min')),
        findsOneWidget,
      );
      handle.dispose();
    });

    testWidgets('dark theme renders without errors', (tester) async {
      await _pump(tester, [fixture('battery_view_outage.json')], dark: true);
      expect(find.text('A rede está fora desde 14:22'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
