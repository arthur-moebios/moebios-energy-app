import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/core/providers.dart';
import 'package:moebios_mobile/features/reports/modes/mode_models.dart';
import 'package:moebios_mobile/features/reports/modes/mode_prefs.dart';
import 'package:moebios_mobile/features/reports/modes/modes_section.dart';

class _MemoryStore implements ModesPrefsStore {
  final saved = <String, ModesChoice>{};

  @override
  Future<ModesChoice> load(int plantId, int inverterId) async =>
      saved['$plantId-$inverterId'] ?? const ModesChoice();

  @override
  Future<void> save(int plantId, int inverterId, ModesChoice choice) async {
    saved['$plantId-$inverterId'] = choice;
  }
}

ModesReport _fixture(String name) => ModesReport.fromJson(
  jsonDecode(File('test/fixtures/$name').readAsStringSync()),
);

Future<List<ModesQuery>> _pump(
  WidgetTester tester, {
  String off = 'modes_response.json',
  String on = 'modes_response_panels.json',
  _MemoryStore? store,
  double width = 400,
}) async {
  tester.view.physicalSize = Size(width * 2, 20000);
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  final queries = <ModesQuery>[];
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        modesPrefsStoreProvider.overrideWithValue(store ?? _MemoryStore()),
        modesProvider.overrideWith((ref, query) async {
          queries.add(query);
          return _fixture(query.panels > 0 ? on : off);
        }),
      ],
      child: const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ModesSection(plantId: 1, inverterId: 7),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return queries;
}

void main() {
  testWidgets('shows the default pair, its summary and the comparison', (
    tester,
  ) async {
    final queries = await _pump(tester);

    expect(queries.single.panels, 0);
    expect(find.text('Modos de operação'), findsOneWidget);
    expect(find.text('SBU (agora)'), findsOneWidget);
    expect(find.text('SUB'), findsWidgets);
    expect(
      find.textContaining('trocar de SBU para SUB gastaria +2,3 kWh/dia'),
      findsOneWidget,
    );
    expect(find.text('Se faltar às 18h'), findsOneWidget);
    expect(find.text('REDE'), findsOneWidget);
    expect(find.text('Rede por dia (total)'), findsOneWidget);
    // SBU is the unique winner on grid use: delta chip with minus sign.
    expect(find.text('−2,3 kWh/dia'), findsOneWidget);
    expect(find.text('Quem atende a casa, por dia'), findsOneWidget);
    expect(find.text('Carga da bateria em 3 dias de rotina'), findsOneWidget);
    expect(
      find.textContaining('estimativa feita com o dia médio'),
      findsOneWidget,
    );
    // The third scenario only appears after "Ver todos os modos".
    expect(find.text('Vida até 80%'), findsOneWidget);
    await tester.ensureVisible(find.text('Ver todos os modos'));
    await tester.tap(find.text('Ver todos os modos'));
    await tester.pumpAndSettle();
    expect(find.text('Ocultar os outros modos'), findsOneWidget);
    expect(find.text('Rede por dia'), findsNWidgets(3));
  });

  testWidgets('choosing another scenario updates the summary and is saved', (
    tester,
  ) async {
    final store = _MemoryStore();
    await _pump(tester, store: store);

    await tester.ensureVisible(find.text('SUB').first);
    await tester.tap(find.byType(InputDecorator).last);
    await tester.pumpAndSettle();
    expect(find.text('Hoje (sem placas)'), findsOneWidget);
    await tester.tap(find.text('UTI'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Resumo SBU para UTI'), findsOneWidget);
    expect(store.saved['1-7']?.b, 'uti');
    expect(store.saved['1-7']?.a, 'sbu');
  });

  testWidgets('solar toggle prefills the count and debounces +/-', (
    tester,
  ) async {
    final store = _MemoryStore();
    final queries = await _pump(tester, store: store);
    expect(find.text('Potência de cada placa'), findsNothing);

    await tester.ensureVisible(find.byType(Switch));
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();

    expect(queries.last.panels, 8);
    expect(find.text('Potência de cada placa'), findsOneWidget);
    expect(find.text('8'), findsOneWidget);
    expect(find.text('Com 8 placas'), findsNothing); // only inside the picker
    expect(
      find.textContaining('3,68 kWp com placas de 460 Wp'),
      findsOneWidget,
    );
    expect(store.saved['1-7']?.solar, isTrue);

    final before = queries.length;
    await tester.tap(find.byTooltip('Mais uma placa'));
    await tester.tap(find.byTooltip('Mais uma placa'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('10'), findsOneWidget); // shown immediately
    expect(queries.length, before, reason: 'no request before the debounce');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(queries.length, before + 1);
    expect(queries.last.panels, 10);
    expect(store.saved['1-7']?.count, 10);

    // Turning it off goes back to panels=0 (scenarios without panels).
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(queries.last.panels, 0);
    expect(find.text('Potência de cada placa'), findsNothing);
  });

  testWidgets('bank_missing shows the server message and no comparison', (
    tester,
  ) async {
    await _pump(tester, off: 'modes_bank_missing.json');

    expect(find.text('Falta cadastrar as baterias'), findsOneWidget);
    expect(
      find.textContaining('Cadastre as baterias na aba Sistema'),
      findsOneWidget,
    );
    expect(find.text('Comparar'), findsNothing);
    expect(find.byType(Switch), findsNothing);
  });

  for (final width in [360.0, 430.0, 820.0]) {
    testWidgets(
      'lays out without overflow at ${width.toInt()} dp with solar on',
      (tester) async {
        final store = _MemoryStore()
          ..saved['1-7'] = const ModesChoice(solar: true, count: 8);
        await _pump(tester, store: store, width: width);

        expect(find.text('Com base em:'), findsNothing);
        expect(find.text('Comparar'), findsOneWidget);
        await tester.tap(find.text('Ver todos os modos'));
        await tester.pumpAndSettle();
        expect(find.text('Rede por dia'), findsNWidgets(6));
        expect(tester.takeException(), isNull);
      },
    );
  }
}
