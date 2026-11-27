import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/features/reports/modes/mode_models.dart';

ModesReport _fixture(String name) => ModesReport.fromJson(
  jsonDecode(File('test/fixtures/$name').readAsStringSync()),
);

ModesRow _row({
  String? direction = 'min',
  ModesChip? chip = const ModesChip(unit: ' kWh/dia', eps: 0.05, digits: 1),
  required List<(String, double?, bool)> cells,
}) => ModesRow(
  id: 'x',
  section: 'Rede',
  label: 'x',
  direction: direction,
  chip: chip,
  cells: [
    for (final c in cells)
      ModesCell(scenario: c.$1, applies: c.$3, value: c.$2, text: '${c.$2}'),
  ],
);

void main() {
  group('ModesReport.fromJson', () {
    test('parses the full fixture', () {
      final report = _fixture('modes_response.json');
      expect(report.isOk, isTrue);
      expect(report.scenarios.map((s) => s.key), ['sbu', 'sub', 'uti']);
      expect(report.defaultA, 'sbu');
      expect(report.defaultB, 'sub');
      expect(report.current.modeLabel, 'SBU');
      expect(report.panels.allowedModuleWp, [460, 550, 600]);
      expect(report.panels.defaultCount, 8);
      expect(report.scenarios.first.socSeries, hasLength(72));
      expect(report.scenarios.first.isCurrent, isTrue);
      expect(report.table.first.chip?.eps, 0.05);
      expect(report.table.first.direction, 'min');
    });

    test('keeps the panel scenarios when solar is on', () {
      final report = _fixture('modes_response_panels.json');
      expect(report.scenarios, hasLength(6));
      expect(report.scenarios.where((s) => s.panels), hasLength(3));
      expect(report.scenario('sbu_p')?.group, 'panels');
      expect(report.panels.count, 8);
    });

    test('tolerates nulls, wrong types and missing keys', () {
      final report = ModesReport.fromJson({
        'status': 'ok',
        'panels': null,
        'current': 'x',
        'scenarios': [
          null,
          {
            'key': 'sbu',
            'metrics': null,
            'series': {'soc_percent': 'bad'},
          },
          {
            'key': 'sub_p',
            'metrics': {'grid_kwh_day': '3.5'},
          },
        ],
        'pair_summaries': [],
        'table': [
          {'id': 'a', 'cells': 5},
        ],
      });
      expect(report.scenarios, hasLength(2));
      expect(report.scenarios[0].socSeries, isEmpty);
      expect(report.scenarios[1].panels, isTrue);
      expect(report.scenarios[1].metric('grid_kwh_day'), 3.5);
      expect(report.panels.moduleWp, 460);
      expect(report.pairSummaries, isEmpty);
      expect(report.table.single.cells, isEmpty);
      expect(ModesReport.fromJson(null).status, 'ok');
      expect(ModesReport.fromJson(null).isOk, isFalse);
    });

    test('parses bank_missing with null sections', () {
      final report = _fixture('modes_bank_missing.json');
      expect(report.status, 'bank_missing');
      expect(report.isOk, isFalse);
      expect(report.message, contains('baterias'));
      expect(report.scenarios, isEmpty);
      expect(report.provenanceText, isNull);
      expect(report.now, isNull);
    });

    test('resolvePair falls back to the default pair when stale', () {
      final report = _fixture('modes_response.json');
      expect(report.resolvePair('uti', 'sub')!.$1.key, 'uti');
      final stale = report.resolvePair('sbu_p', 'sub')!;
      expect((stale.$1.key, stale.$2.key), ('sbu', 'sub'));
      final same = report.resolvePair('sub', 'sub')!;
      expect((same.$1.key, same.$2.key), ('sbu', 'sub'));
    });
  });

  group('uniqueBestScenario', () {
    test('picks the unique best for min and max rows', () {
      final min = _row(cells: [('a', 3, true), ('b', 5, true), ('c', 9, true)]);
      expect(uniqueBestScenario(min), 'a');
      final max = _row(
        direction: 'max',
        cells: [('a', 3, true), ('b', 5, true), ('c', 9, true)],
      );
      expect(uniqueBestScenario(max), 'c');
    });

    test('no highlight on ties, tiny spread or no direction', () {
      expect(
        uniqueBestScenario(
          _row(cells: [('a', 3, true), ('b', 3, true), ('c', 9, true)]),
        ),
        isNull,
      );
      expect(
        uniqueBestScenario(_row(cells: [('a', 3, true), ('b', 3.04, true)])),
        isNull,
      );
      expect(
        uniqueBestScenario(
          _row(direction: null, cells: [('a', 1, true), ('b', 9, true)]),
        ),
        isNull,
      );
    });

    test('ignores cells that do not apply', () {
      final row = _row(
        cells: [('a', 0, false), ('b', 4, true), ('c', 6, true)],
      );
      expect(uniqueBestScenario(row), 'b');
      expect(
        uniqueBestScenario(_row(cells: [('a', 0, false), ('b', 4, true)])),
        isNull,
      );
    });

    test('can be limited to the compared pair', () {
      final row = _row(cells: [('a', 1, true), ('b', 5, true), ('c', 9, true)]);
      expect(uniqueBestScenario(row, ['b', 'c']), 'b');
    });
  });

  group('deltaChip', () {
    test('minus for min rows, plus for max rows, pt-BR number and unit', () {
      final min = _row(cells: [('a', 6.1, true), ('b', 8.5, true)]);
      final d = deltaChip(min, 'a', 'b')!;
      expect(d.winner, 'a');
      expect(d.text, '−2,4 kWh/dia');

      final max = _row(
        direction: 'max',
        chip: const ModesChip(unit: ' h', eps: 0.5, digits: 1),
        cells: [('a', 9.5, true), ('b', 14, true)],
      );
      final p = deltaChip(max, 'a', 'b')!;
      expect((p.winner, p.text), ('b', '+4,5 h'));
    });

    test('hidden below eps, on ties, without chip or when not applicable', () {
      final chip = const ModesChip(unit: ' h', eps: 0.5, digits: 1);
      expect(
        deltaChip(
          _row(chip: chip, cells: [('a', 1.0, true), ('b', 1.4, true)]),
          'a',
          'b',
        ),
        isNull,
      );
      expect(
        deltaChip(
          _row(chip: chip, cells: [('a', 2.0, true), ('b', 2.0, true)]),
          'a',
          'b',
        ),
        isNull,
      );
      expect(
        deltaChip(
          _row(chip: null, cells: [('a', 1.0, true), ('b', 9.0, true)]),
          'a',
          'b',
        ),
        isNull,
      );
      expect(
        deltaChip(
          _row(chip: chip, cells: [('a', 1.0, false), ('b', 9.0, true)]),
          'a',
          'b',
        ),
        isNull,
      );
    });

    test('works on the fixture table', () {
      final report = _fixture('modes_response.json');
      final grid = report.table.firstWhere((r) => r.id == 'grid_total');
      expect(deltaChip(grid, 'sbu', 'sub')!.text, '−2,3 kWh/dia');
      final cycles = report.table.firstWhere((r) => r.id == 'cycles');
      expect(uniqueBestScenario(cycles), isNull);
    });
  });
}
