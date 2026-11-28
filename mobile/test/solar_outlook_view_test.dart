import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/core/auth/auth_repository.dart';
import 'package:moebios_mobile/core/network/api_client.dart';
import 'package:moebios_mobile/core/providers.dart';
import 'package:moebios_mobile/core/theme/app_theme.dart';
import 'package:moebios_mobile/features/reports/outlook/solar_outlook_charts.dart';
import 'package:moebios_mobile/features/reports/outlook/solar_outlook_models.dart';
import 'package:moebios_mobile/features/reports/outlook/solar_outlook_view.dart';

import 'support.dart';

class _FakeApi extends ApiClient {
  _FakeApi(this.answer) : super(AuthRepository());

  final Object answer;
  int calls = 0;

  @override
  Future<JsonMap> solarOutlook(int plantId) async {
    calls++;
    if (answer is int) {
      throw DioException(
        requestOptions: RequestOptions(path: '/solar-outlook'),
        response: Response(
          requestOptions: RequestOptions(path: '/solar-outlook'),
          statusCode: answer as int,
        ),
      );
    }
    return answer as JsonMap;
  }
}

final _jargon = RegExp(
  r'SoC|BMS|bypass|\bPV\b|kWp|irradi|modo SUB|DioException|Exception|%\s*coberto',
  caseSensitive: false,
);

