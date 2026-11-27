import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/core/theme/app_theme.dart';
import 'package:moebios_mobile/features/advisor/advisor_models.dart';
import 'package:moebios_mobile/features/advisor/advisor_section.dart';

import 'support.dart';

Widget _section(
  String? name, {
  ThemeData? theme,
  Map<String, dynamic>? patch,
  bool above = false,
}) {
  Advisories? advisories;
  if (name != null) {
    final json = fixture(name);
    patch?.forEach((key, value) => json[key] = value);
    advisories = Advisories.fromJson(json);
  }
  return MaterialApp(
    theme: theme ?? AppTheme.light(),
    home: Scaffold(
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: AdvisorSection(advisories: advisories, summaryAbove: above),
      ),
    ),
  );
}

const _jargon = ['SoC', 'BMS', 'bypass', 'Bypass', 'kWp', 'MPPT', 'SUB'];

void _noJargon(WidgetTester tester) {
  for (final text in tester.widgetList<Text>(find.byType(Text))) {
    final value = text.data ?? text.textSpan?.toPlainText() ?? '';
    for (final word in _jargon) {
      expect(value, isNot(contains(word)), reason: value);
    }
  }
}

void main() {
  setUpAll(initPtBr);

  testWidgets('nothing to say: no block, no empty frame', (tester) async {
    useNarrowPhone(tester);
    addTearDown(tester.view.reset);
    for (final name in [null, 'advisories_none.json']) {
      await tester.pumpWidget(_section(name));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('AVISOS DO MOMENTO'), findsNothing);
      expect(find.byKey(const ValueKey('advisories')), findsNothing);
      expect(tester.getSize(find.byType(AdvisorSection)).height, 0);
    }
    // The server could not build them: still nothing, never an error.
    await tester.pumpWidget(
      _section(
        'advisories_ok.json',
        patch: {'status': 'unavailable', 'inverters': []},
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('AVISOS DO MOMENTO'), findsNothing);
  });

  testWidgets('everything fine takes little room: one line and one notice', (
    tester,
  ) async {
    useNarrowPhone(tester);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_section('advisories_ok.json'));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('AVISOS DO MOMENTO'), findsOneWidget);
    expect(find.text('Tudo certo'), findsOneWidget);
    expect(
      find.text(
        'Rede presente. Inversor A com bateria em 77%; '
        'Inversor B com bateria em 100%.',
      ),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
    expect(find.text('URGENTE'), findsNothing);
    expect(find.text('ATENÇÃO'), findsNothing);

    // The usual notice is the server's text, as it came.
    expect(
      find.textContaining('O consumo do Inversor A está em cerca de 2.130 W'),
      findsOneWidget,
    );
    // The rest waits behind "Ver mais".
    expect(find.textContaining('Amanhã deve ser chuvoso'), findsNothing);
    expect(find.text('Ver mais 2 avisos'), findsOneWidget);

    await tester.tap(find.text('Ver mais 2 avisos'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Amanhã deve ser chuvoso'), findsNWidgets(2));
    // The card that does not carry the inverter in its title says which one.
    expect(find.text('Inversor A'), findsOneWidget);
    expect(find.text('Inversor B'), findsOneWidget);
    expect(find.text('Mostrar menos'), findsOneWidget);

    await tester.tap(find.text('Mostrar menos'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Amanhã deve ser chuvoso'), findsNothing);
    _noJargon(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('attention: a banner with a word and an icon, not only color', (
    tester,
  ) async {
    useNarrowPhone(tester);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_section('advisories_attention.json'));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('ATENÇÃO'), findsOneWidget);
    expect(find.byIcon(Icons.warning_amber_rounded), findsWidgets);
    expect(find.text('Rede fora: Inversor A'), findsWidgets);
    expect(
      find.textContaining('A rede caiu às 14:22. No consumo de agora (550 W)'),
      findsOneWidget,
      reason: 'the banner text; the same card is not listed twice',
    );
    // A warning is always listed, with its own label and the server text.
    expect(find.text('Gerador: Inversor A'), findsOneWidget);
    expect(find.text('Vale deixar preparado'), findsOneWidget);
    expect(
      find.textContaining('Um gerador de pelo menos 1.500 W'),
      findsOneWidget,
    );
    _noJargon(tester);
  });

  testWidgets('urgent: loud banner, goals to reduce, generator advice', (
    tester,
  ) async {
    useNarrowPhone(tester, height: 4000);
    addTearDown(tester.view.reset);
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_section('advisories_outage.json'));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('URGENTE'), findsOneWidget);
    expect(find.byIcon(Icons.error_rounded), findsWidgets);
    expect(find.text('Rede fora: Inversor B'), findsOneWidget);
    expect(
      find.textContaining('Inversor B: A rede caiu às 14:22.'),
      findsOneWidget,
    );

    // Generator of the inverter with the worst news first, with its level.
    expect(find.text('Recomendado'), findsOneWidget);
    expect(find.text('Vale deixar preparado'), findsOneWidget);

    // Reduce consumption: the numbers that matter, the server's sentences.
    expect(find.text('Reduzir o consumo: Inversor B'), findsOneWidget);
    expect(find.text('170 W'), findsOneWidget);
    expect(find.text('1.520 W'), findsOneWidget);
    expect(find.text('Até o amanhecer'), findsOneWidget);
    expect(find.text('Bateria dura o dobro'), findsOneWidget);
    expect(
      find.text(
        'Se baixar o consumo para cerca de 170 W, a bateria chega até o '
        'amanhecer (~04:59).',
      ),
      findsOneWidget,
    );
    expect(
      find.text(
        'Para a bateria durar o dobro (cerca de 1 h, até ~21:23), baixe o '
        'consumo para cerca de 1.520 W.',
      ),
      findsOneWidget,
    );
    expect(find.text('A bateria dura até 05:31 da madrugada.'), findsOneWidget);
    expect(
      find.textContaining('Chuveiro, forno e ar-condicionado'),
      findsOneWidget,
    );

    // One sentence per card for the screen reader.
    final banner = tester.getSemantics(
      find.byKey(const ValueKey('advisory-summary')),
    );
    expect(banner.label, startsWith('urgente. Rede fora: Inversor B.'));
    final generator = tester.getSemantics(
      find.byKey(const ValueKey('advisory-2-generator')),
    );
    expect(generator.label, startsWith('Urgente. Gerador: Inversor B.'));
    expect(generator.label, contains('Recomendado'));

    _noJargon(tester);
    expect(tester.takeException(), isNull);
    handle.dispose();
  });

  testWidgets('a stale sun forecast is admitted, a fresh one stays quiet', (
    tester,
  ) async {
    useNarrowPhone(tester);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_section('advisories_ok.json'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('Previsão de sol atualizada'), findsNothing);

    await tester.pumpWidget(
      _section(
        'advisories_ok.json',
        patch: {
          'forecast': {
            'available': true,
            'stale': true,
            'message': 'Previsão de sol de 10:02; não deu para atualizar.',
          },
        },
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      find.text('Previsão de sol de 10:02; não deu para atualizar.'),
      findsOneWidget,
    );
  });

  for (final dark in [false, true]) {
    testWidgets('urgent block builds in the ${dark ? 'dark' : 'light'} theme', (
      tester,
    ) async {
      useNarrowPhone(tester, height: 4000);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _section(
          'advisories_outage_late.json',
          theme: dark ? AppTheme.dark() : AppTheme.light(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('URGENTE'), findsOneWidget);
      expect(find.text('Ver mais 1 aviso'), findsOneWidget);
      await tester.tap(find.text('Ver mais 1 aviso'));
      await tester.pumpAndSettle();
      expect(find.text('470 W'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  group('with the summary already on the top of the screen', () {
    testWidgets('it is not said again, nor is the card it came from', (
      tester,
    ) async {
      useNarrowPhone(tester, height: 4000);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_section('advisories_outage.json', above: true));
      await tester.pumpAndSettle();

      expect(find.text('AVISOS DO MOMENTO'), findsOneWidget);
      expect(find.byKey(const ValueKey('advisory-summary')), findsNothing);
      expect(find.text('URGENTE'), findsNothing);
      expect(
        find.text('Rede fora: Inversor B'),
        findsNothing,
        reason: 'that card is the summary',
      );
      expect(
        find.textContaining('Inversor B: A rede caiu às 14:22.'),
        findsNothing,
      );
      // The rest of the notices are all there.
      expect(find.text('Gerador: Inversor B'), findsOneWidget);
      expect(find.text('Reduzir o consumo: Inversor B'), findsOneWidget);
      expect(find.text('Gerador: Inversor A'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('nothing left to list: no block at all', (tester) async {
      useNarrowPhone(tester);
      addTearDown(tester.view.reset);
      final json = fixture('advisories_attention.json');
      final inverter = (json['inverters'] as List).first as Map;
      inverter['cards'] = [(inverter['cards'] as List).first];
      await tester.pumpWidget(
        _section(
          'advisories_attention.json',
          above: true,
          patch: {
            'inverters': [inverter],
          },
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('AVISOS DO MOMENTO'), findsNothing);
      expect(tester.getSize(find.byType(AdvisorSection)).height, 0);
    });

    testWidgets('when everything is fine the block keeps its own line', (
      tester,
    ) async {
      useNarrowPhone(tester);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_section('advisories_ok.json', above: true));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Tudo certo'), findsOneWidget);
      expect(find.byKey(const ValueKey('advisory-summary')), findsOneWidget);
    });
  });
}
