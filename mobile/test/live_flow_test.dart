import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/core/theme/app_theme.dart';
import 'package:moebios_mobile/shared/animated_energy_flow.dart';

import 'support.dart';

/// Widths only mean something with real letters: the tests' own font is as
/// wide as it is tall. The Roboto of the Flutter SDK is used when it is there
/// (it is on the machines and runners that have the SDK's material fonts).
List<File> _robotoFiles() {
  final candidates = <String>[
    ?Platform.environment['FLUTTER_ROOT'],
    if (Platform.resolvedExecutable.contains('/bin/cache/'))
      Platform.resolvedExecutable.split('/bin/cache/').first,
  ];
  for (final root in candidates) {
    final files = [
      for (final weight in ['Regular', 'Medium', 'Bold', 'Black', 'Light'])
        File('$root/bin/cache/artifacts/material_fonts/Roboto-$weight.ttf'),
    ];
    if (files.every((file) => file.existsSync())) {
      return files;
    }
  }
  return const [];
}

final _roboto = _robotoFiles();
final _needsRoboto = _roboto.isEmpty ? 'the SDK Roboto font is not here' : null;

Future<void> _loadRoboto() async {
  final loader = FontLoader('Roboto');
  for (final file in _roboto) {
    loader.addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())));
  }
  await loader.load();
}

Map<String, dynamic> _inverter(String name, int index) =>
    ((fixture(name)['inverters'] as List)[index] as Map<String, dynamic>);

/// The flow at the width it has inside an inverter card on a 360 dp phone
/// (20 dp of list margin and 18 dp of card padding on each side).
Widget _flow(
  Map<String, dynamic> inverter, {
  double width = 284,
  double textScale = 1,
  ThemeData? theme,
}) => MaterialApp(
  theme: theme ?? AppTheme.light(),
  home: MediaQuery(
    data: MediaQueryData(
      textScaler: TextScaler.linear(textScale),
      disableAnimations: true,
    ),
    child: Scaffold(
      body: Center(
        child: SizedBox(
          width: width,
          child: AnimatedEnergyFlow(inverter: inverter),
        ),
      ),
    ),
  ),
);

void _noEllipsis(WidgetTester tester) {
  final texts = find.descendant(
    of: find.byType(AnimatedEnergyFlow),
    matching: find.byType(Text),
  );
  expect(texts, findsWidgets);
  for (final element in texts.evaluate()) {
    final paragraph = element.renderObject! as RenderParagraph;
    expect(
      paragraph.didExceedMaxLines,
      isFalse,
      reason: 'cut: "${paragraph.text.toPlainText()}"',
    );
  }
}

/// No corner may run into the inverter in the middle.
void _cornersClearTheInverter(WidgetTester tester, String model) {
  final center = tester.getRect(
    find.ancestor(of: find.text(model), matching: find.byType(Container)).first,
  );
  for (final title in ['SOLAR', 'REDE', 'BATERIA', 'CASA']) {
    final corner = tester.getRect(
      find.ancestor(of: find.text(title), matching: find.byType(Column)).first,
    );
    expect(
      corner.overlaps(center),
      isFalse,
      reason: '$title $corner runs into the inverter $center',
    );
  }
}

/// How many lines a paragraph came to: the different tops of its letters.
int _lineCount(RenderParagraph paragraph) {
  final text = paragraph.text.toPlainText();
  final tops = {
    for (final box in paragraph.getBoxesForSelection(
      TextSelection(baseOffset: 0, extentOffset: text.length),
    ))
      box.top.round(),
  };
  return tops.length;
}

