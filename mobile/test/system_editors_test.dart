import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/features/system/settings_words.dart';
import 'package:moebios_mobile/features/system/system_format.dart';
import 'package:moebios_mobile/features/system/system_screen.dart';

import 'support.dart';
import 'system_support.dart';

/// The two editors of "Sistema" in the words of a person: the numbers of the
/// circuits (read the Brazilian way, so "5.500" and "3.000" are what they say)
/// and the choices of the settings (in words, with the inverter's own code
/// kept apart). What is sent is checked in system_characterization_test.dart.

Future<FakeSystemApi> _open(
  WidgetTester tester, {
  Map<String, dynamic>? diagram,
  String tab = 'Diagrama',
}) async {
  useSystemPhone(tester);
  final api = FakeSystemApi(
    dashboardData: systemDashboard([systemInverter()]),
    diagramData: diagram ?? systemDiagram(),
  );
  await tester.pumpWidget(systemApp(api, child: const SystemScreen()));
  await settleSystem(tester);
  await openTab(tester, tab);
  await settleSystem(tester);
  return api;
}

Future<void> _slide(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

/// The diagram with a third circuit on the board: a shower of 5.500 W on a
/// breaker that interrupts 3.000 A (3 kA).
Map<String, dynamic> _withShower() {
  final diagram = systemDiagram();
  final topology =
      (diagram['draft'] as Map<String, dynamic>)['topology']
          as Map<String, dynamic>;
  (topology['nodes'] as List).add({
    'id': 'circ-3',
    'type': 'circuit',
    'label': 'Chuveiro',
    'catalog_id': null,
    'properties': {
      'inverter_id': 1,
      'circuit_number': 'C03',
      'installed_power_w': 5500,
      'average_current_a': 25.5,
      'breaker_rating_a': 32,
      'breaker_interrupting_capacity_ka': 3,
    },
  });
  (topology['connections'] as List).add({
    'id': 'l15',
    'from': 'board-1',
    'to': 'circ-3',
    'connection_type': 'ac_phase',
    'from_port_type': 'ac_phase',
    'to_port_type': 'ac_phase',
    'cable': <String, Object?>{},
  });
  return diagram;
}

Future<void> _openCircuitEditor(WidgetTester tester) async {
  await tester.tap(find.text('Editar circuitos'));
  await _slide(tester);
}

Future<void> _save(WidgetTester tester) async {
  await tester.tap(find.widgetWithText(FilledButton, 'Salvar alterações'));
  await settleSystem(tester);
}

Map<String, dynamic> _node(FakeSystemApi api, String id) {
  final nodes = (api.drafts.single.topology['nodes'] as List)
      .cast<Map<String, dynamic>>();
  return nodes.singleWhere((node) => node['id'] == id);
}

void main() {
  setUpAll(initPtBr);

  group('a number typed in Brazil', () {
    test('reads the comma as decimals and a dot between thousands', () {
      const cases = <String, double?>{
        '5500': 5500,
        '5.500': 5500,
        '5500,5': 5500.5,
        '5.500,5': 5500.5,
        '1.234.567': 1234567,
        '1,5': 1.5,
        '0,75': 0.75,
        ' 3000 ': 3000,
        '3 000': 3000,
        // A dot that is not between groups of three digits is a decimal mark.
        '1.5': 1.5,
        '12.25': 12.25,
        '0.750': 0.75,
        '1.2345': 1.2345,
        '': null,
        '  ': null,
        'abc': null,
        '5,5,5': null,
        '1.234,5': 1234.5,
        '12.345,6': 12345.6,
        ',5': 0.5,
        // The American way is not read: it would be 1,2345 by mistake.
        '1,234.5': null,
        '1,5.5': null,
        '1.5,5': null,
        '12.34,5': null,
        '0,5.': null,
      };
      cases.forEach((text, expected) {
        expect(parseLocalizedNumber(text), expected, reason: '"$text"');
      });
    });

    test('a field filled with a number reads back as the same number', () {
      for (final value in [0, 1, 750, 3000, 5500, 5500.5, 2.4, 123.456, 0.75]) {
        final text = plainNumberText(value);
        expect(text, isNot(contains('.')), reason: '$value as "$text"');
        expect(parseLocalizedNumber(text), value.toDouble(), reason: text);
      }
      expect(plainNumberText(5500.0), '5500');
      expect(plainNumberText(2.4), '2,4');
    });
  });

  group('the circuit form keeps the numbers it opens with', () {
    testWidgets(
      '5.500 W and 3.000 A, saved without typing, stay as they were',
      (tester) async {
        final api = await _open(tester, diagram: _withShower());
        await _openCircuitEditor(tester);
        await tester.tap(find.byTooltip('Editar circuito').at(2));
        await _slide(tester);

        // The fields start from what is registered, with no thousands mark.
        expect(find.widgetWithText(TextField, 'Chuveiro'), findsOneWidget);
        expect(find.widgetWithText(TextField, '5500'), findsOneWidget);
        expect(find.widgetWithText(TextField, '25,5'), findsOneWidget);
        expect(find.widgetWithText(TextField, '32'), findsOneWidget);
        expect(find.widgetWithText(TextField, '3000'), findsOneWidget);
        expect(find.widgetWithText(TextField, '3.000'), findsNothing);

        await tester.tap(find.text('Concluir'));
        await _slide(tester);
        await _save(tester);

        final shower = _node(api, 'circ-3');
        expect(shower['label'], 'Chuveiro');
        expect(shower['properties'], {
          'inverter_id': 1,
          'circuit_number': 'C03',
          'phase_count': 1,
          'installed_power_w': 5500.0,
          'average_current_a': 25.5,
          'breaker_rating_a': 32.0,
          'breaker_interrupting_capacity_ka': 3.0,
          'voltage_v': 127.0,
          'voltage_source': 'inverter_telemetry',
          'voltage_captured_at_epoch': (systemServerTime - 4).round(),
        });
        // The other circuits were not touched.
        final before = _withShower();
        final ids = ['circ-1', 'circ-2'];
        final sent = (api.drafts.single.topology['nodes'] as List)
            .cast<Map<String, dynamic>>();
        final original =
            ((before['draft'] as Map)['topology'] as Map)['nodes'] as List;
        for (final id in ids) {
          expect(
            jsonEncode(sent.singleWhere((n) => n['id'] == id)),
            jsonEncode(original.singleWhere((n) => (n as Map)['id'] == id)),
          );
        }
        await disposeScreen(tester);
      },
    );

    testWidgets('an interruption of 750 A is kept too', (tester) async {
      final api = await _open(tester);
      await _openCircuitEditor(tester);
      await tester.tap(find.byTooltip('Editar circuito').first);
      await _slide(tester);
      expect(find.widgetWithText(TextField, '750'), findsOneWidget);
      await tester.tap(find.text('Concluir'));
      await _slide(tester);
      await _save(tester);
      expect(
        _node(api, 'circ-1')['properties']['breaker_interrupting_capacity_ka'],
        0.75,
      );
      await disposeScreen(tester);
    });

    // power, current, breaker, interruption as typed -> as sent.
    const typed =
        <(String, String, String, String, double, double, double, double)>[
          ('5500', '25', '32', '3000', 5500, 25, 32, 3),
          ('5.500', '25,5', '32', '3.000', 5500, 25.5, 32, 3),
          ('5500,5', '1,5', '1.000', '4.500,5', 5500.5, 1.5, 1000, 4.5005),
          ('1,5', '1.5', '25', '0,75', 1.5, 1.5, 25, 0.00075),
        ];
    for (final (
          power,
          current,
          breaker,
          interrupt,
          wantPower,
          wantCurrent,
          wantBreaker,
          wantInterrupt,
        )
        in typed) {
      testWidgets('typed "$power", "$current", "$breaker", "$interrupt"', (
        tester,
      ) async {
        final api = await _open(tester);
        await _openCircuitEditor(tester);
        await tester.tap(find.text('Adicionar'));
        await _slide(tester);
        await tester.enterText(find.widgetWithText(TextField, 'Nome'), 'Teste');
        await tester.enterText(
          find.widgetWithText(TextField, 'Potência estimada (W)'),
          power,
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Corrente média estimada (A)'),
          current,
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Corrente nominal do disjuntor (A)'),
          breaker,
        );
        await tester.enterText(
          find.widgetWithText(TextField, 'Capacidade de interrupção (A)'),
          interrupt,
        );
        await tester.tap(find.text('Concluir'));
        await _slide(tester);
        await _save(tester);

        final nodes = (api.drafts.single.topology['nodes'] as List)
            .cast<Map<String, dynamic>>();
        final properties = nodes.last['properties'] as Map<String, dynamic>;
        expect(properties['installed_power_w'], closeTo(wantPower, 1e-9));
        expect(properties['average_current_a'], closeTo(wantCurrent, 1e-9));
        expect(properties['breaker_rating_a'], closeTo(wantBreaker, 1e-9));
        expect(
          properties['breaker_interrupting_capacity_ka'],
          closeTo(wantInterrupt, 1e-9),
        );
        await disposeScreen(tester);
      });
    }

    testWidgets('a field left empty is not sent', (tester) async {
      final api = await _open(tester);
      await _openCircuitEditor(tester);
      await tester.tap(find.text('Adicionar'));
      await _slide(tester);
      await tester.enterText(find.widgetWithText(TextField, 'Nome'), 'Vazio');
      await tester.tap(find.text('Concluir'));
      await _slide(tester);
      await _save(tester);
      final nodes = (api.drafts.single.topology['nodes'] as List)
          .cast<Map<String, dynamic>>();
      final properties = nodes.last['properties'] as Map<String, dynamic>;
      expect(properties.containsKey('installed_power_w'), isFalse);
      expect(
        properties.containsKey('breaker_interrupting_capacity_ka'),
        isFalse,
      );
      await disposeScreen(tester);
    });
  });

  group('the settings editor and the confirmation, in words', () {
    // What the inverter itself says for each choice (as the server sends it).
    const real = <String, List<(int, String)>>{
      'output_priority': [
        (0, 'Rede > FV > Bateria (USB)'),
        (1, 'FV > Rede > Bateria (SUB)'),
        (2, 'FV > Bateria > Rede (SBU)'),
      ],
      'charging_priority': [
        (0, 'FV primeiro (CSO)'),
        (1, 'FV e rede (SNU)'),
        (2, 'Somente FV (OSO)'),
      ],
      'application_mode': [(0, 'Ampla (APL)'), (1, 'Restrita (UPS)')],
      'battery_type': [
        (0, 'AGM'),
        (1, 'Chumbo aberta'),
        (2, 'Personalizado'),
        (3, 'Lítio LiFePO4'),
      ],
      'output_frequency': [(0, '50 Hz'), (1, '60 Hz')],
      'buzzer': [(0, 'Desativado'), (1, 'Ativado')],
    };
    final jargon = RegExp(r'\b(SOC|FV|BMS|SBU|SUB|USB|CSO|SNU|OSO|APL|UPS)\b');

    test('every choice has words and, apart, what the inverter calls it', () {
      real.forEach((key, options) {
        for (final (code, label) in options) {
          final option = plainOption(key, {'code': code, 'label': label});
          expect(option.words, isNotEmpty, reason: '$key $label');
          // The words carry none of the inverter's shorthand.
          expect(jargon.hasMatch(option.words), isFalse, reason: option.words);
          final hasCode = RegExp(r'\([A-Z]{3}\)$').hasMatch(label);
          if (hasCode) {
            // Its code, as the inverter shows it, is never lost.
            final code = RegExp(r'\(([A-Z]{3})\)$').firstMatch(label)!.group(1);
            expect(option.tag, 'no inversor: $code', reason: '$key $label');
          } else if (option.words != label) {
            expect(option.tag, 'no inversor: $label', reason: '$key $label');
          } else {
            // The words are the inverter's own text.
            expect(option.tag, isNull, reason: '$key $label');
          }
        }
      });
      // The three modes, in words with their code.
      const words = {
        'output_priority': [
          ('Rede, depois solar, depois bateria', 'no inversor: USB'),
          ('Solar, depois rede, depois bateria', 'no inversor: SUB'),
          ('Solar, depois bateria, depois rede', 'no inversor: SBU'),
        ],
        'charging_priority': [
          ('Solar primeiro, rede se faltar', 'no inversor: CSO'),
          ('Solar e rede', 'no inversor: SNU'),
          ('Somente solar', 'no inversor: OSO'),
        ],
      };
      words.forEach((key, expected) {
        for (var i = 0; i < expected.length; i++) {
          final (text, tag) = expected[i];
          final option = plainOption(key, {
            'code': i,
            'label': real[key]![i].$2,
          });
          expect(option.words, text);
          expect(option.tag, tag);
        }
      });
    });

    test('the shorthand of a text from the server becomes words', () {
      expect(
        plainApiText('Interromper descarga abaixo de (SOC)'),
        'Interromper descarga abaixo de (carga)',
      );
      expect(plainApiText('FV > Rede'), 'solar > Rede');
      expect(plainApiText('Carga do BMS'), 'Carga do sistema da bateria');
      // Words that only look like it stay.
      expect(plainApiText('Fonte FVX'), 'Fonte FVX');
    });

    testWidgets('each choice of a list shows its words and its code', (
      tester,
    ) async {
      await _open(tester, tab: 'Detalhes');
      for (final (setting, labels) in [
        (
          'Prioridade de fornecimento',
          [
            ('Rede, depois solar, depois bateria', 'no inversor: USB'),
            ('Solar, depois rede, depois bateria', 'no inversor: SUB'),
            ('Solar, depois bateria, depois rede', 'no inversor: SBU'),
          ],
        ),
        (
          'Fontes permitidas para carregar',
          [
            ('Solar primeiro, rede se faltar', 'no inversor: CSO'),
            ('Solar e rede', 'no inversor: SNU'),
            ('Somente solar', 'no inversor: OSO'),
          ],
        ),
      ]) {
        await tester.tap(find.textContaining(setting).first);
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(find.byType(DropdownButtonFormField<int>).last);
        await _slide(tester);
        for (final (words, tag) in labels) {
          expect(find.text(words), findsWidgets, reason: words);
          expect(find.text(tag), findsWidgets, reason: tag);
        }
        // Nothing of the inverter's shorthand is the highlighted text.
        expect(find.textContaining('FV'), findsNothing);
        // Close the list and the editor.
        await tester.tap(find.text(labels.first.$1).last);
        await _slide(tester);
        await tester.tap(find.text('Cancelar'));
        await _slide(tester);
      }
      await disposeScreen(tester);
    });

    testWidgets('the editor says the current choice in words, with its code', (
      tester,
    ) async {
      await _open(tester, tab: 'Detalhes');
      await tester.tap(find.textContaining('Prioridade de fornecimento').first);
      await tester.pump(const Duration(milliseconds: 400));
      expect(
        find.text('Atual: Solar, depois bateria, depois rede'),
        findsOneWidget,
      );
      expect(find.text('no inversor: SBU'), findsWidgets);
      await disposeScreen(tester);
    });

    testWidgets('the confirmation puts the words first and the codes apart, '
        'and sends the same code', (tester) async {
      final api = await _open(tester, tab: 'Detalhes');
      await tester.tap(find.textContaining('Prioridade de fornecimento').first);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byType(DropdownButtonFormField<int>).last);
      await _slide(tester);
      await tester.tap(find.text('Solar, depois rede, depois bateria').last);
      await _slide(tester);
      await tester.tap(find.text('Continuar'));
      await _slide(tester);

      expect(find.text('Confirmar alteração'), findsOneWidget);
      expect(
        find.text(
          'Solar, depois bateria, depois rede  →  '
          'Solar, depois rede, depois bateria',
        ),
        findsOneWidget,
      );
      expect(
        find.text('no inversor: SBU  →  no inversor: SUB'),
        findsOneWidget,
      );
      // None of the shorthand is left in the confirmation.
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.textContaining('FV'),
        ),
        findsNothing,
      );
      await tester.tap(find.text('Alterar'));
      await settleSystem(tester);
      expect(api.settingRequests, hasLength(1));
      expect(api.settingRequests.single.key, 'output_priority');
      expect(api.settingRequests.single.value, 1);
      await disposeScreen(tester);
    });

    testWidgets('a name with "SOC" is written with "carga" in the editor and '
        'the confirmation', (tester) async {
      final api = await _open(tester, tab: 'Detalhes');
      await tester.tap(
        find.textContaining('Interromper descarga abaixo de (carga)').first,
      );
      await tester.pump(const Duration(milliseconds: 400));
      // The title of the editor.
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Interromper descarga abaixo de (carga)'),
        ),
        findsOneWidget,
      );
      await tester.enterText(find.byType(TextField), '40');
      await tester.tap(find.text('Continuar'));
      await _slide(tester);
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Interromper descarga abaixo de (carga)'),
        ),
        findsOneWidget,
      );
      expect(find.text('20 %  →  40 %'), findsOneWidget);
      expect(find.textContaining('SOC'), findsNothing);
      await tester.tap(find.text('Alterar'));
      await settleSystem(tester);
      expect(api.settingRequests.single.key, 'soc_cutoff_percent');
      expect(api.settingRequests.single.value, 40);
      await disposeScreen(tester);
    });

    testWidgets('a number is confirmed as before, with no code line', (
      tester,
    ) async {
      await _open(tester, tab: 'Detalhes');
      await tester.tap(find.textContaining('Limite total de carga').first);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.enterText(find.byType(TextField), '40');
      await tester.tap(find.text('Continuar'));
      await _slide(tester);
      expect(find.text('60 A  →  40 A'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.textContaining('no inversor'),
        ),
        findsNothing,
      );
      await disposeScreen(tester);
    });

    testWidgets('long words fit a phone 360 px wide, in both themes', (
      tester,
    ) async {
      useSystemPhone(tester, width: 360);
      final api = FakeSystemApi(
        dashboardData: systemDashboard([systemInverter()]),
        diagramData: systemDiagram(),
      );
      await tester.pumpWidget(systemApp(api, child: const SystemScreen()));
      await settleSystem(tester);
      await openTab(tester, 'Detalhes');
      await settleSystem(tester);
      await tester.tap(find.textContaining('Prioridade de fornecimento').first);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byType(DropdownButtonFormField<int>).last);
      await _slide(tester);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Solar, depois rede, depois bateria').last);
      await _slide(tester);
      await tester.tap(find.text('Continuar'));
      await _slide(tester);
      expect(tester.takeException(), isNull);
      await disposeScreen(tester);
    });
  });
}
