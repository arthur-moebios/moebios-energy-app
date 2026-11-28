import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/core/providers.dart';
import 'package:moebios_mobile/core/theme/app_theme.dart';
import 'package:moebios_mobile/features/reports/modes/mode_models.dart';
import 'package:moebios_mobile/features/reports/modes/mode_prefs.dart';
import 'package:moebios_mobile/features/reports/modes/modes_section.dart';

import 'support.dart';

/// Words the owner does not want on a screen made for people who are not
/// technicians (electrical and battery jargon, the old names of the units).
final _forbidden = RegExp(
  r'\bSoC\b|\bBMS\b|bypass|\bFV\b|\bPV\b|kWp|\bWp\b|irradi|eficiência|\bDC\b|\bAC\b|\bCC\b|\bCA\b|\bDoD\b|ciclo|cobertura|arranjo|string|MPPT|tensões|\b\d{1,2}:00\b',
);

class _Prefs implements ModesPrefsStore {
  _Prefs([this.choice = const ModesChoice()]);

  ModesChoice choice;
  final saved = <ModesChoice>[];

  @override
  Future<ModesChoice> load(int plantId, int inverterId) async => choice;

  @override
  Future<void> save(int plantId, int inverterId, ModesChoice value) async {
    choice = value;
    saved.add(value);
  }
}

/// The server's answer for a query: the fixture for the inverter, the one with
/// simulated panels when panels are asked for.
Map<String, dynamic> _answer(ModesQuery query) {
  final json = fixture(
    query.panels > 0
        ? 'modes_panels.json'
        : (query.inverterId == 2 ? 'modes_220v.json' : 'modes_127v.json'),
  );
  json['days_requested'] = query.days;
  json['days_with_data'] = query.days;
  return json;
}

class _Harness {
  final queries = <ModesQuery>[];
  final inverterPicks = <int>[];
  final periodPicks = <int>[];
  late _Prefs prefs;
}

