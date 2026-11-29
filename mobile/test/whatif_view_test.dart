import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/core/network/api_client.dart';
import 'package:moebios_mobile/core/providers.dart';
import 'package:moebios_mobile/core/theme/app_theme.dart';
import 'package:moebios_mobile/features/reports/day/day_style.dart';
import 'package:moebios_mobile/features/reports/reports_screen.dart';
import 'package:moebios_mobile/features/reports/simulations/whatif_card.dart';
import 'package:moebios_mobile/features/reports/simulations/whatif_controller.dart';
import 'package:moebios_mobile/features/reports/simulations/whatif_models.dart';

import 'day_timeline_overrides.dart';
import 'support.dart';

/// "Simular um dia" on the screen: what it says, what each control asks of the
/// server, each state (loading, "Calculando", errors, no data, no battery, the
/// whole plant), what is not repeated when both runs are the same day, the 48 h
/// window, the reading of a touched moment, plain words, and no overflow.

/// Words the owner does not want on a screen made for people who are not
/// technicians.
final _jargon = RegExp(
  r'\bSoC\b|\bBMS\b|bypass|\bDC\b|\bAC\b|\bCC\b|\bCA\b|\bkWp\b|\bPV\b|\bFV\b|\bWp\b|irradi|\bDoD\b|ciclo|\bstring\b|MPPT|topologia|barramento|paralelo',
  caseSensitive: false,
);

/// The fixture a request is answered with.
String _fixtureFor(Map<String, String> q) {
  if (q['outage_hours'] == '30') {
    return q.containsKey('consumption_percent')
        ? 'whatif_long_outage.json'
        : 'whatif_long_same.json';
  }
  if (q.containsKey('extra_batteries') &&
      q.containsKey('consumption_percent')) {
    return 'whatif_less.json';
  }
  if (q.length == 3 && q['outage_start_hour'] == '18') {
    return 'whatif_outage.json';
  }
  if (q.length == 1) {
    return 'whatif_default.json';
  }
  return 'whatif_changes.json';
}

DioException _http(int status, {Object? body, Map<String, String>? headers}) {
  final options = RequestOptions(path: '/what-if');
  return DioException(
    requestOptions: options,
    type: DioExceptionType.badResponse,
    response: Response(
      requestOptions: options,
      statusCode: status,
      data: body,
      headers: Headers.fromMap({
        for (final entry in (headers ?? const <String, String>{}).entries)
          entry.key: [entry.value],
      }),
    ),
  );
}

class _Server {
  /// What each request asked, as "name=value&…".
  final asked = <String>[];

  /// Answers with a fixture (by what was asked) unless [error] or [hold].
  Map<String, dynamic> Function(Map<String, String> query)? answer;
  Object? error;
  bool hold = false;
  final waiting = <Completer<JsonMap>>[];

  Future<JsonMap> call(int plantId, Map<String, String> query, CancelToken _) {
    asked.add(query.entries.map((e) => '${e.key}=${e.value}').join('&'));
    if (hold) {
      final completer = Completer<JsonMap>();
      waiting.add(completer);
      return completer.future;
    }
    if (error != null) {
      return Future.error(error!);
    }
    return Future.value(answer?.call(query) ?? fixture(_fixtureFor(query)));
  }
}

Future<_Server> _pump(
  WidgetTester tester, {
  int? inverterId = 1,
  double width = 390,
  double scale = 1.0,
  bool dark = false,
  _Server? server,
}) async {
  final api = server ?? _Server();
  tester.view.physicalSize = Size(width * 2, 20000);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [whatIfFetcherProvider.overrideWithValue(api.call)],
      child: MaterialApp(
        theme: dark ? AppTheme.dark() : AppTheme.light(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: WhatIfCard(plantId: 1, inverterId: inverterId),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
  return api;
}

/// Lets the debounce go by and the answer arrive.
Future<void> _settle(WidgetTester tester) async {
  await tester.pump(whatIfDebounce);
  await tester.pump();
  await tester.pump();
}

/// Drops the screen, so a request still out leaves no timer behind.
Future<void> _leave(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
}

WhatIfController _controller(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(WhatIfCard)))
        .read(whatIfProvider(1).notifier);

WhatIfState _state(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(WhatIfCard)))
        .read(whatIfProvider(1));

/// Every piece of text on the screen, in one string.
String _allText(WidgetTester tester) => [
  for (final widget in tester.widgetList<Text>(find.byType(Text)))
    widget.data ?? widget.textSpan?.toPlainText() ?? '',
].join('\n');

Finder _key(String key) => find.byKey(ValueKey(key));

/// What to type in, inside a stepper.
Finder _input(String key) =>
    find.descendant(of: _key(key), matching: find.byType(TextField));

/// The field inside a stepper.
TextField _field(WidgetTester tester, String key) => tester.widget<TextField>(
  find.descendant(of: _key(key), matching: find.byType(TextField)),
);

