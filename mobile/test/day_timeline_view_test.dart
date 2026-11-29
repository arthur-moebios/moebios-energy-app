import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/core/auth/auth_repository.dart';
import 'package:moebios_mobile/core/network/api_client.dart';
import 'package:moebios_mobile/core/providers.dart';
import 'package:moebios_mobile/core/theme/app_theme.dart';
import 'package:moebios_mobile/features/reports/common/inverter_picker.dart';
import 'package:moebios_mobile/features/reports/day/day_timeline_charts.dart';
import 'package:moebios_mobile/features/reports/day/day_timeline_view.dart';

import 'support.dart';

/// Answers `dayTimeline` from fixtures, by date; a [DioException] value is
/// thrown with that status.
class _FakeApi extends ApiClient {
  _FakeApi(this.byDate) : super(AuthRepository());

  final Map<String?, Object> byDate;
  final calls = <String?>[];

  @override
  Future<JsonMap> dayTimeline(
    int plantId, {
    String? date,
    int? inverterId,
  }) async {
    calls.add(date);
    final answer = byDate[date];
    if (answer is int) {
      throw DioException(
        requestOptions: RequestOptions(path: '/day-timeline'),
        response: Response(
          requestOptions: RequestOptions(path: '/day-timeline'),
          statusCode: answer,
        ),
      );
    }
    if (answer is _Failure) {
      throw DioException(
        requestOptions: RequestOptions(path: '/day-timeline'),
        response: Response(
          requestOptions: RequestOptions(path: '/day-timeline'),
          statusCode: answer.status,
          data: answer.body,
        ),
      );
    }
    return answer! as JsonMap;
  }
}

class _Failure {
  const _Failure(this.status, this.body);

  final int status;
  final Map<String, dynamic> body;
}

final _jargon = RegExp(
  r'SoC|BMS|bypass|\bPV\b|kWp|irradi|modo SUB|DioException|Exception',
  caseSensitive: false,
);

