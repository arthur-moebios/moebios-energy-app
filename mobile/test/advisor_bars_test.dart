import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/core/theme/app_theme.dart';
import 'package:moebios_mobile/features/advisor/advisor_bars.dart';
import 'package:moebios_mobile/features/advisor/advisor_models.dart';
import 'package:moebios_mobile/features/advisor/advisor_section.dart';
import 'package:moebios_mobile/features/live/live_palette.dart';

import 'roboto_support.dart';
import 'support.dart';

/// Invented figures: the shape of the card the server sends.
Map<String, dynamic> _bar(
  String label,
  Object? value,
  String text, [
  Object? tone,
]) => {'label': label, 'value': value, 'text': text, 'tone': ?tone};

Map<String, dynamic> _card({
  String code = 'high_load',
  String title = 'Gastando mais que o normal',
  String text = 'A casa gasta mais do que costuma neste horário.',
  String severity = 'info',
  Object? bars,
  bool withBars = true,
}) => {
  'code': code,
  'severity': severity,
  'icon': 'house',
  'title': title,
  'text': text,
  if (withBars) 'bars': bars,
};

Map<String, dynamic> _advisories(List<Map<String, dynamic>> cards) => {
  'status': 'ok',
  'summary': {'level': 'ok', 'title': 'Tudo certo', 'text': ''},
  'inverters': [
    {
      'inverter_id': 1,
      'name': 'Inversor A',
      'state': {'online': true, 'grid': 'present'},
      'cards': cards,
    },
  ],
};

List<Map<String, dynamic>> get _twoBars => [
  _bar('Agora', 1500, '1.500 W', 'alert'),
  _bar('Normal', 600, '600 W', 'calm'),
];

Widget _screen(
  List<Map<String, dynamic>> cards, {
  ThemeData? theme,
  double textScale = 1,
}) => MaterialApp(
  theme: theme ?? AppTheme.light(),
  home: MediaQuery(
    data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
    child: Scaffold(
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: AdvisorSection(
          advisories: Advisories.fromJson(_advisories(cards)),
        ),
      ),
    ),
  ),
);

Finder _fill(String label) => find.descendant(
  of: find.descendant(
    of: find.byKey(ValueKey('advisory-bar-$label')),
    matching: find.byType(FractionallySizedBox),
  ),
  matching: find.byType(DecoratedBox),
);

Finder _trackOf(String label) => find.descendant(
  of: find.byKey(ValueKey('advisory-bar-$label')),
  matching: find.byType(ClipRRect),
);

Color _colorOf(WidgetTester tester, Finder fill) =>
    ((tester.widget<DecoratedBox>(fill).decoration) as BoxDecoration).color!;

