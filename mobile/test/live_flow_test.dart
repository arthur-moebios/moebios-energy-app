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
    // The model under the photo is meant to be shortened ("FELICITY IVE…").
    if (paragraph.text.toPlainText().startsWith('FELICITY')) {
      continue;
    }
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
}