Future<_FakeApi> _pump(
  WidgetTester tester,
  Object answer, {
  bool dark = false,
  double width = 700,
}) async {
  useNarrowPhone(tester, width: width, height: 12000);
  addTearDown(tester.view.reset);
  final api = _FakeApi(answer);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [apiClientProvider.overrideWithValue(api)],
      child: MaterialApp(
        theme: dark ? AppTheme.dark() : AppTheme.light(),
        home: const Scaffold(
          body: SingleChildScrollView(
            padding: EdgeInsets.all(20),
            child: SolarOutlookView(plantId: 1),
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

Finder get _skyIcons => find.byWidgetPredicate((widget) => widget is SkyIcon);

void main() {
  setUpAll(initPtBr);

  testWidgets('strong sun: days, sky chips, panels, battery with the sun', (
    tester,
  ) async {
    await _pump(tester, fixture('solar_outlook_strong.json'));

    expect(find.text('Previsão de sol'), findsOneWidget);
    expect(find.text('Atualizada às 12:16'), findsOneWidget);
    // Sky chip comes from the server's label, never from the cloud percentage.
    expect(find.text('Sol forte'), findsWidgets);
    expect(find.text('Sol entre nuvens'), findsOneWidget);
    expect(find.text('Hoje'), findsWidgets);
    expect(find.text('Amanhã'), findsOneWidget);
    expect(find.text('Depois de amanhã'), findsOneWidget);
    expect(find.textContaining('94%', findRichText: true), findsWidgets);
    expect(find.text('Chance de chuva: 5%'), findsOneWidget);
    expect(find.text('Sol hora a hora · Hoje'), findsOneWidget);
    expect(
      find.textContaining('nasce 04:59'),
      findsNothing,
    ); // painted, not text
    // Panels: connected inverter says so, sun covers the 2 days.
    expect(find.text('Painéis do Inversor A'), findsOneWidget);
    expect(
      find.text('Os painéis estão alimentando este inversor agora.'),
      findsOneWidget,
    );
    expect(find.text('Se a rede cair agora'), findsOneWidget);
    expect(find.text('aguenta os 2 dias'), findsOneWidget);
    expect(find.text('Não precisa'), findsWidgets);
    expect(find.text('GERADOR EXTERNO'), findsOneWidget);
    expect(
      find.textContaining('Se um dia precisar: um gerador'),
      findsOneWidget,
    );
    expect(find.textContaining('Faltariam'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('overcast sky and low energy: warnings, deficit, generator', (
    tester,
  ) async {
    await _pump(tester, fixture('solar_outlook_overcast.json'));

    expect(find.text('Muito nublado'), findsWidgets);
    expect(find.text('Nublado'), findsOneWidget);
    expect(find.textContaining('22%', findRichText: true), findsWidgets);
    expect(find.textContaining('Céu fechado: chega pouco sol'), findsWidgets);
    // Panels: about 5 kWh today, a fraction of what the house uses.
    expect(find.textContaining('4,7', findRichText: true), findsWidgets);
    expect(find.textContaining('Isso cobre cerca de'), findsOneWidget);
    expect(
      find.textContaining('Baixando o consumo para cerca de 480 W'),
      findsOneWidget,
    );
    expect(find.text('Dá para economizar'), findsOneWidget);
    expect(
      find.textContaining('Faltariam cerca de 6,4 kWh nas próximas 24 h'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Já contando com o sol previsto'),
      findsOneWidget,
    );
    // Generator is "Recomendado" and the server text is shown.
    expect(find.text('Recomendado'), findsWidgets);
    expect(
      find.textContaining('Recomendado ter um gerador: se a rede cair'),
      findsOneWidget,
    );
    // Plant advice that repeats the inverter's own is not shown twice.
    expect(
      find.textContaining('Hoje o céu está fechado: só chegam'),
      findsNothing,
    );
    expect(find.text('Avisos'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('generator advice of the real response and the 48 h answer', (
    tester,
  ) async {
    await _pump(tester, fixture('solar_outlook_generator.json'));

    expect(find.text('Sol entre nuvens finas'), findsWidgets);
    expect(find.text('Chuvoso'), findsNWidgets(2));
    expect(find.text('Vale deixar preparado'), findsWidgets);
    expect(
      find.textContaining('Vale deixar um gerador preparado: se a rede'),
      findsOneWidget,
    );
    // Power is highlighted on its own; the sentence is not repeated.
    expect(find.textContaining('1.500 W', findRichText: true), findsWidgets);
    expect(
      find.textContaining('atende o consumo normal da casa'),
      findsNothing,
    );
    // Battery alone and with the sun, from the server's numbers.
    expect(find.text('cerca de 11 h'), findsOneWidget);
    expect(find.text('até 21:42 de amanhã'), findsOneWidget);
    expect(find.text('cerca de 1 dia e 9 h'), findsOneWidget);
    expect(
      find.text('Painéis ainda não ligados a este inversor'),
      findsOneWidget,
    );
    expect(find.textContaining('passa para ele pela chave'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('choosing a day and an inverter changes what is shown', (
    tester,
  ) async {
    await _pump(tester, fixture('solar_outlook_generator.json'));
    expect(find.text('Sol hora a hora · Hoje'), findsOneWidget);
    expect(find.text('Painéis do Inversor A'), findsOneWidget);
    expect(
      find.textContaining('Os painéis devem gerar cerca de'),
      findsOneWidget,
    );
    expect(find.textContaining(' hoje', findRichText: true), findsWidgets);

    await tester.tap(find.byKey(const ValueKey('outlook-day-2026-11-28')));
    await tester.pumpAndSettle();
    expect(find.text('Sol hora a hora · Amanhã'), findsOneWidget);
    expect(find.textContaining(' amanhã', findRichText: true), findsWidgets);

    await tester.tap(find.text('Inversor B'));
    await tester.pumpAndSettle();
    expect(find.text('Painéis do Inversor B'), findsOneWidget);
    expect(find.text('Não precisa'), findsWidgets);
    expect(find.text('aguenta os 2 dias'), findsOneWidget);
  });

  testWidgets('touching the sun curve shows the hour and the strength', (
    tester,
  ) async {
    await _pump(tester, fixture('solar_outlook_strong.json'));
    final curve = find.byWidgetPredicate(
      (widget) => widget is CustomPaint && widget.painter is HourlyCurvePainter,
    );
    await tester.ensureVisible(curve.first);
    await tester.pumpAndSettle();
    final rect = tester.getRect(curve.first);
    await tester.tapAt(Offset(rect.left + rect.width * 0.52, rect.center.dy));
    await tester.pump();
    final box = find.byKey(const ValueKey('outlook-instant')).first;
    expect(
      find.descendant(of: box, matching: find.text('12:00')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: box, matching: find.text('Sol forte')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the sky field is optional: without it there is no sky chip', (
    tester,
  ) async {
    final data = fixture('solar_outlook_strong.json');
    for (final day in (data['days'] as List).cast<Map<String, dynamic>>()) {
      day.remove('sky');
    }
    (data['now'] as Map<String, dynamic>).remove('sky');
    await _pump(tester, data);

    expect(find.text('Sol entre nuvens'), findsNothing);
    expect(find.textContaining('Céu aberto'), findsNothing);
    expect(find.text('Próximos dias'), findsOneWidget);
    // The icon still comes from the old condition field.
    expect(_skyIcons, findsWidgets);
    expect(find.text('Chance de chuva: 5%'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an unknown sky code gets a neutral icon, not an error', (
    tester,
  ) async {
    final data = fixture('solar_outlook_strong.json');
    final day = (data['days'] as List).first as Map<String, dynamic>;
    (day['sky'] as Map<String, dynamic>)['code'] = 'hail';
    await _pump(tester, data);

    expect(skyKindOf('hail'), SkyKind.neutral);
    expect(skyKindOf(null), SkyKind.neutral);
    expect(find.text('Sol forte'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('night: no sun strength, says when the sun comes back', (
    tester,
  ) async {
    final data = fixture('solar_outlook_strong.json');
    final now = data['now'] as Map<String, dynamic>;
    now['is_day'] = false;
    now['sky'] = {'code': 'night', 'label': 'Noite', 'text': 'Noite.'};
    data['generated_at'] = '2026-11-27T21:30:00-03:00';
    await _pump(tester, data);

    expect(find.text('Noite'), findsOneWidget);
    expect(find.textContaining('O sol nasce amanhã às 04:59'), findsOneWidget);
  });

  testWidgets('night in an answer without the sky says "É noite"', (
    tester,
  ) async {
    final data = fixture('solar_outlook_strong.json');
    final now = data['now'] as Map<String, dynamic>;
    now['is_day'] = false;
    now['label'] = 'Noite';
    now.remove('sky');
    data['generated_at'] = '2026-11-27T21:30:00-03:00';
    await _pump(tester, data);

    expect(find.text('É noite'), findsOneWidget);
    expect(find.textContaining('O sol nasce amanhã às 04:59'), findsOneWidget);
  });

  testWidgets('no location registered: says where to register it', (
    tester,
  ) async {
    await _pump(tester, fixture('solar_outlook_no_location.json'));

    expect(find.text('Falta o local da planta'), findsOneWidget);
    expect(
      find.textContaining('Informe a cidade ou o local da planta em Sistema'),
      findsOneWidget,
    );
    expect(find.text('Abrir Sistema'), findsOneWidget);
    // Without a router (as in this test) the button does nothing.
    await tester.tap(find.text('Abrir Sistema'));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(_allTexts(tester).where(_jargon.hasMatch), isEmpty);
  });

  testWidgets('forecast unavailable: friendly message and retry', (
    tester,
  ) async {
    final api = await _pump(tester, fixture('solar_outlook_unavailable.json'));

    expect(find.text('Previsão indisponível agora'), findsOneWidget);
    await tester.tap(find.text('Tentar novamente'));
    await tester.pumpAndSettle();
    expect(api.calls, 2);
  });

  testWidgets('an old forecast is shown with its time and the warning', (
    tester,
  ) async {
    final data = fixture('solar_outlook_strong.json');
    data['stale'] = true;
    data['message'] =
        'A previsão do tempo está desatualizada (última atualização às 09:40): '
        'não foi possível buscar a mais recente agora. Mostrando a última recebida.';
    (data['source'] as Map<String, dynamic>)['updated_at'] =
        '2026-11-27T09:40:20-03:00';
    await _pump(tester, data);

    expect(find.text('previsão de 09:40, desatualizada'), findsOneWidget);
    expect(find.textContaining('Mostrando a última recebida'), findsOneWidget);
    expect(find.text('Atualizada às 09:40'), findsNothing);
    expect(find.text('Próximos dias'), findsOneWidget);
  });

  testWidgets('a server failure is a friendly message with retry', (
    tester,
  ) async {
    await _pump(tester, 500);
    expect(find.text('Não foi possível carregar agora'), findsOneWidget);
    expect(find.text('Tentar novamente'), findsOneWidget);
  });

  testWidgets('plain language everywhere, even in the folded notes', (
    tester,
  ) async {
    for (final name in [
      'solar_outlook_strong.json',
      'solar_outlook_overcast.json',
      'solar_outlook_generator.json',
    ]) {
      await _pump(tester, fixture(name));
      await tester.tap(find.text('De onde vêm esses números'));
      await tester.pumpAndSettle();
      final texts = _allTexts(tester);
      expect(texts.where(_jargon.hasMatch), isEmpty, reason: name);
      expect(texts.any((t) => t.contains('Fonte: Open-Meteo')), isTrue);
      expect(texts.any((t) => t.contains('Quanto confiar')), isTrue);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('jargon in server text is cleaned up', (tester) async {
    expect(
      plainOutlookText('Ligue o bypass. A irradiância (bypass) cai.'),
      'Ligue a ligação dos painéis no inversor. A força do sol cai.',
    );
  });

  testWidgets('charts have equivalent sentences for screen readers', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, fixture('solar_outlook_generator.json'));

    expect(
      find.bySemanticsLabel(RegExp(r'Força do sol hora a hora, Hoje\.')),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(
        RegExp(
          r'Geração esperada dos painéis de Inversor A, hora a hora, hoje',
        ),
      ),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(
        RegExp(
          r'Só com a bateria: cerca de 11 h.*Com o sol previsto: até 21:42',
        ),
      ),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(
        RegExp(r'Hoje, Sol entre nuvens finas: 67% de um dia'),
      ),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('dark theme renders without errors', (tester) async {
    await _pump(tester, fixture('solar_outlook_overcast.json'), dark: true);
    expect(find.text('Recomendado'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
