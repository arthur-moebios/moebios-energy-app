import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/features/reports/modes/mode_models.dart';
import 'package:moebios_mobile/features/reports/modes/modes_plan.dart';

/// The website's own JavaScript (`public/js/modes-view.js`), run in node on
/// the same answers of the server, says what each question of the tab writes
/// and draws (`test/fixtures/modes_vectors.json`, made by
/// `gerar-vetores-modos.js`). The app has to write and draw the same.
///
/// The text is compared without the spaces between pieces (the page puts the
/// pieces in boxes of their own), the figures one by one.
String _flat(String text) => text.replaceAll(RegExp(r'\s+'), '');

Map<String, dynamic> _json(String path) =>
    jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;

void main() {
  final vectors = _json('test/fixtures/modes_vectors.json');
  final cases = (vectors['cases'] as List).cast<Map<String, dynamic>>();

  group('the vectors', () {
    test('come from the website file as it is, and from these fixtures', () {
      final source = vectors['source'] as Map<String, dynamic>;
      expect(source['file'], 'public/js/modes-view.js');
      expect(
        source['commit_that_last_changed_the_file'],
        matches(RegExp(r'^[0-9a-f]{40}$')),
      );
      expect(source['file_sha256'], matches(RegExp(r'^[0-9a-f]{64}$')));
      expect(source['file_has_uncommitted_changes'], isFalse);
      expect(cases.length, greaterThanOrEqualTo(9));
      for (final fixture in cases.map((c) => c['fixture']).toSet()) {
        final hash = (cases.firstWhere(
          (c) => c['fixture'] == fixture,
        ))['fixture_sha256'];
        expect(
          sha256Of('test/fixtures/$fixture'),
          hash,
          reason: '$fixture changed: run gerar-vetores-modos.js again',
        );
      }
    });
  });

  for (final c in cases) {
    final name = c['name'] as String;
    final fixture = c['fixture'] as String;
    final saved = c['savedPair'] as Map<String, dynamic>?;
    final cards = c['cards'] as Map<String, dynamic>;
    group('$name ($fixture)', () {
      late final ModesPlan plan;
      setUpAll(() {
        plan = ModesPlan(ModesReport.fromJson(_json('test/fixtures/$fixture')));
      });

      Map<String, dynamic> card(String key) =>
          cards[key] as Map<String, dynamic>;
      String text(String key) => card(key)['text'] as String;

      test('Em que modo está agora?', () {
        expect(card('now')['present'], isTrue);
        expect(_flat(plan.now().text), _flat(text('now')));
      });

      test('De onde viria a energia da casa em cada modo?', () {
        final data = plan.sources();
        expect(data != null, card('sources')['present']);
        if (data == null) {
          return;
        }
        expect(_flat(data.text), _flat(text('sources')));
        final groups = (card('sources')['groups'] as List)
            .cast<Map<String, dynamic>>();
        expect(data.groups, hasLength(groups.length));
        for (final (i, g) in groups.indexed) {
          expect(data.groups[i].title, g['title']);
          final cols = (g['cols'] as List).cast<Map<String, dynamic>>();
          expect(data.groups[i].columns, hasLength(cols.length));
          for (final (j, col) in cols.indexed) {
            final mine = data.groups[i].columns[j];
            expect(mine.current, col['now'], reason: 'column $i.$j');
            expect(mine.flag, col['flag'], reason: 'column $i.$j');
            final shares = (col['g'] as List)
                .map((v) => (v as num).toDouble())
                .toList();
            for (final k in [0, 1, 2]) {
              expect(
                mine.shares[k],
                closeTo(shares[k], 1e-9),
                reason: 'column $i.$j part $k',
              );
            }
          }
        }
      });

      test('Quanto cada modo puxa da rede por dia?', () {
        final data = plan.grid();
        expect(data != null, card('grid')['present']);
        if (data == null) {
          return;
        }
        expect(_flat(data.text), _flat(text('grid')));
        _sameRows(data.groups, card('grid')['groups'] as List, bars: 2);
      });

      test('Se a rede cair, quanto tempo a bateria segura?', () {
        final data = plan.outage();
        expect(data != null, card('outage')['present']);
        if (data == null) {
          return;
        }
        expect(_flat(data.text), _flat(text('outage')));
        _sameRows(data.groups, card('outage')['groups'] as List, bars: 1);
      });

      test('Como a bateria fica ao longo de 3 dias de rotina?', () {
        final data = plan.curve(
          savedPair: saved == null
              ? null
              : (
                  a: saved['a'] as String,
                  b: saved['b'] as String,
                  mode: saved['mode'] as String?,
                ),
        );
        expect(data != null, card('curve')['present']);
        if (data == null) {
          return;
        }
        expect(_flat(data.text), _flat(text('curve')));
        final charts = (card('curve')['charts'] as List)
            .cast<Map<String, dynamic>>();
        final mine = [?data.charge, ?data.grid];
        expect(mine, hasLength(charts.length));
        for (final (i, chart) in charts.indexed) {
          expect(mine[i].max, closeTo((chart['ymax'] as num).toDouble(), 1e-9));
          expect(mine[i].ticks, (chart['ticks'] as List).cast<String>());
          expect(mine[i].days, chart['days']);
          final lines = (chart['lines'] as List).cast<Map<String, dynamic>>();
          expect(mine[i].lines, hasLength(lines.length));
          for (final (j, line) in lines.indexed) {
            expect(mine[i].lines[j].key, line['mode']);
            expect(mine[i].lines[j].dashed, line['dashed']);
            final fractions = mine[i].lines[j].fractions(mine[i].max);
            final theirs = (line['y'] as List)
                .map((v) => (v as num).toDouble())
                .toList();
            expect(fractions, hasLength(theirs.length));
            for (final (k, y) in theirs.indexed) {
              // The page writes each point with one decimal.
              expect(
                fractions[k],
                closeTo(y, 2e-3),
                reason: 'chart $i line $j point $k',
              );
            }
          }
        }
        final options = (card('curve')['options'] as List).cast<List>();
        final all = [
          for (final g in [...data.pickA, ...data.pickB]) ...g.options,
        ];
        expect([
          for (final o in all) [o.key, o.selected],
        ], options);
      });

      test('De onde vêm esses números', () {
        final data = plan.fold();
        expect(_flat(data.text), _flat(text('fold')));
        final best = (card('fold')['best'] as List)
            .map((r) => (r as List).cast<bool>())
            .toList();
        final mine = [
          for (final row in data.rows)
            [for (final cell in row.cells) cell.best],
        ];
        expect(mine, best);
      });
    });
  }

  group('numbers as the website writes them', () {
    for (final v in (vectors['fmt'] as List).cast<Map<String, dynamic>>()) {
      final raw = v['v'];
      final d = v['d'] as int;
      test('fmt($raw, $d)', () {
        final value = _jsNumber(raw);
        expect(mFmt(value, d), v['out']);
        if (v['kwh'] != null) {
          expect(mKwh(value), v['kwh']);
        }
      });
    }
  });

  group('the life of the battery, said by people', () {
    final plan = ModesPlan(
      ModesReport.fromJson(_json('test/fixtures/modes_127v.json')),
    );
    for (final v
        in (vectors['life_basis'] as List).cast<Map<String, dynamic>>()) {
      test(
        v['raw'] as String,
        () => expect(plan.lifeBasis(v['raw'] as String), v['out']),
      );
    }
  });

  group('the technical words of the server, in common words', () {
    for (final c in cases) {
      test('${c['name']}', () {
        final plan = ModesPlan(
          ModesReport.fromJson(_json('test/fixtures/${c['fixture']}')),
        );
        for (final pair in (c['plain'] as List).cast<List>()) {
          expect(
            plan.plain(pair[0] as String),
            pair[1],
            reason: pair[0] as String,
          );
        }
      });
    }
  });
}