Future<void> _open(WidgetTester tester, String key) async {
  await tester.ensureVisible(_key(key));
  await tester.tap(_key(key));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(initPtBr);

  group('the card', () {
    testWidgets('title, lead, subtitle and the headline of the server', (
      tester,
    ) async {
      final server = await _pump(tester);
      expect(find.text('Simular um dia'), findsOneWidget);
      expect(
        find.text(
          'Escolha o que mudar e veja o dia inteiro. É só uma simulação: nada é alterado no equipamento nem no cadastro.',
        ),
        findsOneWidget,
      );
      expect(
        tester.widget<Text>(_key('whatif-subtitle')).data,
        'Inversor A · dia simulado: amanhã (dom, 29/11)',
      );
      expect(
        tester.widget<Text>(_key('whatif-headline')).data,
        fixture('whatif_default.json')['summary_text'],
      );
      // The first request goes out on its own, with the inverter and nothing
      // else.
      expect(server.asked, ['inverter_id=1']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the five shortcuts and "Voltar ao padrão"', (tester) async {
      await _pump(tester);
      for (final label in [
        'Rede cai às 18h por 6 h',
        'Mais 1 bateria',
        'Mais 4 placas',
        'Gastar 20% menos',
        'Gastar 20% mais',
      ]) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      expect(find.text('Voltar ao padrão'), findsNothing);
      await tester.tap(find.text('Mais 1 bateria'));
      await tester.pump();
      expect(find.text('Voltar ao padrão'), findsOneWidget);
      await tester.tap(find.text('Voltar ao padrão'));
      await tester.pump();
      expect(find.text('Voltar ao padrão'), findsNothing);
      expect(_state(tester).params.isDefault, isTrue);
      await _settle(tester);
    });

    testWidgets('a shortcut is on while it is chosen, and asks 600 ms later', (
      tester,
    ) async {
      final server = await _pump(tester);
      SemanticsHandle? handle = tester.ensureSemantics();
      await tester.tap(find.text('Rede cai às 18h por 6 h'));
      await tester.pump(const Duration(milliseconds: 599));
      expect(server.asked, hasLength(1));
      expect(
        tester.getSemantics(_key('whatif-preset-outage')),
        matchesSemantics(
          label: 'Rede cai às 18h por 6 h',
          isButton: true,
          hasEnabledState: true,
          isEnabled: true,
          hasSelectedState: true,
          isSelected: true,
          hasTapAction: true,
        ),
      );
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pump();
      expect(server.asked, hasLength(2));
      expect(
        server.asked.last,
        'inverter_id=1&outage_hours=6&outage_start_hour=18',
      );
      // Pressing it again turns it off, and the answer of the default is the
      // one that was kept: nothing more is asked.
      await tester.tap(find.text('Rede cai às 18h por 6 h'));
      await _settle(tester);
      expect(server.asked, hasLength(2));
      handle.dispose();
      handle = null;
    });

    testWidgets('shortcuts and steppers that do not fit the limits are off', (
      tester,
    ) async {
      final server = _Server()
        ..answer = (q) {
          final json = fixture('whatif_default.json');
          final options = json['options'] as Map<String, dynamic>;
          (options['extra_batteries'] as Map)['max'] = 0;
          (options['extra_panels'] as Map)['max'] = 2;
          return json;
        };
      await _pump(tester, server: server);
      // "Mais 1 bateria" and "Mais 4 placas" cannot be had.
      await tester.tap(find.text('Mais 1 bateria'));
      await tester.tap(find.text('Mais 4 placas'));
      await tester.pump();
      expect(_state(tester).params.isDefault, isTrue);
      expect(
        tester
            .widget<OutlinedButton>(_key('whatif-extra-batteries-more'))
            .enabled,
        isFalse,
      );
      expect(
        tester
            .widget<OutlinedButton>(_key('whatif-extra-batteries-less'))
            .enabled,
        isFalse,
      );
      expect(_field(tester, 'whatif-extra-batteries').enabled, isFalse);
      expect(
        find.text('Não cabe mais nenhuma bateria neste inversor.'),
        findsOneWidget,
      );
      // The panels go up to 2 here.
      for (var i = 0; i < 3; i++) {
        await tester.tap(_key('whatif-extra-panels-more'));
        await tester.pump();
      }
      expect(_state(tester).params.extraPanels, 2);
      await _settle(tester);
    });

    testWidgets('the controls are made from the options of the server', (
      tester,
    ) async {
      await _pump(tester);
      expect(find.text('Se a rede cair'), findsOneWidget);
      expect(find.text('A rede cai às'), findsOneWidget);
      expect(find.text('Sem queda'), findsOneWidget);
      expect(find.text('e fica fora por'), findsNothing);
      expect(
        find.textContaining('(horas)', findRichText: true),
        findsOneWidget,
      );
      expect(find.text('Baterias a mais'), findsOneWidget);
      expect(find.text('Bateria de 5 kWh, igual à sua'), findsOneWidget);
      expect(find.text('Placas a mais'), findsOneWidget);
      expect(find.text('Placa de 460 W, igual às suas'), findsOneWidget);
      expect(find.text('Consumo da casa'), findsOneWidget);
      expect(find.text('igual ao de hoje'), findsOneWidget);
      expect(find.text('Gastar menos'), findsOneWidget);
      expect(find.text('Gastar mais'), findsOneWidget);
      // "Mais opções" is folded.
      expect(find.text('Mais opções'), findsOneWidget);
      expect(find.text('Como estará o céu'), findsNothing);
      // The duration needs an hour first.
      expect(_field(tester, 'whatif-outage-hours').enabled, isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'the numbers: − and + step by what the server says, and can be typed',
      (tester) async {
        final server = await _pump(tester);
        for (final key in [
          'whatif-extra-batteries-more',
          'whatif-extra-batteries-more',
          'whatif-extra-batteries-less',
        ]) {
          await tester.tap(_key(key));
          await tester.pump();
        }
        expect(_state(tester).params.extraBatteries, 1);
        await tester.enterText(_input('whatif-extra-panels'), '12');
        expect(_state(tester).params.extraPanels, 12);
        // More than the server takes: it goes inside the limit.
        await tester.enterText(_input('whatif-extra-panels'), '99');
        expect(_state(tester).params.extraPanels, 40);
        await _settle(tester);
        expect(server.asked, hasLength(2));
        expect(
          server.asked.last,
          'extra_batteries=1&extra_panels=40&inverter_id=1',
        );
        // The field says the number that counts when it is left.
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
        expect(_field(tester, 'whatif-extra-panels').controller!.text, '40');
      },
    );

    testWidgets('an hour for the grid to fail gives it four hours', (
      tester,
    ) async {
      final server = await _pump(tester);
      await tester.tap(_key('whatif-outage-start'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('18h').last);
      await tester.pumpAndSettle();
      expect(_field(tester, 'whatif-outage-hours').controller!.text, '4');
      await _settle(tester);
      expect(
        server.asked.last,
        'inverter_id=1&outage_hours=4&outage_start_hour=18',
      );
      await tester.tap(_key('whatif-outage-hours-more'));
      await tester.pump();
      await tester.tap(_key('whatif-outage-hours-more'));
      await tester.pump();
      expect(_state(tester).params.outageHours, 6);
      // "Sem queda" takes both away.
      await tester.tap(_key('whatif-outage-start'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sem queda').last);
      await tester.pumpAndSettle();
      expect(_state(tester).params.outageStartHour, isNull);
      expect(_state(tester).params.outageHours, isNull);
      await _settle(tester);
    });

    testWidgets('the consumption slider says what it means in words', (
      tester,
    ) async {
      final server = await _pump(tester);
      final slider = tester.widget<Slider>(_key('whatif-consumption'));
      expect(slider.min, -50);
      expect(slider.max, 100);
      expect(slider.divisions, 30);
      slider.onChanged!(-20);
      await tester.pump();
      expect(find.text('20% a menos'), findsOneWidget);
      slider.onChanged!(30);
      await tester.pump();
      expect(find.text('30% a mais'), findsOneWidget);
      slider.onChanged!(0);
      await tester.pump();
      expect(find.text('igual ao de hoje'), findsOneWidget);
      slider.onChanged!(-20);
      await _settle(tester);
      expect(server.asked.last, 'consumption_percent=-20&inverter_id=1');
    });

    testWidgets('"Mais opções": sky, mode, day and the panels already owned', (
      tester,
    ) async {
      final server = await _pump(tester);
      await _open(tester, 'whatif-more');
      expect(find.text('Como estará o céu'), findsOneWidget);
      expect(find.text('Previsão do tempo'), findsOneWidget);
      expect(
        find.text('O sol que a previsão do tempo espera para o dia simulado.'),
        findsOneWidget,
      );
      expect(find.text('Modo de uso do inversor'), findsOneWidget);
      expect(find.text('Como está hoje'), findsOneWidget);
      expect(
        find.textContaining('Usa o sol primeiro, depois a rede.'),
        findsOneWidget,
      );
      expect(find.text('Dia usado como base'), findsOneWidget);
      expect(
        find.text('Dia típico (média dos últimos 14 dias)'),
        findsOneWidget,
      );
      expect(
        find.text(
          'Considerar os painéis que você já tem ligados neste inversor',
        ),
        findsOneWidget,
      );
      // The sky of the forecast is the server's own: not asked. "Dia nublado"
      // is.
      await tester.tap(_key('whatif-sky'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dia nublado').last);
      await tester.pumpAndSettle();
      expect(find.text('Um dia fechado, com pouco sol.'), findsOneWidget);
      await _settle(tester);
      expect(server.asked.last, 'inverter_id=1&sky=cloudy');
      // The mode of the inverter has the others to choose from.
      await tester.tap(_key('whatif-mode'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rede primeiro').last);
      await tester.pumpAndSettle();
      await _settle(tester);
      expect(server.asked.last, 'inverter_id=1&mode=uti&sky=cloudy');
      expect(
        find.text(
          'Rede primeiro: Usa a rede primeiro; o sol serve só para carregar a bateria, que fica guardada para quando a rede faltar.',
        ),
        findsOneWidget,
      );
      // The box of the panels is sent only once it was touched.
      expect(
        server.asked.every((q) => !q.contains('panels_connected')),
        isTrue,
      );
      await tester.tap(_key('whatif-panels-connected'));
      await _settle(tester);
      expect(server.asked.last, contains('panels_connected=1'));
    });

    testWidgets('a sky that cannot be had is off in the list', (tester) async {
      final server = _Server()
        ..answer = (q) {
          final json = fixture('whatif_default.json');
          final sky = (json['options'] as Map)['sky'] as Map;
          ((sky['choices'] as List)[1] as Map)['available'] = false;
          return json;
        };
      await _pump(tester, server: server);
      await _open(tester, 'whatif-more');
      await tester.tap(_key('whatif-sky'));
      await tester.pumpAndSettle();
      expect(find.text('Dia de sol (indisponível)'), findsOneWidget);
      await tester.tap(find.text('Dia de sol (indisponível)'));
      await tester.pumpAndSettle();
      expect(_state(tester).params.sky, isNull);
      await tester.tap(find.text('Dia nublado').last);
      await tester.pumpAndSettle();
      await _settle(tester);
    });

    testWidgets('the box of the panels exists only when it applies', (
      tester,
    ) async {
      final server = _Server()
        ..answer = (q) {
          final json = fixture('whatif_default.json');
          ((json['options'] as Map)['panels_connected'] as Map)['applicable'] =
              false;
          return json;
        };
      await _pump(tester, server: server);
      await _open(tester, 'whatif-more');
      expect(
        find.byKey(const ValueKey('whatif-panels-connected')),
        findsNothing,
      );
    });
  });

  group('the answer', () {
    testWidgets('the chart, the numbers and the sources, in this order', (
      tester,
    ) async {
      await _pump(tester);
      final headline = tester.getTopLeft(_key('whatif-headline')).dy;
      final chart = tester.getTopLeft(_key('whatif-chart')).dy;
      final numbers = tester.getTopLeft(_key('whatif-numbers')).dy;
      final sources = tester.getTopLeft(_key('whatif-sources')).dy;
      expect(headline, lessThan(chart));
      expect(chart, lessThan(numbers));
      expect(numbers, lessThan(sources));
      expect(find.text('O dia, hora a hora'), findsOneWidget);
      expect(find.text('Casa alimentada por'), findsOneWidget);
      expect(find.text('Nível da bateria'), findsOneWidget);
      expect(
        find.text('Dourado: o sol sozinho sustenta a casa naquele momento.'),
        findsOneWidget,
      );
    });

    testWidgets('"De onde vêm esses números" is folded, and plain', (
      tester,
    ) async {
      await _pump(tester);
      expect(find.text('Confiança: Média'), findsNothing);
      await _open(tester, 'whatif-sources');
      expect(find.text('Confiança: Média'), findsOneWidget);
      expect(
        find.text('O sol é estimado por modelo e não medido pelo inversor.'),
        findsOneWidget,
      );
      expect(
        find.text(
          'O consumo da casa é a média, hora a hora, dos últimos 14 dias.',
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          'É uma estimativa, não uma previsão exata. Nada aqui altera o equipamento nem o seu cadastro.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('the three numbers: a value that changed is "antes → depois"', (
      tester,
    ) async {
      final server = await _pump(tester);
      await tester.tap(find.text('Mais 1 bateria'));
      await tester.tap(find.text('Gastar 20% menos'));
      await _settle(tester);
      expect(
        server.asked.last,
        'consumption_percent=-20&extra_batteries=1&inverter_id=1',
      );
      // The energy from the grid changed; the other two did not.
      expect(find.byIcon(Icons.arrow_forward_rounded), findsOneWidget);
      expect(find.text('Menor nível da bateria'), findsOneWidget);
      expect(find.text('Horas sem energia'), findsOneWidget);
      expect(find.text('Energia vinda da rede'), findsOneWidget);
      expect(find.text('no período simulado'), findsOneWidget);
    });

    testWidgets('hours without power turn red when they get worse', (
      tester,
    ) async {
      await _pump(tester);
      _controller(tester)
        ..setOutageStart(23)
        ..setOutageHours(30)
        ..setConsumption(100);
      await _settle(tester);
      final after = tester.widget<Text>(_key('whatif-after-Horas sem energia'));
      expect(after.data, '16 h 15 min');
      expect(after.style!.color, ReportPalette.light.absentInk);
      final before = tester.widget<Text>(
        _key('whatif-after-Menor nível da bateria'),
      );
      expect(before.data, '5%');
      expect(find.text('8 h'), findsOneWidget);
      expect(
        find.text('horas em que a casa ficaria no escuro'),
        findsOneWidget,
      );
    });

    testWidgets('warnings in a yellow box, and the button for the panels', (
      tester,
    ) async {
      final server = _Server()
        ..answer = (q) {
          final json = fixture('whatif_changes.json');
          if (q['panels_connected'] == '1') {
            (json['inputs'] as Map)['panels_connected'] = true;
            (json['inputs'] as Map)['panels_connected_source'] = 'request';
          }
          return json;
        };
      await _pump(tester, server: server);
      expect(_key('whatif-warnings'), findsOneWidget);
      expect(
        find.textContaining('Estas 4 placas novas só ajudam o Inversor A'),
        findsOneWidget,
      );
      expect(
        find.text(
          'Ver como ficaria com as placas que você já tem ligadas neste inversor',
        ),
        findsOneWidget,
      );
      await tester.ensureVisible(_key('whatif-panels-on'));
      await tester.tap(_key('whatif-panels-on'));
      expect(_state(tester).params.panelsConnected, isTrue);
      await _settle(tester);
      expect(server.asked.last, contains('panels_connected=1'));
      // Asked for: the button is gone, the warning of the server stays.
      expect(_key('whatif-panels-on'), findsNothing);
      expect(_key('whatif-warnings'), findsOneWidget);
    });

    testWidgets('no warning, no yellow box', (tester) async {
      await _pump(tester);
      expect(_key('whatif-warnings'), findsNothing);
    });
  });

  group('a 200 that is not the answer of the server', () {
    for (final (name, body) in <(String, Map<String, dynamic>)>[
      ('an empty one', <String, dynamic>{}),
      ('an unknown status', {'status': 'maintenance'}),
    ]) {
      testWidgets('$name: a sentence and "Tentar de novo", not a dead end', (
        tester,
      ) async {
        final server = _Server()..answer = (q) => body;
        await _pump(tester, server: server);
        expect(find.text('Não foi possível simular agora'), findsOneWidget);
        expect(find.textContaining('Nada foi alterado.'), findsOneWidget);
        expect(find.text('Não dá para simular agora'), findsNothing);
        expect(find.text('Tentar de novo'), findsOneWidget);
        expect(server.asked, hasLength(1));
        // It was not kept: the button asks, and so does coming back.
        server.answer = null;
        await tester.tap(find.text('Tentar de novo'));
        await tester.pump();
        await tester.pump();
        expect(server.asked, hasLength(2));
        expect(_key('whatif-headline'), findsOneWidget);
      });

      testWidgets('$name: coming back from the whole plant asks again', (
        tester,
      ) async {
        final server = _Server()..answer = (q) => body;
        await _pump(tester, server: server);
        expect(find.text('Tentar de novo'), findsOneWidget);
        _controller(tester).selectInverter(null);
        await tester.pump();
        server.answer = null;
        _controller(tester).selectInverter(1);
        await tester.pump();
        await tester.pump();
        expect(server.asked, hasLength(2));
        expect(_key('whatif-headline'), findsOneWidget);
      });
    }

    testWidgets('a day with no hours to draw says so without blaming anyone', (
      tester,
    ) async {
      final server = _Server()
        ..answer = (q) {
          final json = fixture('whatif_default.json');
          final series = (json['scenario'] as Map)['series'] as Map;
          for (final key in series.keys.toList()) {
            series[key] = (series[key] as List).take(90).toList();
          }
          return json;
        };
      await _pump(tester, server: server);
      expect(find.text('Sem desenho do dia'), findsOneWidget);
      expect(
        find.text(
          'Não deu para montar o desenho deste dia. Tente de novo em instantes.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('O servidor'), findsNothing);
      // The headline and the numbers are still there, and asking again is one
      // tap away.
      expect(_key('whatif-headline'), findsOneWidget);
      server.answer = null;
      await tester.ensureVisible(_key('whatif-chart-retry'));
      await tester.tap(_key('whatif-chart-retry'));
      await tester.pump();
      await tester.pump();
      expect(server.asked, hasLength(2));
      expect(_key('whatif-no-chart'), findsNothing);
      expect(_key('whatif-chart'), findsOneWidget);
    });
  });

  group('only the consumption (or the sun) differs', () {
    for (final name in ['whatif_load_only.json', 'whatif_sun_only.json']) {
      testWidgets('$name: one strip, one line, two columns when touched', (
        tester,
      ) async {
        final server = _Server()..answer = (q) => fixture(name);
        await _pump(tester, server: server);
        // The chart is the same as the page draws: one of everything.
        expect(_key('whatif-track-now'), findsNothing);
        expect(_key('whatif-track-sim'), findsOneWidget);
        expect(find.text('Bateria: do jeito que está'), findsNothing);
        expect(find.text('Bateria: com as mudanças'), findsNothing);
        expect(
          find.text(
            'O dia inteiro, da esquerda (0h) para a direita. Toque ou arraste para ver cada hora.',
          ),
          findsOneWidget,
        );
        // The reading says each run, as the numbers are not the same.
        final plot = tester.getRect(_key('whatif-plot'));
        await tester.tapAt(
          Offset(plot.left + plot.width * 0.5, plot.center.dy),
        );
        await tester.pump();
        expect(find.text('Do jeito que está'), findsOneWidget);
        expect(find.text('Com as mudanças'), findsOneWidget);
        final answer = _state(tester).answer!;
        expect(answer.single, isTrue);
        expect(answer.sameReading, isFalse);
      });
    }
  });

  group('the mode that is no longer in the list', () {
    testWidgets('falls back to "Como está hoje", with no error', (
      tester,
    ) async {
      await _pump(tester);
      // "sub" is the mode the inverter is in: it is not one of the choices.
      _controller(tester).chooseMode('sub');
      await _settle(tester);
      await _open(tester, 'whatif-more');
      expect(tester.takeException(), isNull);
      expect(find.text('Como está hoje'), findsOneWidget);
      expect(
        find.textContaining('Usa o sol primeiro, depois a rede.'),
        findsOneWidget,
      );
    });
  });

  group('not repeated when both runs are the same day', () {
    testWidgets('one strip, one line, one reading, numbers with no arrow', (
      tester,
    ) async {
      await _pump(tester);
      expect(_key('whatif-track-now'), findsNothing);
      expect(_key('whatif-track-sim'), findsOneWidget);
      expect(find.text('Do jeito que está'), findsNothing);
      expect(find.text('Com as mudanças'), findsNothing);
      expect(find.text('Bateria: do jeito que está'), findsNothing);
      expect(find.text('Bateria: com as mudanças'), findsNothing);
      expect(
        find.text(
          'O dia inteiro, da esquerda (0h) para a direita. Toque ou arraste para ver cada hora.',
        ),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.arrow_forward_rounded), findsNothing);
      for (final label in ['Sol', 'Bateria', 'Rede', 'Sem energia']) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      // One column in the reading of a moment.
      final plot = tester.getRect(_key('whatif-plot'));
      await tester.tapAt(Offset(plot.left + plot.width * 0.5, plot.center.dy));
      await tester.pump();
      expect(find.text('Do jeito que está'), findsNothing);
      expect(
        find.textContaining(RegExp(r'^Consumo \d'), findRichText: true),
        findsOneWidget,
      );
    });

    testWidgets(
      'the grid failure alone: one strip, "Rede fora" in the legend',
      (tester) async {
        await _pump(tester);
        await tester.tap(find.text('Rede cai às 18h por 6 h'));
        await _settle(tester);
        expect(_key('whatif-track-now'), findsNothing);
        expect(find.text('Rede fora'), findsOneWidget);
        expect(find.byIcon(Icons.arrow_forward_rounded), findsNothing);
      },
    );

    testWidgets('and one tag, with no name, when the energy runs out', (
      tester,
    ) async {
      await _pump(tester);
      _controller(tester)
        ..setOutageStart(23)
        ..setOutageHours(30);
      await _settle(tester);
      expect(_key('whatif-track-now'), findsNothing);
      expect(
        find.text('A energia acaba às 16:00 (dia seguinte)'),
        findsOneWidget,
      );
      expect(find.textContaining('Do jeito que está'), findsNothing);
    });

    testWidgets('two of everything when the days differ', (tester) async {
      await _pump(tester);
      await tester.tap(find.text('Mais 1 bateria'));
      await tester.tap(find.text('Gastar 20% menos'));
      await _settle(tester);
      expect(_key('whatif-track-now'), findsOneWidget);
      expect(_key('whatif-track-sim'), findsOneWidget);
      // The two names are in the chart (and in the legend, as the battery).
      expect(find.text('Do jeito que está'), findsOneWidget);
      expect(find.text('Com as mudanças'), findsOneWidget);
      expect(find.text('Bateria: do jeito que está'), findsOneWidget);
      expect(find.text('Bateria: com as mudanças'), findsOneWidget);
      expect(
        find.text(
          'Do jeito que está e como ficaria com as mudanças, da esquerda (0h) para a direita. Toque ou arraste para ver cada hora.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Como é hoje'), findsNothing);
      expect(find.textContaining('Na simulação'), findsNothing);
      final plot = tester.getRect(_key('whatif-plot'));
      await tester.tapAt(Offset(plot.left + plot.width * 0.5, plot.center.dy));
      await tester.pump();
      expect(find.text('Do jeito que está'), findsNWidgets(2));
      expect(find.text('Com as mudanças'), findsNWidgets(2));
    });
  });

  group('the window of 48 hours', () {
    testWidgets('both tags, "dia seguinte" in the reading and in the words', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await _pump(tester);
      _controller(tester)
        ..setOutageStart(23)
        ..setOutageHours(30)
        ..setConsumption(100);
      await _settle(tester);
      expect(_state(tester).answer!.windowHours, 48);
      expect(
        find.text('Do jeito que está: a energia acaba às 16:00 (dia seguinte)'),
        findsOneWidget,
      );
      expect(
        find.text('Com as mudanças: a energia acaba às 07:45 (dia seguinte)'),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel(RegExp('de 0 a 48 horas')), findsOneWidget);
      final plot = tester.getRect(_key('whatif-plot'));
      // The first day: no "dia seguinte".
      await tester.tapAt(Offset(plot.left + plot.width * 0.2, plot.center.dy));
      await tester.pump();
      expect(find.text('dia seguinte'), findsNothing);
      // The second.
      await tester.tapAt(Offset(plot.left + plot.width * 0.75, plot.center.dy));
      await tester.pump();
      expect(find.text('dia seguinte'), findsOneWidget);
      expect(find.text('Sem energia na casa'), findsOneWidget);
      semantics.dispose();
    });
  });

  group('touching the chart', () {
    testWidgets('the reading is right under the chart and says each run', (
      tester,
    ) async {
      await _pump(tester);
      await tester.tap(find.text('Mais 1 bateria'));
      await tester.tap(find.text('Gastar 20% menos'));
      await _settle(tester);
      await tester.ensureVisible(_key('whatif-plot'));
      expect(find.text('Veja cada hora do dia'), findsOneWidget);
      expect(find.text('Toque ou arraste sobre o gráfico.'), findsOneWidget);
      final plot = tester.getRect(_key('whatif-plot'));
      await tester.tapAt(Offset(plot.left + plot.width * 0.5, plot.center.dy));
      await tester.pump();
      final answer = _state(tester).answer!;
      final n = answer.scenario!.series!.length;
      final data = whatIfInstant(answer, n ~/ 2);
      expect(tester.widget<Text>(_key('whatif-instant-time')).data, data.clock);
      expect(find.text('Veja cada hora do dia'), findsNothing);
      for (final row in data.rows) {
        for (final chip in row.chips) {
          expect(
            find.textContaining(chip.text, findRichText: true),
            findsWidgets,
            reason: chip.said,
          );
        }
      }
      // Close under the chart, not far below: nothing but the axis (and the
      // space around it) is between them, and all of it is on the screen.
      final axisBottom = plot.bottom + 34 + 12;
      final reading = tester.getRect(_key('whatif-instant'));
      expect(reading.top, lessThan(axisBottom + 4));
      expect(reading.top, greaterThan(plot.bottom));
      expect(reading.bottom, lessThan(tester.view.physicalSize.height / 2));
    });

    testWidgets('dragging moves the reading', (tester) async {
      await _pump(tester);
      await tester.ensureVisible(_key('whatif-plot'));
      final plot = tester.getRect(_key('whatif-plot'));
      final gesture = await tester.startGesture(
        Offset(plot.left + plot.width * 0.1, plot.center.dy),
      );
      await tester.pump(const Duration(milliseconds: 150));
      final first = tester.widget<Text>(_key('whatif-instant-time')).data;
      await gesture.moveBy(Offset(plot.width * 0.5, 0));
      await tester.pump();
      await gesture.moveBy(Offset(plot.width * 0.2, 0));
      await tester.pump();
      final last = tester.widget<Text>(_key('whatif-instant-time')).data;
      expect(first, isNot(last));
      await gesture.up();
      await tester.pump();
    });

    testWidgets('a new answer clears the touched moment', (tester) async {
      await _pump(tester);
      await tester.ensureVisible(_key('whatif-plot'));
      final plot = tester.getRect(_key('whatif-plot'));
      await tester.tapAt(Offset(plot.left + plot.width * 0.5, plot.center.dy));
      await tester.pump();
      expect(_key('whatif-instant-time'), findsOneWidget);
      await tester.tap(find.text('Mais 1 bateria'));
      await _settle(tester);
      expect(_key('whatif-instant-time'), findsNothing);
      expect(find.text('Veja cada hora do dia'), findsOneWidget);
    });

    testWidgets('the chart tells a screen reader the whole day', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await _pump(tester);
      expect(
        find.bySemanticsLabel(
          RegExp(
            r'^Gráfico do dia, de 0 a 24 horas\. Casa alimentada por: rede das 00:00 às 07:30; sol das 07:30 às 16:45; rede das 16:45 às 00:00\. A linha mostra o nível da bateria\.$',
          ),
        ),
        findsOneWidget,
      );
      semantics.dispose();
    });
  });

  group('states', () {
    testWidgets('the skeleton while the first answer is not there', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      final server = _Server()..hold = true;
      await _pump(tester, server: server);
      expect(find.bySemanticsLabel('Carregando'), findsOneWidget);
      expect(find.bySemanticsLabel('Carregando os controles'), findsOneWidget);
      expect(find.text('Calculando a simulação…'), findsNothing);
      expect(_key('whatif-headline'), findsNothing);
      expect(server.asked, ['inverter_id=1']);
      semantics.dispose();
      await _leave(tester);
    });

    testWidgets('"Calculando a simulação…" over the answer that goes', (
      tester,
    ) async {
      final server = await _pump(tester);
      expect(find.text('Calculando a simulação…'), findsNothing);
      server.hold = true;
      await tester.tap(find.text('Mais 1 bateria'));
      await tester.pump(const Duration(milliseconds: 100));
      // Not asked yet, and already said: the old answer is there, faded.
      expect(find.text('Calculando a simulação…'), findsOneWidget);
      expect(_key('whatif-headline'), findsOneWidget);
      expect(
        tester
            .widgetList<Opacity>(
              find.ancestor(
                of: _key('whatif-headline'),
                matching: find.byType(Opacity),
              ),
            )
            .any((o) => o.opacity == 0.5),
        isTrue,
      );
      await tester.pump(whatIfDebounce);
      expect(server.waiting, hasLength(1));
      server.waiting.single.complete(fixture('whatif_less.json'));
      await tester.pump();
      await tester.pump();
      expect(find.text('Calculando a simulação…'), findsNothing);
      expect(
        tester.widget<Text>(_key('whatif-headline')).data,
        contains('Com uma bateria a mais'),
      );
    });

    testWidgets('422: the sentence of the server and no "Tentar de novo"', (
      tester,
    ) async {
      final server = _Server()
        ..error = _http(
          422,
          body: {
            'message': 'Os dados enviados não são válidos.',
            'errors': {
              'extra_panels': [
                'O máximo de placas a mais para este inversor é 40.',
              ],
            },
          },
        );
      await _pump(tester, server: server);
      expect(find.text('Esta mudança não é possível'), findsOneWidget);
      expect(
        find.text('O máximo de placas a mais para este inversor é 40.'),
        findsOneWidget,
      );
      expect(find.text('Tentar de novo'), findsNothing);
    });

    testWidgets('429: wait N seconds, and "Tentar de novo" asks again', (
      tester,
    ) async {
      final server = _Server()
        ..error = _http(429, headers: {'retry-after': '12'});
      await _pump(tester, server: server);
      expect(find.text('Muitos pedidos em pouco tempo'), findsOneWidget);
      expect(find.text('Espere 12 segundos e tente de novo.'), findsOneWidget);
      expect(server.asked, hasLength(1));
      server.error = null;
      await tester.tap(find.text('Tentar de novo'));
      await tester.pump();
      await tester.pump();
      expect(server.asked, hasLength(2));
      expect(find.text('Muitos pedidos em pouco tempo'), findsNothing);
      expect(_key('whatif-headline'), findsOneWidget);
    });

    testWidgets('anything else: "Não foi possível simular agora"', (
      tester,
    ) async {
      final server = _Server()..error = _http(500);
      await _pump(tester, server: server);
      expect(find.text('Não foi possível simular agora'), findsOneWidget);
      expect(find.textContaining('Nada foi alterado.'), findsOneWidget);
      expect(find.text('Tentar de novo'), findsOneWidget);
      // The card keeps the title and the lead, and no controls without options.
      expect(find.text('Simular um dia'), findsOneWidget);
      expect(find.text('Baterias a mais'), findsNothing);
    });

    testWidgets('a failure after an answer keeps the controls', (tester) async {
      final server = await _pump(tester);
      server.error = _http(500);
      await tester.tap(find.text('Mais 1 bateria'));
      await _settle(tester);
      expect(find.text('Não foi possível simular agora'), findsOneWidget);
      expect(find.text('Baterias a mais'), findsOneWidget);
      expect(_key('whatif-headline'), findsNothing);
      server.error = null;
      await tester.tap(find.text('Tentar de novo'));
      await tester.pump();
      await tester.pump();
      expect(_key('whatif-headline'), findsOneWidget);
    });

    testWidgets('"Ainda sem dados para simular", with the controls', (
      tester,
    ) async {
      final server = _Server()
        ..answer = (q) => fixture('whatif_insufficient.json');
      await _pump(tester, server: server);
      expect(find.text('Ainda sem dados para simular'), findsOneWidget);
      expect(
        find.textContaining('Ainda não há dias completos de leitura'),
        findsOneWidget,
      );
      expect(find.text('Baterias a mais'), findsOneWidget);
      expect(find.text('Mais 1 bateria'), findsOneWidget);
      expect(_key('whatif-chart'), findsNothing);
      expect(find.text('Tentar de novo'), findsNothing);
    });

    testWidgets(
      '"A simulação precisa de um inversor com bateria", no controls',
      (tester) async {
        for (final name in [
          'whatif_no_battery.json',
          'whatif_on_grid_only.json',
        ]) {
          final server = _Server()..answer = (q) => fixture(name);
          await _pump(tester, server: server);
          expect(
            find.text('A simulação precisa de um inversor com bateria'),
            findsOneWidget,
            reason: name,
          );
          expect(
            find.textContaining('não há o que simular').evaluate().length +
                find.textContaining('ligado só à rede').evaluate().length,
            1,
          );
          expect(find.text('Baterias a mais'), findsNothing);
          expect(find.text('Mais 1 bateria'), findsNothing);
          expect(find.text('Voltar ao padrão'), findsNothing);
          await _leave(tester);
        }
      },
    );

    testWidgets(
      'the whole plant: "Escolha um inversor", and nothing is asked',
      (tester) async {
        final server = await _pump(tester, inverterId: null);
        await tester.pump(const Duration(seconds: 2));
        expect(find.text('Escolha um inversor'), findsOneWidget);
        expect(
          find.textContaining('A simulação é feita inversor por inversor'),
          findsOneWidget,
        );
        expect(find.text('Mais 1 bateria'), findsNothing);
        expect(find.text('Baterias a mais'), findsNothing);
        expect(server.asked, isEmpty);
      },
    );

    testWidgets('another inverter: starts over and asks at once', (
      tester,
    ) async {
      final server = _Server();
      tester.view.physicalSize = const Size(780, 20000);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final inverter = ValueNotifier<int?>(1);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [whatIfFetcherProvider.overrideWithValue(server.call)],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: ValueListenableBuilder<int?>(
                valueListenable: inverter,
                builder: (context, id, _) => SingleChildScrollView(
                  child: WhatIfCard(plantId: 1, inverterId: id),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.tap(find.text('Mais 1 bateria'));
      await tester.tap(find.text('Gastar 20% menos'));
      await _settle(tester);
      inverter.value = 2;
      await tester.pump();
      await tester.pump();
      expect(server.asked.last, 'consumption_percent=-20&inverter_id=2');
      expect(_state(tester).params.extraBatteries, 0);
      inverter.value = null;
      await tester.pump();
      await tester.pump();
      expect(find.text('Escolha um inversor'), findsOneWidget);
      inverter.dispose();
    });
  });

  group('words', () {
    for (final name in [
      'whatif_default.json',
      'whatif_changes.json',
      'whatif_long_outage.json',
      'whatif_insufficient.json',
    ]) {
      testWidgets('no jargon on the screen ($name)', (tester) async {
        final server = _Server()..answer = (q) => fixture(name);
        await _pump(tester, server: server);
        await _open(tester, 'whatif-more');
        await tester.ensureVisible(_key('whatif-sources'));
        await tester.tap(_key('whatif-sources'));
        await tester.pumpAndSettle();
        final text = _allText(tester);
        expect(text, isNotEmpty);
        expect(
          _jargon.hasMatch(text),
          isFalse,
          reason: _jargon.firstMatch(text)?.group(0),
        );
      });
    }

    testWidgets('the name of the inverter is whole', (tester) async {
      final server = _Server()
        ..answer = (q) {
          final json = fixture('whatif_default.json');
          (json['inverter'] as Map)['name'] =
              'Inversor da casa de cima, ao lado da garagem';
          return json;
        };
      await _pump(tester, width: 360, scale: 2.0, server: server);
      expect(
        tester.widget<Text>(_key('whatif-subtitle')).data,
        startsWith('Inversor da casa de cima, ao lado da garagem · '),
      );
      expect(tester.widget<Text>(_key('whatif-subtitle')).overflow, isNull);
      expect(tester.widget<Text>(_key('whatif-subtitle')).maxLines, isNull);
    });
  });

  group('size', () {
    // 360 dp wide, the system font at 1.0, 1.3 and 2.0, light and dark; the
    // card with everything open, in each of its answers.
    for (final dark in [false, true]) {
      for (final scale in [1.0, 1.3, 2.0]) {
        for (final name in [
          'whatif_changes.json',
          'whatif_long_outage.json',
          'whatif_less.json',
        ]) {
          testWidgets(
            'nothing cut or overflowing: $name, font $scale, ${dark ? 'dark' : 'light'}',
            (tester) async {
              final server = _Server()..answer = (q) => fixture(name);
              await _pump(
                tester,
                width: 360,
                scale: scale,
                dark: dark,
                server: server,
              );
              await _open(tester, 'whatif-more');
              await tester.ensureVisible(_key('whatif-sources'));
              await tester.tap(_key('whatif-sources'));
              await tester.pumpAndSettle();
              final plot = tester.getRect(_key('whatif-plot'));
              await tester.tapAt(
                Offset(plot.left + plot.width * 0.8, plot.center.dy),
              );
              await tester.pump();
              expect(tester.takeException(), isNull);
              // Nothing wider than the screen.
              final card = tester.getRect(_key('whatif-card'));
              expect(card.left, greaterThanOrEqualTo(0));
              expect(card.right, lessThanOrEqualTo(360));
              for (final element in find.byType(Text).evaluate()) {
                final box = element.renderObject! as RenderBox;
                final right = box.localToGlobal(Offset(box.size.width, 0)).dx;
                expect(right, lessThanOrEqualTo(360.5));
              }
            },
          );
        }
      }
    }

    testWidgets('every thing to touch is at least 48 dp', (tester) async {
      final server = _Server()..answer = (q) => fixture('whatif_changes.json');
      await _pump(tester, width: 360, server: server);
      await _open(tester, 'whatif-more');
      await tester.tap(find.text('Mais 1 bateria'));
      await tester.pump();
      for (final key in [
        'whatif-reset',
        'whatif-preset-outage',
        'whatif-preset-battery',
        'whatif-preset-panels',
        'whatif-preset-less',
        'whatif-preset-more',
        'whatif-outage-start',
        'whatif-outage-hours-less',
        'whatif-outage-hours-more',
        'whatif-extra-batteries-less',
        'whatif-extra-batteries-more',
        'whatif-extra-batteries',
        'whatif-extra-panels-less',
        'whatif-extra-panels-more',
        'whatif-extra-panels',
        'whatif-consumption',
        'whatif-more',
        'whatif-sky',
        'whatif-mode',
        'whatif-base-day',
        'whatif-panels-connected',
        'whatif-panels-on',
        'whatif-sources',
      ]) {
        await tester.ensureVisible(_key(key));
        final size = tester.getSize(_key(key));
        expect(size.height, greaterThanOrEqualTo(47.9), reason: key);
        expect(size.width, greaterThanOrEqualTo(47.9), reason: key);
      }
      await _settle(tester);
    });

    testWidgets(
      'a wide screen: the numbers side by side, the shortcuts in rows',
      (tester) async {
        await _pump(tester, width: 760);
        final first = tester.getTopLeft(
          _key('whatif-after-Menor nível da bateria'),
        );
        final second = tester.getTopLeft(
          _key('whatif-after-Horas sem energia'),
        );
        expect(first.dy, second.dy);
        expect(
          tester.getTopLeft(_key('whatif-preset-outage')).dy,
          tester.getTopLeft(_key('whatif-preset-battery')).dy,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('in Simulações', () {
    final energyAsked = <int?>[];

    Map<String, dynamic> dashboard() {
      final data = fixture('hybrid_dashboard.json');
      final list = (data['inverters'] as List).cast<Map<String, dynamic>>();
      list[0]['nickname'] = '127v';
      list[1]['nickname'] = '220v';
      return data;
    }

    Future<_Server> pump(WidgetTester tester) async {
      final server = _Server();
      useNarrowPhone(tester, width: 900, height: 14000);
      addTearDown(tester.view.reset);
      energyAsked.clear();
      await tester.pumpWidget(
        app(
          const ReportsScreen(),
          overrides: [
            ...dayTimelineStandIn(whatIf: server.call),
            ...averagePeriodStandIn(),
            ...batteryViewStandIn(),
            selectedPlantProvider.overrideWith(() => FixedPlant(1)),
            dashboardProvider(1).overrideWith((ref) async => dashboard()),
            energyReportProvider.overrideWith((ref, query) async {
              energyAsked.add(query.inverterId);
              final data = fixture(
                query.inverterId == null
                    ? 'simulation_plant.json'
                    : query.inverterId == 2
                    ? 'simulation_220v.json'
                    : 'simulation_127v.json',
              );
              final names = (data['inverters'] as List)
                  .cast<Map<String, dynamic>>();
              names[0]['nickname'] = '127v';
              names[1]['nickname'] = '220v';
              final list =
                  ((data['planning_summary'] as Map)['inverters'] as List)
                      .cast<Map<String, dynamic>>();
              list[0]['name'] = '127v';
              list[1]['name'] = '220v';
              return data;
            }),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Simulações'));
      await tester.pumpAndSettle();
      return server;
    }

    testWidgets('after "A bateria aguenta?" and before the folded sources', (
      tester,
    ) async {
      final server = await pump(tester);
      expect(server.asked, ['inverter_id=1']);
      final battery = tester.getTopLeft(find.text('A bateria aguenta?')).dy;
      final card = tester.getTopLeft(_key('whatif-card')).dy;
      final sources = tester.getTopLeft(_key('simulation-sources')).dy;
      expect(battery, lessThan(card));
      expect(card, lessThan(sources));
      expect(find.text('Simular um dia'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('follows the inverter of the tab', (tester) async {
      final server = await pump(tester);
      await tester.tap(find.text('Mais 1 bateria'));
      await tester.pump(whatIfDebounce);
      await tester.pumpAndSettle();
      expect(server.asked.last, 'extra_batteries=1&inverter_id=1');
      await tester.tap(
        find.descendant(
          of: _key('simulation-inverters'),
          matching: find.text('220v'),
        ),
      );
      await tester.pumpAndSettle();
      expect(server.asked.last, 'inverter_id=2');
      expect(find.text('Voltar ao padrão'), findsNothing);
    });

    testWidgets('the whole plant has no simulation', (tester) async {
      final server = await pump(tester);
      final asked = server.asked.length;
      await tester.tap(
        find.descendant(
          of: _key('simulation-inverters'),
          matching: find.text('Planta inteira'),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: _key('whatif-card'),
          matching: find.text('Escolha um inversor'),
        ),
        findsOneWidget,
      );
      expect(server.asked, hasLength(asked));
    });

    testWidgets(
      'keeps what was chosen while the averages are worked out again',
      (tester) async {
        final server = await pump(tester);
        await tester.tap(find.text('Mais 4 placas'));
        await tester.pump(whatIfDebounce);
        await tester.pumpAndSettle();
        final asked = server.asked.length;
        // The energy report is asked for again (another period, say): the card
        // goes away while it waits and comes back as it was.
        final container = ProviderScope.containerOf(
          tester.element(find.byType(ReportsScreen)),
        );
        container.invalidate(energyReportProvider);
        await tester.pump();
        await tester.pumpAndSettle();
        expect(find.text('Simular um dia'), findsOneWidget);
        expect(_state(tester).params.extraPanels, 4);
        expect(find.text('Voltar ao padrão'), findsOneWidget);
        expect(server.asked, hasLength(asked), reason: 'kept, not asked again');
      },
    );
  });
}