void main() {
  setUpAll(() async {
    await initPtBr();
    await loadRoboto();
  });

  group('reading the bars of a card', () {
    test('two good bars: label, number, text as it came, tone', () {
      final card = AdvisoryCard.fromJson(_card(bars: _twoBars));
      expect(card.bars, hasLength(2));
      expect(card.bars[0].label, 'Agora');
      expect(card.bars[0].value, 1500);
      expect(card.bars[0].text, '1.500 W');
      expect(card.bars[0].tone, AdvisoryBarTone.alert);
      expect(card.bars[1].label, 'Normal');
      expect(card.bars[1].value, 600);
      expect(card.bars[1].text, '600 W');
      expect(card.bars[1].tone, AdvisoryBarTone.calm);
      expect(card.bars[0].spoken, 'Agora: 1.500 W');
    });

    test('a card without the field has none, and nothing else changes', () {
      final card = AdvisoryCard.fromJson(_card(withBars: false));
      expect(card.bars, isEmpty);
      expect(card.code, 'high_load');
      expect(card.title, 'Gastando mais que o normal');
      expect(card.text, startsWith('A casa gasta mais'));
    });

    test('a field that is not a list is ignored', () {
      for (final junk in <Object?>[
        null,
        'Agora 1500',
        42,
        true,
        {'label': 'Agora', 'value': 1, 'text': '1 W'},
      ]) {
        expect(
          AdvisoryCard.fromJson(_card(bars: junk)).bars,
          isEmpty,
          reason: '$junk',
        );
      }
    });

    test('a bad item is dropped, the good ones stay', () {
      final card = AdvisoryCard.fromJson(
        _card(
          bars: [
            'not an object',
            null,
            42,
            _bar('Sem número', null, '— W'),
            _bar('Texto', 'muito', '— W'),
            _bar('Negativo', -5, '-5 W'),
            _bar('Não é número', double.nan, 'nan'),
            _bar('Infinito', double.infinity, 'inf'),
            _bar('', 100, '100 W'),
            _bar('Sem texto', 100, ''),
            {'label': 'Sem value', 'text': '1 W'},
            _bar('Agora', 1500, '1.500 W', 'alert'),
            _bar('Normal', 600, '600 W', 'calm'),
          ],
        ),
      );
      expect(card.bars.map((bar) => bar.label), ['Agora', 'Normal']);
    });

    test('with no usable item there are no bars', () {
      expect(
        AdvisoryCard.fromJson(
          _card(bars: [_bar('x', -1, 'x'), 'y', const <String, dynamic>{}]),
        ).bars,
        isEmpty,
      );
      expect(AdvisoryCard.fromJson(_card(bars: const [])).bars, isEmpty);
    });

    test('one usable item is enough; zero is a valid value', () {
      final card = AdvisoryCard.fromJson(
        _card(bars: [_bar('Agora', 0, '0 W'), 'x']),
      );
      expect(card.bars, hasLength(1));
      expect(card.bars.single.value, 0);
    });

    test('an unknown or missing tone is calm; a number as text is fine', () {
      final card = AdvisoryCard.fromJson(
        _card(
          bars: [
            _bar('A', 1, '1 W', 'loud'),
            _bar('B', '2.5', '2,5 W'),
            _bar('C', 3, '3 W', 7),
          ],
        ),
      );
      expect(
        card.bars.map((bar) => bar.tone),
        everyElement(AdvisoryBarTone.calm),
      );
      expect(card.bars[1].value, 2.5);
    });

    test('no more than four, whatever comes', () {
      final many = [for (var i = 1; i <= 9; i++) _bar('B$i', i, '$i W')];
      expect(
        AdvisoryCard.fromJson(_card(bars: many)).bars.map((bar) => bar.label),
        ['B1', 'B2', 'B3', 'B4'],
      );
    });

    test('it takes no part in the code of the card', () {
      for (final code in ['high_load', 'reduce_consumption', 'anything', '']) {
        expect(
          AdvisoryCard.fromJson(_card(code: code, bars: _twoBars)).bars,
          hasLength(2),
          reason: 'code "$code"',
        );
      }
    });
  });

  group('the bars on the screen', () {
    testWidgets('two bars under the text: label, bar, value as it came', (
      tester,
    ) async {
      useNarrowPhone(tester);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_screen([_card(bars: _twoBars)]));
      await tester.pump();

      expect(find.byType(AdvisoryBars), findsOneWidget);
      expect(find.text('Agora'), findsOneWidget);
      expect(find.text('Normal'), findsOneWidget);
      expect(find.text('1.500 W'), findsOneWidget);
      expect(find.text('600 W'), findsOneWidget);

      // Under the sentence, label on the left and value on the right.
      final sentence = tester.getRect(
        find.text('A casa gasta mais do que costuma neste horário.'),
      );
      final label = tester.getRect(find.text('Agora'));
      final bar = tester.getRect(_trackOf('Agora'));
      final value = tester.getRect(find.text('1.500 W'));
      expect(label.top, greaterThanOrEqualTo(sentence.bottom));
      expect(label.right, lessThanOrEqualTo(bar.left));
      expect(bar.right, lessThanOrEqualTo(value.left));
      // And the two bars are stacked, with the same track.
      final second = tester.getRect(_trackOf('Normal'));
      expect(second.top, greaterThan(bar.bottom));
      expect(second.left, bar.left);
      expect(second.width, bar.width);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the length follows the value; the biggest fills the track', (
      tester,
    ) async {
      useNarrowPhone(tester);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_screen([_card(bars: _twoBars)]));
      await tester.pump();

      final track = tester.getSize(_trackOf('Agora')).width;
      expect(tester.getSize(_fill('Agora')).width, closeTo(track, 0.01));
      expect(
        tester.getSize(_fill('Normal')).width,
        closeTo(track * 600 / 1500, 0.01),
      );
    });

    testWidgets('the biggest is the biggest wherever it is', (tester) async {
      useNarrowPhone(tester);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _screen([
          _card(
            code: 'save',
            title: 'Onde economizar',
            text: 'A casa parada gasta quase tudo.',
            bars: [
              _bar('Casa parada', 12, '12 kWh', 'alert'),
              _bar('Dia inteiro', 15, '15 kWh', 'calm'),
            ],
          ),
        ]),
      );
      await tester.pump();

      final track = tester.getSize(_trackOf('Dia inteiro')).width;
      expect(tester.getSize(_fill('Dia inteiro')).width, closeTo(track, 0.01));
      expect(
        tester.getSize(_fill('Casa parada')).width,
        closeTo(track * 12 / 15, 0.01),
      );
    });

    testWidgets('a small value is still seen; zero is empty; all zero is '
        'not a division by zero', (tester) async {
      useNarrowPhone(tester);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _screen([
          _card(
            bars: [_bar('Agora', 100000, '100 kW'), _bar('Normal', 1, '1 W')],
          ),
        ]),
      );
      await tester.pump();
      expect(tester.getSize(_fill('Normal')).width, greaterThan(2));

      await tester.pumpWidget(
        _screen([
          _card(bars: [_bar('Agora', 0, '0 W'), _bar('Normal', 0, '0 W')]),
        ]),
      );
      await tester.pump();
      expect(tester.getSize(_fill('Agora')).width, 0);
      expect(tester.takeException(), isNull);
    });

    testWidgets('alert is the red of the alerts, calm the gray-green of the '
        'house, in both themes', (tester) async {
      useNarrowPhone(tester);
      addTearDown(tester.view.reset);
      for (final (theme, palette) in [
        (AppTheme.light(), LivePalette.light),
        (AppTheme.dark(), LivePalette.dark),
      ]) {
        await tester.pumpWidget(_screen([_card(bars: _twoBars)], theme: theme));
        // The theme of the app animates from one to the other.
        await tester.pump(const Duration(milliseconds: 500));
        expect(_colorOf(tester, _fill('Agora')), palette.noGrid);
        expect(_colorOf(tester, _fill('Normal')), palette.home);
      }
      expect(LivePalette.light.noGrid, const Color(0xFFA33529));
      expect(LivePalette.light.home, const Color(0xFF5E7165));
    });

    testWidgets('a screen reader hears "Agora: 1.500 W. Normal: 600 W."', (
      tester,
    ) async {
      useNarrowPhone(tester);
      addTearDown(tester.view.reset);
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(_screen([_card(bars: _twoBars)]));
      await tester.pump();

      final tile = tester.getSemantics(
        find.byKey(const ValueKey('advisory-1-high_load')),
      );
      expect(tile.label, contains('Gastando mais que o normal'));
      expect(tile.label, contains('Agora: 1.500 W. Normal: 600 W'));
      expect(
        AdvisoryBars.spokenOf(
          AdvisoryCard.fromJson(_card(bars: _twoBars)).bars,
        ),
        'Agora: 1.500 W. Normal: 600 W',
      );
      handle.dispose();
    });

    for (final textScale in [1.0, 1.3, 2.0]) {
      testWidgets(
        'nothing is cut on 360 dp with the system font at '
        '$textScale',
        skip: robotoMissing != null,
        (tester) async {
          useNarrowPhone(tester, height: 4000);
          addTearDown(tester.view.reset);
          await tester.pumpWidget(
            _screen([
              _card(bars: _twoBars, severity: 'warning'),
              _card(
                code: 'save',
                severity: 'warning',
                title: 'Onde economizar',
                text: 'A casa parada gasta quase tudo o que o dia pede.',
                bars: [
                  _bar('Casa parada', 12, '12 kWh', 'alert'),
                  _bar('Dia inteiro', 15, '15 kWh', 'calm'),
                ],
              ),
              _card(
                code: 'long',
                severity: 'warning',
                title: 'Rótulos compridos',
                bars: [
                  _bar('Consumo de agora', 1500, '1.500 W', 'alert'),
                  _bar('Consumo normal neste horário', 600, '600 W'),
                ],
              ),
            ], textScale: textScale),
          );
          await tester.pump();

          for (final element
              in find
                  .descendant(
                    of: find.byType(AdvisoryBars),
                    matching: find.byType(Text),
                  )
                  .evaluate()) {
            final paragraph = element.renderObject! as RenderParagraph;
            final text = paragraph.text.toPlainText();
            // Every word is inside the box the text was given: it went on to
            // the next line instead of being cut or running past it. (The
            // space where a line breaks hangs out, and is not a letter.)
            for (final word in RegExp(r'\S+').allMatches(text)) {
              for (final box in paragraph.getBoxesForSelection(
                TextSelection(baseOffset: word.start, extentOffset: word.end),
              )) {
                expect(
                  box.right,
                  lessThanOrEqualTo(paragraph.size.width + 0.5),
                  reason: '"${word.group(0)}" of "$text" runs past its box',
                );
              }
            }
            expect(paragraph.didExceedMaxLines, isFalse, reason: '"$text"');
            expect(
              paragraph.size.width,
              lessThanOrEqualTo(
                tester.getSize(find.byType(AdvisoryBars).first).width * 0.34 +
                    0.5,
              ),
              reason: '"$text" takes more than a third of the line',
            );
          }
          for (final box in find.byType(AdvisoryBars).evaluate()) {
            final bars = tester.getRect(find.byWidget(box.widget));
            final tile = tester.getRect(
              find
                  .ancestor(
                    of: find.byWidget(box.widget),
                    matching: find.byType(Container),
                  )
                  .first,
            );
            expect(tile.contains(bars.topLeft), isTrue);
            expect(
              tile.contains(bars.bottomRight - const Offset(1, 1)),
              isTrue,
            );
          }
          for (final track in [
            _trackOf('Agora'),
            _trackOf('Normal'),
            _trackOf('Casa parada'),
            _trackOf('Dia inteiro'),
            _trackOf('Consumo de agora'),
            _trackOf('Consumo normal neste horário'),
          ]) {
            expect(track, findsOneWidget);
            expect(
              tester.getSize(track).width,
              greaterThan(40),
              reason: 'the bar keeps room at $textScale',
            );
          }
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets('a card without bars is the same as before', (tester) async {
      useNarrowPhone(tester);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_screen([_card(withBars: false)]));
      await tester.pump();
      final plain = tester.getSize(
        find.byKey(const ValueKey('advisory-1-high_load')),
      );
      expect(find.byType(AdvisoryBars), findsNothing);
      expect(find.byKey(const ValueKey('advisory-bars')), findsNothing);
      expect(find.text('Gastando mais que o normal'), findsOneWidget);

      // Bars that cannot be read leave the card exactly as it was.
      await tester.pumpWidget(
        _screen([
          _card(bars: [_bar('x', -1, 'x'), 'y']),
        ]),
      );
      await tester.pump();
      expect(find.byType(AdvisoryBars), findsNothing);
      expect(
        tester.getSize(find.byKey(const ValueKey('advisory-1-high_load'))),
        plain,
      );

      // With bars it only grows, by what the bars need.
      await tester.pumpWidget(_screen([_card(bars: _twoBars)]));
      await tester.pump();
      expect(
        tester
            .getSize(find.byKey(const ValueKey('advisory-1-high_load')))
            .height,
        greaterThan(plain.height + 20),
      );
    });

    testWidgets('the old fixtures show no bars at all', (tester) async {
      useNarrowPhone(tester, height: 4000);
      addTearDown(tester.view.reset);
      for (final name in [
        'advisories_ok.json',
        'advisories_attention.json',
        'advisories_outage.json',
      ]) {
        final advisories = Advisories.fromJson(fixture(name));
        for (final inverter in advisories.inverters) {
          for (final card in inverter.cards) {
            expect(card.bars, isEmpty, reason: '$name ${card.code}');
          }
        }
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: SingleChildScrollView(
                child: AdvisorSection(advisories: advisories),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.byType(AdvisoryBars), findsNothing, reason: name);
      }
    });
  });
}