String sha256Of(String path) {
  final result = Process.runSync('sha256sum', [path]);
  return (result.stdout as String).split(' ').first;
}

/// What the page's `Number(v)` makes of the values of the vectors; null when
/// the page's `num` is false (null, undefined, '', text, NaN, Infinity).
double? _jsNumber(Object? raw) {
  if (raw == null || raw == '' || raw == '__undefined__') {
    return null;
  }
  if (raw is bool) {
    return raw ? 1 : 0;
  }
  if (raw is num) {
    return raw.toDouble();
  }
  if (raw is String) {
    if (raw == 'NaN' || raw == 'Infinity') {
      return null;
    }
    final trimmed = raw.trim();
    return trimmed.isEmpty ? 0 : double.tryParse(trimmed);
  }
  return null;
}

void _sameRows(List<RowGroup> mine, List theirs, {required int bars}) {
  expect(mine, hasLength(theirs.length));
  for (final (i, g) in theirs.cast<Map<String, dynamic>>().indexed) {
    expect(mine[i].title, g['title']);
    final rows = (g['rows'] as List).cast<Map<String, dynamic>>();
    expect(mine[i].rows, hasLength(rows.length));
    for (final (j, row) in rows.indexed) {
      final r = mine[i].rows[j];
      expect(r.current, row['now'], reason: 'row $i.$j');
      expect(r.best, row['best'], reason: 'row $i.$j');
      final widths = (row['w'] as List)
          .map((v) => (v as num).toDouble())
          .toList();
      expect(widths, hasLength(bars));
      for (final k in List.generate(bars, (k) => k)) {
        // The page writes each width with one decimal.
        expect(
          r.bars[k],
          closeTo(widths[k], 0.0501),
          reason: 'row $i.$j bar $k',
        );
      }
    }
  }
}
