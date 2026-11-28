import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/core/theme/app_theme.dart';
import 'package:moebios_mobile/features/advisor/advisor_banner.dart';
import 'package:moebios_mobile/features/advisor/advisor_models.dart';

import 'support.dart';

Advisories _load(String name, {void Function(Map<String, dynamic>)? patch}) {
  final json = fixture(name);
  patch?.call(json);
  return Advisories.fromJson(json);
}

Widget _banner(
  Advisories advisories, {
  VoidCallback? onTap,
  ThemeData? theme,
  double textScale = 1,
}) => MaterialApp(
  theme: theme ?? AppTheme.light(),
  home: MediaQuery(
    data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
    child: Scaffold(
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: AdvisorTopBanner(advisories: advisories, onTap: onTap),
      ),
    ),
  ),
);

void main() {
  setUpAll(initPtBr);

  testWidgets('everything fine: nothing on the top', (tester) async {
    useNarrowPhone(tester);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_banner(_load('advisories_ok.json'), onTap: () {}));
    expect(find.byKey(const ValueKey('advisory-banner')), findsNothing);
    expect(find.text('Tudo certo'), findsNothing);
    expect(tester.getSize(find.byType(AdvisorTopBanner)).height, 0);
  });

  testWidgets('a plant without battery inverters: nothing either', (
    tester,
  ) async {
    useNarrowPhone(tester);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_banner(_load('advisories_none.json')));
    expect(find.byKey(const ValueKey('advisory-banner')), findsNothing);
  });

  testWidgets('attention: icon, the word, the title and three lines', (
    tester,
  ) async {
    useNarrowPhone(tester);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _banner(_load('advisories_attention.json'), onTap: () {}),
    );

    expect(find.text('ATENÇÃO'), findsOneWidget);
    expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
    expect(find.text('Rede fora: Inversor A'), findsOneWidget);
    // The sentence of the server, without the inverter the title already says.
    final text = tester.widget<Text>(
      find.textContaining('A rede caiu às 14:22. No consumo de agora (550 W)'),
    );
    expect(text.data, startsWith('A rede caiu às 14:22.'));
    expect(text.maxLines, 3);
    expect(find.textContaining('Inversor A: A rede caiu'), findsNothing);
    expect(find.byIcon(Icons.keyboard_arrow_down_rounded), findsOneWidget);
  });

  testWidgets('a text that needs three lines is not cut at two', (
    tester,
  ) async {
    useNarrowPhone(tester);
    addTearDown(tester.view.reset);
    // About 45 characters: three lines in the width the strip has (the test
    // font draws every letter as wide as it is tall).
    await tester.pumpWidget(
      _banner(
        _load(
          'advisories_attention.json',
          patch: (json) {
            (json['summary'] as Map)['text'] =
                'Inversor A: A rede caiu às 14:22 e volta logo.';
          },
        ),
      ),
    );
    final finder = find.textContaining('A rede caiu às 14:22 e volta logo.');
    final paragraph = tester.renderObject<RenderParagraph>(finder);
    final style = tester.widget<Text>(finder).style!;
    final lines = paragraph.size.height / (style.fontSize! * style.height!);
    expect(lines.round(), 3);
    expect(paragraph.didExceedMaxLines, isFalse);
    expect(find.textContaining('…'), findsNothing);
  });

  testWidgets('a long text stops at three lines with an ellipsis', (
    tester,
  ) async {
    useNarrowPhone(tester);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_banner(_load('advisories_attention.json')));
    final finder = find.textContaining('A rede caiu às 14:22. No consumo');
    final paragraph = tester.renderObject<RenderParagraph>(finder);
    final style = tester.widget<Text>(finder).style!;
    expect(paragraph.didExceedMaxLines, isTrue);
    expect(
      (paragraph.size.height / (style.fontSize! * style.height!)).round(),
      3,
    );
  });

  testWidgets('urgent: a louder word and icon', (tester) async {
    useNarrowPhone(tester);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _banner(_load('advisories_outage.json'), onTap: () {}),
    );
    expect(find.text('URGENTE'), findsOneWidget);
    expect(find.byIcon(Icons.error_rounded), findsOneWidget);
    expect(find.text('Rede fora: Inversor B'), findsOneWidget);
    expect(find.byIcon(Icons.warning_amber_rounded), findsNothing);
  });

  testWidgets('the name stays when the title does not carry it', (
    tester,
  ) async {
    useNarrowPhone(tester);
    addTearDown(tester.view.reset);
    final advisories = _load(
      'advisories_attention.json',
      patch: (json) {
        (json['summary'] as Map)['title'] = 'Atenção na rede';
      },
    );
    await tester.pumpWidget(_banner(advisories));
    expect(
      find.textContaining('Inversor A: A rede caiu às 14:22.'),
      findsOneWidget,
    );
  });

  testWidgets('touch goes to the block; without a block it is not a button', (
    tester,
  ) async {
    useNarrowPhone(tester);
    addTearDown(tester.view.reset);
    final handle = tester.ensureSemantics();
    var taps = 0;
    await tester.pumpWidget(
      _banner(_load('advisories_outage.json'), onTap: () => taps++),
    );
    await tester.tap(find.byKey(const ValueKey('advisory-banner')));
    expect(taps, 1);
    expect(
      tester.getSemantics(find.byKey(const ValueKey('advisory-banner'))),
      isSemantics(isButton: true, isLiveRegion: true, hasTapAction: true),
    );
    expect(
      tester.getSemantics(find.byKey(const ValueKey('advisory-banner'))).label,
      startsWith('urgente. Rede fora: Inversor B.'),
    );
    expect(
      tester.getSemantics(find.byKey(const ValueKey('advisory-banner'))).label,
      endsWith('Toque para ver os avisos.'),
    );

    await tester.pumpWidget(_banner(_load('advisories_outage.json')));
    expect(find.byIcon(Icons.keyboard_arrow_down_rounded), findsNothing);
    final plain = tester.getSemantics(
      find.byKey(const ValueKey('advisory-banner')),
    );
    expect(plain.label, isNot(contains('Toque')));
    expect(
      plain,
      isNot(isSemantics(isButton: true)),
      reason: 'there is nowhere to go',
    );
    handle.dispose();
  });

  for (final dark in [false, true]) {
    testWidgets('builds in the ${dark ? 'dark' : 'light'} theme, big letters', (
      tester,
    ) async {
      useNarrowPhone(tester, width: 320);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _banner(
          _load('advisories_outage_late.json'),
          onTap: () {},
          theme: dark ? AppTheme.dark() : AppTheme.light(),
          textScale: 1.4,
        ),
      );
      expect(find.text('URGENTE'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