void main() {
  setUpAll(() async {
    await initPtBr();
    if (_roboto.isNotEmpty) {
      await _loadRoboto();
    }
  });

  group('grid down, as the server really reports it', () {
    test('the fixture is the real shape: not available, direction idle', () {
      // GET /dashboard during the outage of 26/11 (register 0x1104: the
      // inverter keeps "idle" as the grid direction when the grid is gone).
      final flow = _inverter('hybrid_dashboard.json', 0)['flow'] as Map;
      expect(flow['grid_available'], isFalse);
      expect(flow['grid_direction'], 'idle');
    });

    testWidgets('the grid node says "Sem rede", not "Rede em espera"', (
      tester,
    ) async {
      useNarrowPhone(tester);
      addTearDown(tester.view.reset);
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(_flow(_inverter('hybrid_dashboard.json', 0)));

      expect(find.text('REDE'), findsOneWidget);
      expect(find.text('Sem rede'), findsOneWidget);
      expect(find.text('Rede em espera'), findsNothing);
      expect(find.byIcon(Icons.power_off_outlined), findsOneWidget);
      expect(
        tester.getSemantics(find.byType(AnimatedEnergyFlow)).value,
        startsWith('Rede: Sem rede.'),
      );
      handle.dispose();
    });

    testWidgets('the same in the dark theme', (tester) async {
      useNarrowPhone(tester);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _flow(_inverter('hybrid_dashboard.json', 1), theme: AppTheme.dark()),
      );
      expect(find.text('Sem rede'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('with the grid back the words are the old ones', (
      tester,
    ) async {
      useNarrowPhone(tester);
      addTearDown(tester.view.reset);
      final inverter = _inverter('live_dashboard_grid.json', 0);
      await tester.pumpWidget(_flow(inverter));
      expect(find.text('Rede alimentando'), findsOneWidget);
      expect(find.text('Sem rede'), findsNothing);

      // Available but not used: the old "em espera".
      (inverter['flow'] as Map)['grid_direction'] = 'idle';
      await tester.pumpWidget(_flow(inverter));
      expect(find.text('Rede em espera'), findsOneWidget);

      (inverter['flow'] as Map)['grid_direction'] = 'exporting';
      await tester.pumpWidget(_flow(inverter));
      expect(find.text('Energia exportada'), findsOneWidget);
    });

    testWidgets('no grid and no flow data stays "Sem leitura"', (tester) async {
      useNarrowPhone(tester);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _flow({
          'name': 'Inversor A',
          'model': 'Felicity IVEM5048-LV',
          'online': false,
        }),
      );
      expect(find.text('Sem rede'), findsNothing);
      expect(find.text('Sem leitura'), findsWidgets);
    });
  });

  group('the battery caption', skip: _needsRoboto, () {
    testWidgets('a confirmed level is only the percentage', (tester) async {
      useNarrowPhone(tester);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_flow(_inverter('live_dashboard_grid.json', 0)));
      expect(find.text('77%'), findsOneWidget);
      expect(find.textContaining('carga'), findsNothing);
      expect(find.textContaining('confirmada'), findsNothing);
      _noEllipsis(tester);
    });

    testWidgets('an estimate says so, in a line of its own', (tester) async {
      useNarrowPhone(tester);
      addTearDown(tester.view.reset);
      final inverter = _inverter('live_dashboard_grid.json', 0);
      (inverter['battery_estimate'] as Map)['soc_is_estimate'] = true;
      await tester.pumpWidget(_flow(inverter));
      expect(find.text('77%'), findsOneWidget);
      expect(find.text('estimativa'), findsOneWidget);
      _noEllipsis(tester);
    });

    testWidgets('a level in validation says so, never cut', (tester) async {
      useNarrowPhone(tester);
      addTearDown(tester.view.reset);
      final inverter = _inverter('live_dashboard_grid.json', 0);
      final estimate = inverter['battery_estimate'] as Map<String, dynamic>;
      estimate['soc_percent'] = null;
      estimate['soc_source'] = null;
      estimate['soc_candidate_percent'] = 77;
      await tester.pumpWidget(_flow(inverter));
      expect(find.text('77%'), findsOneWidget);
      expect(find.text('em validação'), findsOneWidget);
      _noEllipsis(tester);
    });

    testWidgets('without a level the direction is said in words', (
      tester,
    ) async {
      useNarrowPhone(tester);
      addTearDown(tester.view.reset);
      final inverter = _inverter('live_dashboard_grid.json', 0);
      final estimate = inverter['battery_estimate'] as Map<String, dynamic>;
      estimate['soc_percent'] = null;
      estimate['soc_source'] = null;
      estimate['soc_candidate_percent'] = null;
      estimate['soc_main_candidate_percent'] = null;
      await tester.pumpWidget(_flow(inverter));
      expect(find.text('Carregando'), findsOneWidget);
      _noEllipsis(tester);
    });
  });

  group('a 360 dp phone', skip: _needsRoboto, () {
    for (final entry in {
      'grid': 'live_dashboard_grid.json',
      'outage': 'hybrid_dashboard.json',
    }.entries) {
      testWidgets('${entry.key}: nothing cut, nothing on the inverter', (
        tester,
      ) async {
        useNarrowPhone(tester);
        addTearDown(tester.view.reset);
        final inverter = _inverter(entry.value, 0);
        await tester.pumpWidget(_flow(inverter));
        _noEllipsis(tester);
        _cornersClearTheInverter(tester, inverter['model'] as String);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('the longest captions, large letters: still readable', (
      tester,
    ) async {
      useNarrowPhone(tester);
      addTearDown(tester.view.reset);
      final inverter = _inverter('live_dashboard_grid.json', 0);
      final estimate = inverter['battery_estimate'] as Map<String, dynamic>;
      estimate['soc_percent'] = null;
      estimate['soc_source'] = null;
      estimate['soc_candidate_percent'] = 77;
      (inverter['flow'] as Map)['grid_direction'] = 'idle';
      await tester.pumpWidget(_flow(inverter, textScale: 1.3));
      _noEllipsis(tester);
      _cornersClearTheInverter(tester, inverter['model'] as String);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Bateria and Casa stay on the same line with a caption', (
      tester,
    ) async {
      useNarrowPhone(tester);
      addTearDown(tester.view.reset);
      final plain = _inverter('live_dashboard_grid.json', 0);
      await tester.pumpWidget(_flow(plain));
      final restingY = tester.getTopLeft(find.text('BATERIA')).dy;

      final inverter = _inverter('live_dashboard_grid.json', 0);
      final estimate = inverter['battery_estimate'] as Map<String, dynamic>;
      estimate['soc_percent'] = null;
      estimate['soc_source'] = null;
      estimate['soc_candidate_percent'] = 77;
      await tester.pumpWidget(_flow(inverter));
      expect(
        tester.getTopLeft(find.text('BATERIA')).dy,
        closeTo(tester.getTopLeft(find.text('CASA')).dy, 0.5),
      );
      expect(
        tester.getTopLeft(find.text('CASA')).dy,
        greaterThanOrEqualTo(restingY - 14),
        reason: 'the corner did not climb over the inverter to make room',
      );
    });

    testWidgets('it still fits a 320 dp phone', (tester) async {
      useNarrowPhone(tester, width: 320);
      addTearDown(tester.view.reset);
      final inverter = _inverter('hybrid_dashboard.json', 0);
      await tester.pumpWidget(_flow(inverter, width: 244));
      _cornersClearTheInverter(tester, inverter['model'] as String);
      expect(tester.takeException(), isNull);
    });
  });

  group('the model under the photo', skip: _needsRoboto, () {
    Finder modelText(String model) => find.descendant(
      of: find.byType(AnimatedEnergyFlow),
      matching: find.text(model),
    );

    /// The model is whole: every word on one line, at most two lines, inside
    /// the white box of the inverter, no ellipsis; returns how big it is.
    double wholeModel(WidgetTester tester, String model) {
      final finder = modelText(model);
      expect(finder, findsOneWidget, reason: model);
      final paragraph = tester.renderObject<RenderParagraph>(finder);
      expect(paragraph.didExceedMaxLines, isFalse, reason: model);
      expect((tester.widget<Text>(finder)).data, model);
      final lines = _lineCount(paragraph);
      expect(lines, lessThanOrEqualTo(2), reason: '$model in $lines lines');
      for (final word in RegExp(r'\S+').allMatches(model)) {
        final boxes = paragraph.getBoxesForSelection(
          TextSelection(baseOffset: word.start, extentOffset: word.end),
        );
        for (final box in boxes) {
          expect(box.right, lessThanOrEqualTo(paragraph.size.width + 0.5));
        }
      }
      final white = tester.getRect(
        find.ancestor(of: finder, matching: find.byType(Container)).first,
      );
      final text = tester.getRect(finder);
      expect(
        white.contains(text.topLeft),
        isTrue,
        reason: '$model $white $text',
      );
      expect(
        white.contains(text.bottomRight - const Offset(1, 1)),
        isTrue,
        reason: '$model $white $text',
      );
      return (tester.widget<Text>(finder)).style!.fontSize!;
    }

    for (final model in [
      'FELICITY IVEM5048-LV',
      'Felicity IVEM5048-LV',
      'Growatt MIN 8000TL-X(E)',
      'MIN 8000TL-X(E)',
      'IVEM5048',
    ]) {
      for (final scale in [1.0, 1.3, 2.0]) {
        testWidgets('"$model" whole on a 360 dp phone, letters x$scale', (
          tester,
        ) async {
          useNarrowPhone(tester);
          addTearDown(tester.view.reset);
          final inverter = _inverter('live_dashboard_grid.json', 0)
            ..['model'] = model;
          await tester.pumpWidget(_flow(inverter, textScale: scale));
          final size = wholeModel(tester, model);
          // Smaller only when it must be, and never unreadable.
          expect(size, greaterThanOrEqualTo(11 * 0.52));
          _cornersClearTheInverter(tester, model);
          expect(tester.takeException(), isNull);
        });
      }
    }

    testWidgets('a short model keeps its size, on one line', (tester) async {
      useNarrowPhone(tester);
      addTearDown(tester.view.reset);
      final inverter = _inverter('live_dashboard_grid.json', 0)
        ..['model'] = 'IVEM';
      await tester.pumpWidget(_flow(inverter));
      expect(wholeModel(tester, 'IVEM'), 11);
      expect(
        _lineCount(tester.renderObject<RenderParagraph>(modelText('IVEM'))),
        1,
      );
    });

    testWidgets('the model is whole in the dark theme and on a 320 dp phone', (
      tester,
    ) async {
      useNarrowPhone(tester, width: 320);
      addTearDown(tester.view.reset);
      final inverter = _inverter('live_dashboard_grid.json', 0);
      await tester.pumpWidget(
        _flow(inverter, width: 244, theme: AppTheme.dark()),
      );
      wholeModel(tester, inverter['model'] as String);
      expect(tester.takeException(), isNull);
    });

    testWidgets('no model says "INVERSOR"', (tester) async {
      useNarrowPhone(tester);
      addTearDown(tester.view.reset);
      final inverter = _inverter('live_dashboard_grid.json', 0)..['model'] = '';
      await tester.pumpWidget(_flow(inverter));
      expect(wholeModel(tester, 'INVERSOR'), 11);
    });
  });

  group('the captions of the drawing, with big letters', skip: _needsRoboto, () {
    /// What the corners can say: every grid sentence, every battery caption,
    /// no reading and big numbers.
    List<(String, Map<String, dynamic>)> scenarios() {
      Map<String, dynamic> grid() => _inverter('live_dashboard_grid.json', 0);
      Map<String, dynamic> flowOf(Map<String, dynamic> inverter) =>
          inverter['flow'] as Map<String, dynamic>;
      Map<String, dynamic> estimateOf(Map<String, dynamic> inverter) =>
          inverter['battery_estimate'] as Map<String, dynamic>;
      Map<String, dynamic> noLevel(String direction) {
        final inverter = grid();
        estimateOf(inverter)
          ..['soc_percent'] = null
          ..['soc_source'] = null
          ..['soc_candidate_percent'] = null
          ..['soc_main_candidate_percent'] = null;
        flowOf(inverter)['battery_direction'] = direction;
        return inverter;
      }

      return [
        ('Rede alimentando', grid()),
        ('Rede em espera', grid()..['flow']['grid_direction'] = 'idle'),
        ('Energia exportada', grid()..['flow']['grid_direction'] = 'exporting'),
        ('Sem rede', _inverter('hybrid_dashboard.json', 0)),
        (
          'Rede disponível',
          grid()
            ..['flow'] = {'grid_available': true, 'battery_direction': 'idle'},
        ),
        (
          'Sem leitura',
          {
            'name': 'Inversor A',
            'model': 'Felicity IVEM5048-LV',
            'online': false,
          },
        ),
        ('estimativa', grid()..['battery_estimate']['soc_is_estimate'] = true),
        (
          'em validação',
          grid()
            ..['battery_estimate']['soc_percent'] = null
            ..['battery_estimate']['soc_source'] = null
            ..['battery_estimate']['soc_candidate_percent'] = 77,
        ),
        ('Carregando', noLevel('charging')),
        ('Fornecendo energia', noLevel('discharging')),
        ('Em espera', noLevel('idle')),
        ('Fluxo não confirmado', noLevel('unknown')),
        (
          'big numbers',
          grid()
            ..['pv_power'] = 12345
            ..['ac_output_power'] = 12345
            ..['flow']['pv_generating'] = true,
        ),
      ];
    }

    Rect corner(WidgetTester tester, String title) => tester.getRect(
      find
          .descendant(
            of: find.byType(AnimatedEnergyFlow),
            matching: find.ancestor(
              of: find.text(title),
              matching: find.byType(Column),
            ),
          )
          .first,
    );

    /// Nothing is cut or broken, and the four corners and the inverter
    /// stand apart inside the card.
    void drawingIsWhole(WidgetTester tester, String reason) {
      for (final element
          in find
              .descendant(
                of: find.byType(AnimatedEnergyFlow),
                matching: find.byType(Text),
              )
              .evaluate()) {
        final paragraph = element.renderObject! as RenderParagraph;
        final text = paragraph.text.toPlainText();
        expect(
          paragraph.didExceedMaxLines,
          isFalse,
          reason: '$reason: "$text"',
        );
        expect(text, isNot(contains('…')), reason: '$reason: "$text"');
        for (final word in RegExp(r'\S+').allMatches(text)) {
          final boxes = paragraph.getBoxesForSelection(
            TextSelection(baseOffset: word.start, extentOffset: word.end),
          );
          expect(
            {for (final box in boxes) box.top.round()},
            hasLength(1),
            reason:
                '$reason: "${word.group(0)}" of "$text" broken in the middle',
          );
          for (final box in boxes) {
            expect(
              box.right,
              lessThanOrEqualTo(paragraph.size.width + 0.5),
              reason:
                  '$reason: "${word.group(0)}" of "$text" runs past its box',
            );
          }
        }
      }
      final corners = {
        for (final title in ['SOLAR', 'REDE', 'BATERIA', 'CASA'])
          title: corner(tester, title),
      };
      final inverter = tester.getRect(
        find
            .ancestor(
              of: find.descendant(
                of: find.byType(AnimatedEnergyFlow),
                matching: find.textContaining('IVEM'),
              ),
              matching: find.byType(Container),
            )
            .first,
      );
      final card = tester.getRect(find.byType(AnimatedEnergyFlow));
      final names = corners.keys.toList();
      for (var i = 0; i < names.length; i++) {
        final a = corners[names[i]]!;
        expect(
          a.overlaps(inverter),
          isFalse,
          reason: '$reason: ${names[i]} $a runs into the inverter $inverter',
        );
        expect(
          card.inflate(0.5).contains(a.topLeft) &&
              card.inflate(0.5).contains(a.bottomRight),
          isTrue,
          reason: '$reason: ${names[i]} $a is outside the card $card',
        );
        for (var j = i + 1; j < names.length; j++) {
          expect(
            a.overlaps(corners[names[j]]!),
            isFalse,
            reason:
                '$reason: ${names[i]} $a and ${names[j]} ${corners[names[j]]}',
          );
        }
      }
    }

    for (final (phone, width) in [(360.0, 284.0), (320.0, 244.0)]) {
      for (final scale in [1.0, 1.3, 2.0]) {
        testWidgets('on a ${phone.round()} dp phone, letters x$scale: every '
            'caption whole and apart', (tester) async {
          useNarrowPhone(tester, width: phone);
          addTearDown(tester.view.reset);
          for (final (name, inverter) in scenarios()) {
            await tester.pumpWidget(
              _flow(inverter, width: width, textScale: scale),
            );
            drawingIsWhole(tester, '$name, $phone dp, x$scale');
            expect(tester.takeException(), isNull, reason: name);
          }
        });
      }
    }

    testWidgets('the sentences of the grid are never broken in a word, on '
        'the narrowest corner', (tester) async {
      useNarrowPhone(tester, width: 320);
      addTearDown(tester.view.reset);
      for (final entry in {
        'Rede alimentando': 'importing',
        'Rede em espera': 'idle',
        'Energia exportada': 'exporting',
      }.entries) {
        final inverter = _inverter('live_dashboard_grid.json', 0);
        (inverter['flow'] as Map)['grid_direction'] = entry.value;
        await tester.pumpWidget(_flow(inverter, width: 244, textScale: 2.0));
        final text = find.descendant(
          of: find.byType(AnimatedEnergyFlow),
          matching: find.text(entry.key),
        );
        expect(text, findsOneWidget, reason: entry.key);
        drawingIsWhole(tester, entry.key);
      }
    });

    testWidgets('the system letters stop at 1.3x inside the drawing', (
      tester,
    ) async {
      useNarrowPhone(tester);
      addTearDown(tester.view.reset);
      final sizes = <double, Size>{};
      final titles = <double, Size>{};
      for (final scale in [1.0, 1.3, 2.0, 3.0]) {
        await tester.pumpWidget(
          _flow(_inverter('live_dashboard_grid.json', 0), textScale: scale),
        );
        sizes[scale] = tester.getSize(find.byType(AnimatedEnergyFlow));
        titles[scale] = tester.getSize(find.text('SOLAR'));
      }
      expect(titles[1.3]!.height, greaterThan(titles[1.0]!.height));
      expect(titles[2.0], titles[1.3]);
      expect(titles[3.0], titles[1.3]);
      expect(sizes[2.0], sizes[1.3]);
      // The smaller letters are not made bigger.
      await tester.pumpWidget(
        _flow(_inverter('live_dashboard_grid.json', 0), textScale: 0.8),
      );
      expect(
        tester.getSize(find.text('SOLAR')).height,
        lessThan(titles[1.0]!.height),
      );
    });

    testWidgets('the paths of the dots do not move with the letters', (
      tester,
    ) async {
      useNarrowPhone(tester);
      addTearDown(tester.view.reset);
      List<Offset> dots() {
        final paint = tester
            .widgetList<CustomPaint>(
              find.descendant(
                of: find.byType(AnimatedEnergyFlow),
                matching: find.byType(CustomPaint),
              ),
            )
            .firstWhere(
              (p) => p.painter.runtimeType.toString().contains('Flow'),
            );
        final canvas = TestRecordingCanvas();
        paint.painter!.paint(canvas, tester.getSize(find.byWidget(paint)));
        return [
          for (final call in canvas.invocations)
            if (call.invocation.memberName == #drawCircle)
              call.invocation.positionalArguments[0] as Offset,
        ];
      }

      final inverter = _inverter('live_dashboard_grid.json', 0);
      final byScale = <double, List<Offset>>{};
      for (final scale in [1.0, 1.3, 2.0]) {
        await tester.pumpWidget(_flow(inverter, textScale: scale));
        byScale[scale] = dots();
        // 360 dp: the card keeps the height it always had (194 + padding).
        expect(
          tester.getSize(find.byType(AnimatedEnergyFlow)).height,
          214,
          reason: 'x$scale',
        );
      }
      expect(byScale[1.0], isNotEmpty);
      expect(byScale[1.3], byScale[1.0]);
      expect(byScale[2.0], byScale[1.0]);
    });
  });
}