Future<_Harness> _pump(
  WidgetTester tester, {
  String? only,
  Map<String, dynamic> Function(Map<String, dynamic> json)? tweak,
  Future<ModesReport> Function(ModesQuery query)? handler,
  ModesChoice choice = const ModesChoice(),
  double width = 900,
  ThemeData? theme,
  int inverterId = 1,
  int days = 7,
  List<({int id, String name})> inverters = const [
    (id: 1, name: '127v'),
    (id: 2, name: '220v'),
  ],
}) async {
  tester.view.physicalSize = Size(width * 2, 16000);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  final harness = _Harness()..prefs = _Prefs(choice);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        modesPrefsStoreProvider.overrideWithValue(harness.prefs),
        modesProvider.overrideWith((ref, query) {
          harness.queries.add(query);
          if (handler != null) {
            return handler(query);
          }
          var json = only == null ? _answer(query) : fixture(only);
          if (tweak != null) {
            json = tweak(json);
          }
          return Future.value(ModesReport.fromJson(json));
        }),
      ],
      child: MaterialApp(
        theme: theme ?? AppTheme.light(),
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ModesSection(
              plantId: 1,
              inverterId: inverterId,
              days: days,
              inverters: inverters,
              onInverter: harness.inverterPicks.add,
              onPeriod: harness.periodPicks.add,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return harness;
}

Future<void> _openFold(WidgetTester tester) async {
  final fold = find.byKey(const ValueKey('modes-fold'));
  await tester.ensureVisible(fold);
  await tester.tap(
    find.descendant(of: fold, matching: find.byType(ExpansionTile)),
  );
  await tester.pumpAndSettle();
}

Iterable<String> _allText(WidgetTester tester) => tester
    .widgetList<Text>(find.byType(Text))
    .map((text) => text.data ?? text.textSpan?.toPlainText() ?? '');

/// A code of the inverter's display ("SBU") is only ever said after "no
/// inversor:".
void _expectNoBareCodes(WidgetTester tester) {
  final tagged = RegExp(r'no inversor: (SBU|SUB|USB)');
  final bare = RegExp(r'\b(SBU|SUB|USB)\b');
  for (final text in _allText(tester)) {
    expect(bare.hasMatch(text.replaceAll(tagged, '')), isFalse, reason: text);
  }
}

double _top(WidgetTester tester, String key) =>
    tester.getTopLeft(find.byKey(ValueKey(key))).dy;

void main() {
  setUpAll(initPtBr);

  group('the answer of the server', () {
    test('127v: modes, the mode now, the reserve and the days of history', () {
      final report = ModesReport.fromJson(fixture('modes_127v.json'));
      expect(report.isOk, isTrue);
      expect(report.inverterName, '127v');
      expect(report.bankLabel, '2× FLA48100');
      expect(report.scenarios.map((s) => s.key), ['sbu', 'sub', 'uti']);
      expect(report.current.modeKey, 'sub');
      expect(report.scenarios.where((s) => s.isCurrent).single.key, 'sub');
      expect(report.night?.winners, ['sub', 'uti']);
      expect(report.nightHour, 18);
      expect(report.nowHour, 17);
      expect(report.provenance.socKnown, isFalse);
      expect(report.provenance.daysUsed, 46);
      expect(report.daysRequested, 180);
      expect(report.daysWithData, 47);
      expect(report.firstDay, '2026-10-12');
      expect(report.scenarios.first.socSeries, hasLength(72));
      expect(report.scenarios.first.gridSeries, hasLength(72));
      expect(report.baselineKey, 'sub');
      expect(report.table.map((r) => r.id), contains('night_autonomy'));
    });

    test('with simulated panels: six scenarios and the panels asked for', () {
      final report = ModesReport.fromJson(fixture('modes_panels.json'));
      expect(report.scenarios, hasLength(6));
      expect(report.scenarios.where((s) => s.panels), hasLength(3));
      expect(report.panels.count, 8);
      expect(report.panels.registeredModules, 8);
      expect(report.tip, isNotNull);
      expect(report.cloudNote, isNotNull);
    });

    test('a state is an answer without scenarios', () {
      for (final name in [
        'modes_insufficient.json',
        'modes_bank_missing.json',
      ]) {
        final report = ModesReport.fromJson(fixture(name));
        expect(report.isOk, isFalse, reason: name);
        expect(report.message, isNotEmpty, reason: name);
        expect(report.scenarios, isEmpty, reason: name);
      }
    });

    test('tolerates nulls, wrong types and missing keys', () {
      for (final json in <Object?>[
        null,
        'x',
        <String, dynamic>{},
        {'status': 'ok', 'scenarios': 'x', 'table': 5, 'current': 3},
        {
          'status': 'ok',
          'scenarios': [null, 3, {}],
          'highlights': {
            'night': {'winners': 'x'},
          },
          'provenance': {'days_used': 'x', 'soc_known': 'yes'},
        },
      ]) {
        final report = ModesReport.fromJson(json);
        expect(report.scenarios.length, lessThanOrEqualTo(3));
      }
    });
  });

  group('the questions, in the order of the website', () {
    testWidgets('each one has its place, its title and its estimate label', (
      tester,
    ) async {
      await _pump(tester);
      final keys = [
        'modes-controls',
        'modes-now',
        'modes-sources',
        'modes-grid',
        'modes-outage',
        'modes-curve',
        'modes-fold',
      ];
      for (final key in keys) {
        expect(find.byKey(ValueKey(key)), findsOneWidget, reason: key);
      }
      final tops = [for (final key in keys) _top(tester, key)];
      expect(tops, [...tops]..sort());
      for (final title in [
        'Compare os modos de operação',
        'Em que modo está agora?',
        'De onde viria a energia da casa em cada modo?',
        'Quanto cada modo puxa da rede por dia?',
        'Se a rede cair, quanto tempo a bateria segura?',
        'Como a bateria fica ao longo de 3 dias de rotina?',
        'De onde vêm esses números',
      ]) {
        expect(find.text(title), findsOneWidget, reason: title);
      }
      // The four questions that are estimates say so.
      expect(find.text('estimativa'), findsNWidgets(4));
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'the modes are told in words, with what the inverter calls them',
      (tester) async {
        await _pump(tester);
        final now = find.byKey(const ValueKey('modes-now'));
        expect(
          find.descendant(
            of: now,
            matching: find.text('Sol, depois rede; bateria de reserva'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: now, matching: find.text('no inversor: SUB')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: now,
            matching: find.text(
              'Usa primeiro o sol, depois a rede; a bateria fica guardada para quando faltar energia.',
            ),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: now,
            matching: find.text(
              'Carregamento da bateria: sol e rede juntos (rede até 0,8 kW).',
            ),
          ),
          findsOneWidget,
        );
        for (final name in [
          'Sol, depois bateria, depois rede',
          'Sol, depois rede; bateria de reserva',
          'Rede primeiro',
        ]) {
          expect(find.text(name), findsWidgets, reason: name);
        }
        // A code alone is never a name: it only comes after "no inversor:".
        _expectNoBareCodes(tester);
      },
    );

    testWidgets(
      'De onde viria a energia: the house, and what each mode draws',
      (tester) async {
        await _pump(tester);
        final card = find.byKey(const ValueKey('modes-sources'));
        Finder inside(String text) =>
            find.descendant(of: card, matching: find.text(text));
        expect(inside('Em um dia típico, em kWh por dia'), findsOneWidget);
        expect(
          find.descendant(
            of: card,
            matching: find.textContaining(
              '14,3 kWh por dia',
              findRichText: true,
            ),
          ),
          findsOneWidget,
        );
        expect(
          inside(
            'é o que a casa usa. Em qualquer modo ela recebe a mesma energia: o que muda é de onde ela vem.',
          ),
          findsOneWidget,
        );
        // SBU: no sun, 7,7 from the battery, 6,6 from the grid.
        expect(inside('7,7'), findsOneWidget);
        expect(inside('6,6'), findsOneWidget);
        expect(inside('14,3'), findsNWidgets(2));
        expect(inside('Sol'), findsNWidgets(4));
        // "agora" over the mode now, and over nothing else visible.
        expect(inside('agora'), findsNWidgets(3));
      },
    );

    testWidgets(
      'Quanto cada modo puxa da rede: the least, the starting point',
      (tester) async {
        await _pump(tester);
        final card = find.byKey(const ValueKey('modes-grid'));
        Finder inside(String text) =>
            find.descendant(of: card, matching: find.text(text));
        expect(
          inside('Contando também a rede que recarrega a bateria'),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: card,
            matching: find.textContaining(
              'por dia nos que menos puxam da rede: Sol, depois rede; bateria de reserva e Rede primeiro.',
              findRichText: true,
            ),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: card,
            matching: find.textContaining(
              'Hoje, no modo de agora (Sol, depois rede; bateria de reserva) e sem placas, a casa puxa 14,3 kWh por dia da rede.',
              findRichText: true,
            ),
          ),
          findsOneWidget,
        );
        expect(inside('14,8 kWh'), findsOneWidget);
        // The figure on top and the bars of the two modes that draw the least.
        expect(inside('14,3 kWh'), findsNWidgets(3));
        expect(inside('menos rede'), findsNWidgets(2));
        // Some mode recharges from the grid: the legend of the two greens.
        expect(inside('Para a casa'), findsOneWidget);
        expect(inside('Para recarregar a bateria'), findsOneWidget);
      },
    );

    testWidgets('Se a rede cair: now, at night, who keeps the most', (
      tester,
    ) async {
      await _pump(tester);
      final card = find.byKey(const ValueKey('modes-outage'));
      Finder inside(String text) =>
          find.descendant(of: card, matching: find.text(text));
      expect(
        inside('Horas até a bateria chegar perto do mínimo'),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: card,
          matching: find.textContaining('14,2 h', findRichText: true),
        ),
        findsWidgets,
      );
      expect(
        inside(
          'Se faltar agora (17h), no modo de agora, com a bateria em 100%, até chegar perto de 5%. Sem leitura da bateria agora: contei como cheia.',
        ),
        findsOneWidget,
      );
      expect(inside('Se faltar às 18h, em cada modo'), findsOneWidget);
      expect(inside('2,4 h'), findsOneWidget);
      expect(inside('mais reserva'), findsNWidgets(2));
      expect(
        find.descendant(
          of: card,
          matching: find.textContaining(
            'Às 18h, quem mais guarda reserva: Sol, depois rede; bateria de reserva e Rede primeiro, com 14,2 h.',
            findRichText: true,
          ),
        ),
        findsOneWidget,
      );
    });

    testWidgets('Como a bateria fica: the lowest, the two lines, the grid', (
      tester,
    ) async {
      await _pump(tester);
      final card = find.byKey(const ValueKey('modes-curve'));
      expect(
        find.descendant(
          of: card,
          matching: find.text('Carga da bateria a cada hora, em %'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: card,
          matching: find.textContaining('6%', findRichText: true),
        ),
        findsWidgets,
      );
      expect(
        find.descendant(
          of: card,
          matching: find.textContaining(
            'no modo Sol, depois bateria, depois rede. Quanto mais baixa a linha, menos reserva sobra se a rede cair.',
            findRichText: true,
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: card,
          matching: find.textContaining(
            'menor carga 100% · rede por dia 14,3 kWh',
            findRichText: true,
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: card,
          matching: find.textContaining(
            'menor carga 6% · rede por dia 14,8 kWh',
            findRichText: true,
          ),
        ),
        findsOneWidget,
      );
      expect(find.text('E a rede, a que horas entra?'), findsOneWidget);
      expect(
        find.text(
          'Rede em kWh por hora. Conta também a rede que recarrega a bateria.',
        ),
        findsOneWidget,
      );
      // The two charts are drawn and said for whoever cannot see them.
      expect(
        find.bySemanticsLabel(RegExp('^Carga da bateria em 3 dias de rotina')),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(RegExp('^Rede por hora em 3 dias de rotina')),
        findsOneWidget,
      );
    });

    testWidgets(
      'De onde vêm esses números: folded, then the comparison and the data',
      (tester) async {
        await _pump(tester);
        expect(find.text('Comparação completa'), findsNothing);
        await _openFold(tester);
        expect(find.text('Comparação completa'), findsOneWidget);
        expect(find.byKey(const ValueKey('modes-table')), findsOneWidget);
        for (final text in [
          'Rede por dia (total)',
          'Rede em relação a hoje (Sol, depois rede; bateria de reserva)',
          'Uso da bateria por dia (1,00 = uma carga completa)',
          'Quanto a bateria segura se faltar às 18h',
          'Se a rede cair',
          'Vida da bateria (estimativa)',
          'O que cada modo faz',
          'De onde vêm os dados',
          'Dia médio medido',
          'Média de 46 dias completos de histórico da casa, dos últimos 7 dias.',
          'Sem leitura da carga da bateria agora; contei como cheia.',
          '2× FLA48100: 9,7 kWh úteis.',
          'O inversor volta para a rede perto de 5% e para a bateria perto de 35% (valores usuais, pois o inversor não informou os limites).',
          'Sem o dado do fabricante, usei o valor típico das baterias de lítio: 6000 cargas completas (cada uma gastando 80% da bateria) e 20 anos de vida. A conta trata a bateria como nova, porque o sistema não mede o desgaste nem quantas cargas ela já fez.',
        ]) {
          expect(find.text(text), findsWidgets, reason: text);
        }
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('no jargon, no codes alone, light and dark', () {
    for (final dark in [false, true]) {
      for (final name in [
        'modes_127v.json',
        'modes_220v.json',
        'modes_panels.json',
        'modes_no_current.json',
      ]) {
        testWidgets('$name, dark $dark', (tester) async {
          await _pump(
            tester,
            only: name,
            theme: dark ? AppTheme.dark() : AppTheme.light(),
          );
          await _openFold(tester);
          expect(_allText(tester).where(_forbidden.hasMatch), isEmpty);
          _expectNoBareCodes(tester);
          expect(tester.takeException(), isNull);
        });
      }
    }
  });

  group('without overflow in a phone 360 px wide', () {
    for (final dark in [false, true]) {
      for (final name in [
        'modes_127v.json',
        'modes_220v.json',
        'modes_panels.json',
        'modes_no_current.json',
        'modes_insufficient.json',
      ]) {
        testWidgets('$name, dark $dark', (tester) async {
          await _pump(
            tester,
            only: name,
            width: 360,
            theme: dark ? AppTheme.dark() : AppTheme.light(),
            choice: name == 'modes_panels.json'
                ? const ModesChoice(solar: true, count: 8, wp: 460)
                : const ModesChoice(),
          );
          if (name != 'modes_insufficient.json') {
            await _openFold(tester);
          }
          expect(tester.takeException(), isNull);
        });
      }
    }
  });

  group('the other mode now', () {
    testWidgets('220v: the same reserve in every mode, one name, one answer', (
      tester,
    ) async {
      await _pump(tester, inverterId: 2);
      final outage = find.byKey(const ValueKey('modes-outage'));
      expect(
        find.descendant(
          of: outage,
          matching: find.textContaining(
            'Às 18h, todos os modos seguram a casa por cerca de 12,0 h.',
            findRichText: true,
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: outage, matching: find.text('mais reserva')),
        findsNothing,
      );
      final now = find.byKey(const ValueKey('modes-now'));
      expect(
        find.descendant(
          of: now,
          matching: find.text('Sol, depois bateria, depois rede'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: now,
          matching: find.text('Carregamento da bateria: só com o sol.'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('no mode now: says it could not be read, no "agora"', (
      tester,
    ) async {
      await _pump(tester, only: 'modes_no_current.json');
      final now = find.byKey(const ValueKey('modes-now'));
      expect(
        find.descendant(
          of: now,
          matching: find.text(
            'Não foi possível ler o modo atual do inversor agora.',
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: now,
          matching: find.text(
            'A comparação abaixo vale para os três modos, sem placas.',
          ),
        ),
        findsOneWidget,
      );
      expect(find.text('agora'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('simulating with panels', () {
    testWidgets('off: the comparison is only what was measured', (
      tester,
    ) async {
      final h = await _pump(tester);
      expect(find.text('Simular com placas'), findsOneWidget);
      expect(
        find.text(
          'Opcional. Sem ligar, a comparação usa só o que foi medido, sem sol. Ligue para ver também cada modo com placas e quanto de rede elas economizariam.',
        ),
        findsOneWidget,
      );
      expect(find.text('Quantas placas'), findsNothing);
      expect(find.text('Hoje, sem placas'), findsNothing);
      expect(h.queries.last.panels, 0);
    });

    testWidgets('on: asks for the panels, shows today and with panels apart', (
      tester,
    ) async {
      final h = await _pump(tester);
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();

      // The panels asked for are the ones registered (8), of 460 W.
      expect(h.queries.last.panels, 8);
      expect(h.queries.last.moduleWp, isNull);
      expect(find.text('Quantas placas'), findsOneWidget);
      expect(find.text('Hoje há 8 placas instaladas.'), findsOneWidget);
      expect(find.text('Potência de cada placa'), findsOneWidget);
      expect(find.text('Só vale para esta comparação.'), findsOneWidget);
      expect(
        find.text('3,68 kW de placas (8 placas de 460 W). É uma estimativa.'),
        findsOneWidget,
      );
      for (final key in ['modes-sources', 'modes-grid', 'modes-outage']) {
        final card = find.byKey(ValueKey(key));
        expect(
          find.descendant(of: card, matching: find.text('Hoje, sem placas')),
          findsOneWidget,
          reason: key,
        );
        expect(
          find.descendant(
            of: card,
            matching: find.text('Com 8 placas simuladas'),
          ),
          findsOneWidget,
          reason: key,
        );
      }
      expect(
        find.text('Sol, depois bateria, depois rede com 8 placas'),
        findsWidgets,
      );
      expect(
        find.text(
          'Rede perto de zero vale para um dia típico de sol. Em dias nublados a rede ainda será usada.',
        ),
        findsOneWidget,
      );
      // What was chosen is kept for this inverter.
      expect(h.prefs.choice.solar, isTrue);
      expect(h.prefs.choice.count, 8);
    });

    testWidgets('the panels, one at a time, and their power', (tester) async {
      final h = await _pump(
        tester,
        choice: const ModesChoice(solar: true, count: 8, wp: 460),
      );
      await tester.tap(find.byKey(const ValueKey('modes-more')));
      await tester.pump();
      // The count moves at once; the answer is asked for when the taps stop.
      expect(find.text('9'), findsOneWidget);
      expect(
        find.text('4,14 kW de placas (9 placas de 460 W). É uma estimativa.'),
        findsOneWidget,
      );
      expect(h.queries.last.panels, 8);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(h.queries.last.panels, 9);

      await tester.tap(find.byKey(const ValueKey('modes-watts-460')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('550 W').last);
      await tester.pumpAndSettle();
      expect(h.queries.last.moduleWp, 550);
      expect(
        find.text('4,95 kW de placas (9 placas de 550 W). É uma estimativa.'),
        findsOneWidget,
      );
      expect(h.prefs.choice.wp, 550);
      expect(h.prefs.choice.count, 9);
    });

    testWidgets('no panels: the result is today', (tester) async {
      await _pump(
        tester,
        choice: const ModesChoice(solar: true, count: 0, wp: 460),
      );
      expect(find.text('0 placas'), findsNothing);
      expect(
        find.text(
          '0,00 kW de placas. É uma estimativa. Com 0 placas o resultado é o de hoje.',
        ),
        findsOneWidget,
      );
      expect(find.byType(Text), findsWidgets);
    });

    testWidgets('off again: back to what was measured', (tester) async {
      final h = await _pump(
        tester,
        choice: const ModesChoice(solar: true, count: 8, wp: 460),
      );
      expect(find.text('Com 8 placas simuladas'), findsWidgets);
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(find.text('Com 8 placas simuladas'), findsNothing);
      expect(h.queries.last.panels, 0);
      expect(h.prefs.choice.solar, isFalse);
    });
  });

  group('the two modes to compare', () {
    testWidgets('start from the pair the server suggests', (tester) async {
      await _pump(tester);
      final first = find.byKey(const ValueKey('modes-pick-a-sub'));
      final second = find.byKey(const ValueKey('modes-pick-b-sbu'));
      expect(first, findsOneWidget);
      expect(second, findsOneWidget);
      expect(
        find.descendant(
          of: first,
          matching: find.text('Sol, depois rede; bateria de reserva (agora)'),
        ),
        findsWidgets,
      );
    });

    testWidgets('picking one changes the lines and is kept with the mode now', (
      tester,
    ) async {
      final h = await _pump(tester);
      await tester.ensureVisible(
        find.byKey(const ValueKey('modes-pick-b-sbu')),
      );
      await tester.tap(find.byKey(const ValueKey('modes-pick-b-sbu')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rede primeiro').last);
      await tester.pumpAndSettle();

      expect(h.prefs.choice.a, 'sub');
      expect(h.prefs.choice.b, 'uti');
      expect(h.prefs.choice.mode, 'sub');
      expect(find.byKey(const ValueKey('modes-pick-b-uti')), findsOneWidget);
      expect(
        find.textContaining(
          'Rede primeiro · menor carga 100% · rede por dia 14,3 kWh',
          findRichText: true,
        ),
        findsOneWidget,
      );
    });

    testWidgets('the same mode twice is not a comparison', (tester) async {
      final h = await _pump(tester);
      await tester.ensureVisible(
        find.byKey(const ValueKey('modes-pick-a-sub')),
      );
      await tester.tap(find.byKey(const ValueKey('modes-pick-a-sub')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sol, depois bateria, depois rede').last);
      await tester.pumpAndSettle();
      // The first is now the one the second was: the second becomes the first
      // of the list that is not the first.
      expect(h.prefs.choice.a, 'sbu');
      expect(h.prefs.choice.b, 'sub');
    });

    testWidgets('a pair kept for another mode of the inverter is not used', (
      tester,
    ) async {
      await _pump(
        tester,
        choice: const ModesChoice(a: 'sbu', b: 'uti', mode: 'sbu'),
      );
      // The inverter is in "sub" now: the server's pair.
      expect(find.byKey(const ValueKey('modes-pick-a-sub')), findsOneWidget);
      expect(find.byKey(const ValueKey('modes-pick-b-sbu')), findsOneWidget);
    });

    testWidgets('a pair kept for this mode is used', (tester) async {
      await _pump(
        tester,
        choice: const ModesChoice(a: 'sbu', b: 'uti', mode: 'sub'),
      );
      expect(find.byKey(const ValueKey('modes-pick-a-sbu')), findsOneWidget);
      expect(find.byKey(const ValueKey('modes-pick-b-uti')), findsOneWidget);
    });
  });

  group('the controls', () {
    testWidgets('the inverter, the bank and the period', (tester) async {
      final h = await _pump(tester);
      expect(find.text('Qual inversor'), findsOneWidget);
      expect(find.text('Banco de baterias: 2× FLA48100'), findsOneWidget);
      expect(find.text('Período da média'), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('modes-inverters')),
          matching: find.text('220v'),
        ),
      );
      await tester.pumpAndSettle();
      expect(h.inverterPicks, [2]);
      await tester.tap(find.byKey(const ValueKey('average-period-7')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('average-period-option-30')).last,
      );
      await tester.pumpAndSettle();
      expect(h.periodPicks, [30]);
    });

    testWidgets('one inverter: no "Qual inversor"', (tester) async {
      await _pump(tester, inverters: const [(id: 1, name: '127v')]);
      expect(find.text('Qual inversor'), findsNothing);
      expect(find.text('Compare os modos de operação'), findsOneWidget);
    });

    testWidgets('a name that does not fit is written whole, never cut', (
      tester,
    ) async {
      const long = 'Inversor da casa de cima, no segundo bloco do sítio';
      await _pump(
        tester,
        width: 360,
        inverters: const [(id: 1, name: long), (id: 2, name: '220v')],
      );
      final field = find.byKey(const ValueKey('modes-inverter-1'));
      expect(field, findsOneWidget);
      expect(
        find.descendant(of: field, matching: find.text(long)),
        findsWidgets,
      );
      // The field grows with the name instead of cutting it in one line.
      expect(tester.getSize(field).height, greaterThan(70));
      expect(tester.takeException(), isNull);
    });

    testWidgets('the period says how much history there is', (tester) async {
      await _pump(tester, only: 'modes_127v.json', days: 180);
      expect(
        find.text(
          'Este inversor tem medição desde 12/10: 47 dias. A média usa os 46 dias completos.',
        ),
        findsOneWidget,
      );
    });
  });

  group('when there is no comparison to show', () {
    testWidgets('not enough history: says so, with the server\'s sentence', (
      tester,
    ) async {
      await _pump(tester, only: 'modes_insufficient.json');
      expect(find.text('Ainda não dá para simular'), findsOneWidget);
      expect(
        find.text(
          'O sistema ainda não tem histórico suficiente de consumo (14 de 24 horas medidas). Assim que o inversor acumular mais dias de leitura, a comparação aparece sozinha.',
        ),
        findsOneWidget,
      );
      // The controls are still there, to change the period or the inverter.
      expect(find.text('Compare os modos de operação'), findsOneWidget);
      expect(find.text('Período da média'), findsOneWidget);
      expect(find.byKey(const ValueKey('modes-now')), findsNothing);
    });

    testWidgets('the bank is not registered: says what to do', (tester) async {
      await _pump(tester, only: 'modes_bank_missing.json');
      expect(find.text('Ainda não dá para simular'), findsOneWidget);
      expect(
        find.textContaining(
          'Cadastre as baterias na aba Sistema',
          findRichText: true,
        ),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('modes-bank')), findsNothing);
    });

    testWidgets('loading: says which average is worked out', (tester) async {
      final gate = Completer<ModesReport>();
      tester.view.physicalSize = const Size(1800, 16000);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            modesPrefsStoreProvider.overrideWithValue(_Prefs()),
            modesProvider.overrideWith((ref, query) => gate.future),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const Scaffold(
              body: SingleChildScrollView(
                child: ModesSection(plantId: 1, inverterId: 1, days: 180),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('Calculando a média de 6 meses…'), findsOneWidget);
      expect(find.text('Compare os modos de operação'), findsOneWidget);
    });

    testWidgets('failed: a sentence, and "Tentar de novo" asks again', (
      tester,
    ) async {
      var fail = true;
      final h = await _pump(
        tester,
        handler: (query) async {
          if (fail) {
            throw DioException(
              requestOptions: RequestOptions(path: '/modes'),
              type: DioExceptionType.receiveTimeout,
            );
          }
          return ModesReport.fromJson(_answer(query));
        },
      );
      expect(
        find.text('Não foi possível carregar a comparação'),
        findsOneWidget,
      );
      expect(
        find.text(
          'A conexão falhou ou o servidor demorou a responder. Seus dados continuam guardados.',
        ),
        findsOneWidget,
      );
      expect(find.text('Compare os modos de operação'), findsOneWidget);
      fail = false;
      await tester.tap(find.text('Tentar de novo'));
      await tester.pumpAndSettle();
      expect(h.queries, hasLength(2));
      expect(find.text('Em que modo está agora?'), findsOneWidget);
    });

    testWidgets('the session ended: asks to sign in again', (tester) async {
      await _pump(
        tester,
        handler: (query) async => throw DioException(
          requestOptions: RequestOptions(path: '/modes'),
          response: Response(
            requestOptions: RequestOptions(path: '/modes'),
            statusCode: 401,
          ),
          type: DioExceptionType.badResponse,
        ),
      );
      expect(find.text('Sua sessão terminou'), findsOneWidget);
      expect(find.text('Tentar de novo'), findsOneWidget);
    });

    testWidgets('an old answer without balance or series draws what it can', (
      tester,
    ) async {
      await _pump(
        tester,
        tweak: (json) {
          for (final s
              in (json['scenarios'] as List).cast<Map<String, dynamic>>()) {
            s
              ..remove('balance')
              ..remove('series');
          }
          return json;
        },
      );
      expect(find.byKey(const ValueKey('modes-now')), findsOneWidget);
      expect(find.byKey(const ValueKey('modes-sources')), findsNothing);
      expect(find.byKey(const ValueKey('modes-curve')), findsNothing);
      expect(find.byKey(const ValueKey('modes-grid')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