Future<_FakeApi> _pump(
  WidgetTester tester,
  Map<String?, Object> answers, {
  String? initialDate,
  bool dark = false,
  double width = 700,
}) async {
  useNarrowPhone(tester, width: width, height: 9000);
  addTearDown(tester.view.reset);
  final api = _FakeApi(answers);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [apiClientProvider.overrideWithValue(api)],
      child: MaterialApp(
        theme: dark ? AppTheme.dark() : AppTheme.light(),
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: DayTimelineView(plantId: 1, initialDate: initialDate),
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

Finder get _curve => find.byWidgetPredicate(
  (widget) => widget is CustomPaint && widget.painter is DayCurvePainter,
);

void main() {
  setUpAll(initPtBr);

  Map<String?, Object> week() => {
    null: fixture('day_timeline_today.json'),
    '2026-11-26': fixture('day_timeline_outage.json'),
    '2026-11-25': fixture('day_timeline_normal.json'),
  };

  testWidgets('today: summary, outage alert, who fed the house, sources', (
    tester,
  ) async {
    await _pump(tester, week());

    expect(find.text('Hoje, sex 27/11'), findsOneWidget);
    expect(find.text('em andamento'), findsOneWidget);
    expect(find.text('Atualizado às 12:16'), findsOneWidget);
    // The server's own sentence, not recomputed.
    expect(
      find.textContaining('Hoje a rede faltou das 00:00 às 02:45.'),
      findsOneWidget,
    );
    expect(find.text('Rede faltou por 2 h 45 min'), findsOneWidget);
    expect(find.text('Faltou de 00:00–02:45.'), findsOneWidget);
    for (final title in [
      'Quem alimentou a casa',
      'Consumo, sol e bateria',
      'De onde veio a energia',
      'O que aconteceu',
      'Hora a hora',
      'De onde vêm esses números',
    ]) {
      expect(find.text(title), findsOneWidget, reason: title);
    }
    // Default moment of a running day is "now".
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('day-instant')),
        matching: find.text('agora'),
      ),
      findsOneWidget,
    );
    // The two stretches the server listed.
    expect(find.text('00:00–02:45'), findsOneWidget);
    expect(
      find.textContaining('A casa ficou na bateria por 2 h 45 min'),
      findsOneWidget,
    );
    expect(find.text('2 h 45 min na bateria'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the timeline comes right after the summary sentence; the '
      'alert and the number cards are below it', (tester) async {
    await _pump(tester, week());

    double top(Finder finder) {
      expect(finder, findsWidgets);
      return tester.getTopLeft(finder.first).dy;
    }

    final picker = top(find.byType(InverterPicker));
    final headline = top(find.byKey(const ValueKey('day-headline')));
    final tracks = top(find.text('Quem alimentou a casa'));
    final alert = top(find.text('Rede faltou por 2 h 45 min'));
    final numbers = top(find.text('Consumo da casa'));
    final curve = top(find.text('Consumo, sol e bateria'));
    final origin = top(find.text('De onde veio a energia'));

    expect(picker, lessThan(headline));
    expect(headline, lessThan(tracks));
    expect(tracks, lessThan(alert));
    expect(alert, lessThan(numbers));
    expect(numbers, lessThan(curve));
    expect(curve, lessThan(origin));
    expect(tester.takeException(), isNull);
  });

  testWidgets('without an outage the number cards still come after the '
      'timeline', (tester) async {
    await _pump(tester, week(), initialDate: '2026-11-25');

    final tracks = tester.getTopLeft(find.text('Quem alimentou a casa')).dy;
    final numbers = tester.getTopLeft(find.text('Consumo da casa').first).dy;
    final battery = tester
        .getTopLeft(find.textContaining('Bateria: ').first)
        .dy;
    expect(tracks, lessThan(numbers));
    expect(
      numbers,
      lessThan(battery),
      reason: 'the battery note stays by them',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a day with a grid outage: 14:22 to midnight, kWh by source', (
    tester,
  ) async {
    await _pump(tester, week(), initialDate: '2026-11-26');

    expect(find.text('Ontem, qui 26/11'), findsOneWidget);
    expect(find.text('em andamento'), findsNothing);
    expect(find.text('Voltar para hoje'), findsOneWidget);
    expect(find.text('Rede faltou por 9 h 40 min'), findsOneWidget);
    expect(find.textContaining('Faltou de 14:22–24:00.'), findsOneWidget);
    // Two minutes more than the listed stretch is not worth a sentence.
    expect(find.textContaining('quedas rápidas'), findsNothing);
    expect(find.text('14:22–24:00'), findsOneWidget);
    expect(find.text('9 h 38 min na bateria'), findsOneWidget);
    expect(find.text('14 h 22 min na rede'), findsOneWidget);
    // Where the energy came from: grid 7,6 kWh (54%), battery 6,5 (46%).
    expect(find.text('7,6 kWh'), findsOneWidget);
    expect(find.text('6,5 kWh'), findsOneWidget);
    expect(find.text('54%'), findsOneWidget);
    expect(find.text('46%'), findsOneWidget);
    expect(find.text('6,9 kWh saíram da bateria'), findsOneWidget);
    expect(find.text('Pico de 1.711 W às 20:50'), findsOneWidget);
    expect(find.text('sem geração'), findsOneWidget);
    expect(
      find.textContaining('começou em 100%, chegou a 30% às 23:59'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a normal day has no alert and says the battery was not used', (
    tester,
  ) async {
    await _pump(tester, week(), initialDate: '2026-11-25');

    expect(find.textContaining('Rede faltou por'), findsNothing);
    expect(find.text('A casa não usou a bateria'), findsOneWidget);
    expect(
      find.textContaining('a casa ficou na rede e não precisou da bateria'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a sunny day shows the sun generation', (tester) async {
    await _pump(tester, {null: fixture('day_timeline_sunny.json')});

    expect(find.text('sem geração'), findsNothing);
    expect(find.textContaining('O sol gerou'), findsWidgets);
    expect(find.text('Sol'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('arrows change the day and "Voltar para hoje" returns', (
    tester,
  ) async {
    final api = await _pump(tester, week());
    expect(api.calls, [null]);

    await tester.tap(find.byKey(const ValueKey('day-previous')));
    await tester.pumpAndSettle();
    expect(api.calls, [null, '2026-11-26']);
    expect(find.text('Ontem, qui 26/11'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('day-previous')));
    await tester.pumpAndSettle();
    expect(api.calls.last, '2026-11-25');
    expect(find.text('qua 25/11'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('day-today')));
    await tester.pumpAndSettle();
    expect(find.text('Hoje, sex 27/11'), findsOneWidget);
    expect(find.text('Voltar para hoje'), findsNothing);
    // The running day has no "next" day.
    expect(
      tester
          .widget<IconButton>(find.byKey(const ValueKey('day-next')))
          .onPressed,
      isNull,
    );
  });

  testWidgets('"Atualizado às" asks the server again', (tester) async {
    final api = await _pump(tester, week());
    expect(api.calls, [null]);

    await tester.tap(find.byKey(const ValueKey('day-refresh')));
    await tester.pumpAndSettle();
    expect(api.calls, [null, null]);
    expect(find.text('Hoje, sex 27/11'), findsOneWidget);
  });

  testWidgets('each inverter has its own day, never a sum', (tester) async {
    await _pump(tester, week(), initialDate: '2026-11-26');
    expect(find.text('Inversor A'), findsOneWidget);
    expect(find.text('Inversor B'), findsOneWidget);
    expect(find.textContaining('A casa gastou 14,1 kWh.'), findsOneWidget);
    expect(find.text('14,1 kWh', findRichText: true), findsOneWidget);

    await tester.tap(find.text('Inversor B'));
    await tester.pumpAndSettle();
    expect(find.textContaining('A casa gastou 10,4 kWh.'), findsOneWidget);
    expect(find.textContaining('14,1 kWh'), findsNothing);
    expect(find.text('Pico de 3.049 W às 16:00'), findsOneWidget);
  });

  testWidgets('touching the curve shows the hour and the values', (
    tester,
  ) async {
    await _pump(tester, week(), initialDate: '2026-11-26');
    await tester.ensureVisible(_curve);
    await tester.pumpAndSettle();

    // Middle of the plot = the bucket of 12:00.
    await tester.tapAt(tester.getCenter(_curve));
    await tester.pump();
    final box = find.byKey(const ValueKey('day-instant'));
    expect(
      find.descendant(of: box, matching: find.text('12:00')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: box, matching: find.textContaining('Consumo')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: box, matching: find.text('Casa na rede')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: box, matching: find.text('Rede presente')),
      findsOneWidget,
    );

    // Dragging to the evening: on the battery, grid absent.
    final rect = tester.getRect(_curve);
    final gesture = await tester.startGesture(rect.center);
    await gesture.moveTo(Offset(rect.left + rect.width * 0.85, rect.center.dy));
    await tester.pump();
    await gesture.up();
    await tester.pump();
    expect(
      find.descendant(of: box, matching: find.text('Casa na bateria')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: box, matching: find.text('Rede ausente')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('no battery registered: the server message, no red screen', (
    tester,
  ) async {
    await _pump(tester, {
      null: _Failure(404, fixture('day_timeline_no_battery.json')),
    });

    expect(find.text('Ainda não dá para mostrar o seu dia'), findsOneWidget);
    expect(
      find.textContaining('Cadastre o banco de baterias do inversor'),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.cloud_off_outlined), findsNothing);
    // Nothing to navigate to: no arrows.
    expect(find.byKey(const ValueKey('day-previous')), findsNothing);
    expect(find.byKey(const ValueKey('day-next')), findsNothing);
    expect(_allTexts(tester).where(_jargon.hasMatch), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a day without readings offers the neighbouring day', (
    tester,
  ) async {
    final api = await _pump(tester, {
      null: _Failure(404, fixture('day_timeline_empty.json')),
      '2026-11-24': fixture('day_timeline_sunny.json'),
    });

    expect(find.text('Sem dados neste dia'), findsOneWidget);
    expect(find.textContaining('Não há leituras neste dia'), findsOneWidget);
    expect(find.textContaining('Use as setas'), findsOneWidget);
    expect(
      tester
          .widget<IconButton>(find.byKey(const ValueKey('day-next')))
          .onPressed,
      isNull,
    );

    await tester.tap(find.byKey(const ValueKey('day-previous')));
    await tester.pumpAndSettle();
    expect(api.calls.last, '2026-11-24');
    expect(find.text('ter 24/11'), findsOneWidget);
  });

  testWidgets('an inverter without readings says so, the other still shows', (
    tester,
  ) async {
    final data = fixture('day_timeline_outage.json');
    final first = (data['inverters'] as List).first as Map<String, dynamic>;
    first
      ..['has_data'] = false
      ..['message'] = 'Sem leituras neste dia'
      ..['series'] = null
      ..['totals'] = null
      ..['segments'] = <Object?>[]
      ..['grid_outages'] = <Object?>[]
      ..['hours'] = <Object?>[];
    await _pump(tester, {null: data});

    // Opens on the inverter that has data.
    expect(find.textContaining('A casa gastou 10,4 kWh.'), findsOneWidget);
    await tester.tap(find.text('Inversor A'));
    await tester.pumpAndSettle();
    expect(find.text('Sem leituras neste dia'), findsOneWidget);
    expect(
      find.textContaining('Este inversor não enviou leituras'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a server failure is a friendly message with retry', (
    tester,
  ) async {
    await _pump(tester, {null: 500});
    expect(find.text('Não foi possível carregar agora'), findsOneWidget);
    expect(find.text('Tentar novamente'), findsOneWidget);
    expect(_allTexts(tester).where(_jargon.hasMatch), isEmpty);
  });

  testWidgets('plain language: no technical words anywhere in the page', (
    tester,
  ) async {
    await _pump(tester, week(), initialDate: '2026-11-26');
    await tester.tap(find.text('Hora a hora'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('De onde vêm esses números'));
    await tester.pumpAndSettle();

    final texts = _allTexts(tester);
    expect(texts.where(_jargon.hasMatch), isEmpty);
    expect(find.text('Consumo\n(kWh)'), findsOneWidget);
    expect(
      find.text(
        'Cada ponto é uma média de 15 minutos das leituras do '
        'inversor. Quando o equipamento não enviou leitura, o espaço fica em '
        'branco: não é tratado como consumo zero.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('charts have an equivalent sentence for screen readers', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, week(), initialDate: '2026-11-26');

    expect(
      find.bySemanticsLabel(
        RegExp(
          r'Quem alimentou a casa ao longo do dia: rede 00:00–14:22; '
          r'bateria 14:22–24:00\. Rede elétrica: faltou 14:22–24:00\.',
        ),
      ),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(
        RegExp(r'Curva do dia: o consumo da casa chegou a'),
      ),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(
        RegExp(r'De onde veio a energia: Rede 7,6 kWh, 54%'),
      ),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('dark theme renders without errors', (tester) async {
    await _pump(tester, week(), initialDate: '2026-11-26', dark: true);
    expect(find.text('Rede faltou por 9 h 40 min'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
