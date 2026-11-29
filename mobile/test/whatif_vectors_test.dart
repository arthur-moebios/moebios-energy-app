import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/features/reports/simulations/whatif_models.dart';

/// The website's own JavaScript (`public/js/whatif-view.js`), run in node, says
/// who feeds the house in each quarter of an hour, how the numbers are
/// written, what is asked of the server and what the chart, the readings, the
/// numbers "antes → depois", the warnings and the sources say for the same
/// answers of the server (`test/fixtures/whatif_vectors.json`, made by
/// `gerar-vetores-simular.js`). The app has to say and draw the same.
///
/// The chart is compared in what it draws: the length of every stretch (in
/// thousandths of a per cent of the day), the points of the battery lines and
/// the shading of the grid failure.

Map<String, dynamic> _json(String path) =>
    jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;

String sha256Of(String path) {
  final result = Process.runSync('sha256sum', [path]);
  return (result.stdout as String).split(' ').first;
}

/// The vectors keep what the page's `Number(v)` and `num(v)` made of a value.
Object? _raw(Object? value) => switch (value) {
  '__undefined__' => null,
  'NaN' || 'Infinity' || '-Infinity' => double.parse(value as String),
  _ => value,
};

void main() {
  final vectors = _json('test/fixtures/whatif_vectors.json');
  final answers = (vectors['answers'] as List).cast<Map<String, dynamic>>();

  group('the vectors', () {
    test('come from the website file as it is, and from these fixtures', () {
      final source = vectors['source'] as Map<String, dynamic>;
      expect(source['file'], 'public/js/whatif-view.js');
      expect(
        source['commit_that_last_changed_the_file'],
        matches(RegExp(r'^[0-9a-f]{40}$')),
      );
      expect(source['file_sha256'], matches(RegExp(r'^[0-9a-f]{64}$')));
      expect(answers.length, greaterThanOrEqualTo(8));
      for (final answer in answers) {
        expect(
          sha256Of('test/fixtures/${answer['fixture']}'),
          answer['fixture_sha256'],
          reason:
              '${answer['fixture']} changed: run gerar-vetores-simular.js again',
        );
      }
    });
  });

  group('who feeds the house (kindsOf)', () {
    for (final c in (vectors['kinds'] as List).cast<Map<String, dynamic>>()) {
      test(c['name'] as String, () {
        final kinds = whatIfKinds(
          source: (c['source'] as List).cast<Object?>(),
          solarW: (c['solar_w'] as List).cast<Object?>(),
          loadW: (c['load_w'] as List).cast<Object?>(),
          gridPresent: (c['grid_present'] as List).cast<Object?>(),
          mode: c['mode'] as String?,
        );
        expect([for (final kind in kinds) kind.name], c['out']);
      });
    }

    for (final a in answers.where((a) => a['chart'] != null)) {
      test('both runs of ${a['fixture']}, the same as the page', () {
        final answer = WhatIfAnswer.fromJson(
          _json('test/fixtures/${a['fixture']}'),
        );
        final chart = a['chart'] as Map<String, dynamic>;
        expect([
          for (final k in answer.baseline!.kinds) k.name,
        ], chart['kinds_baseline']);
        expect([
          for (final k in answer.scenario!.kinds) k.name,
        ], chart['kinds_scenario']);
      });
    }
  });

  group('how numbers are written', () {
    test('hours without power', () {
      for (final c in (vectors['hours'] as List).cast<Map<String, dynamic>>()) {
        expect(
          whatIfHours(_raw(c['v'])),
          c['out'],
          reason: 'hoursText(${jsonEncode(c['v'])})',
        );
      }
    });

    test('hours that are not a finite number say no hours', () {
      for (final v in <Object?>[
        double.infinity,
        double.negativeInfinity,
        double.nan,
        'Infinity',
        '-Infinity',
        'NaN',
        'abc',
        null,
      ]) {
        expect(whatIfHours(v), '0 h', reason: '$v');
      }
      // And the other numbers say "—", as the page does.
      expect(whatIfPercent(double.infinity), '—');
      expect(whatIfKwh(double.negativeInfinity), '—');
      expect(whatIfWatts(double.nan), '—');
    });

    test('per cent, kWh and watts', () {
      for (final c
          in (vectors['format'] as List).cast<Map<String, dynamic>>()) {
        final out = c['out'] as Map<String, dynamic>;
        final v = _raw(c['v']);
        expect(
          whatIfPercent(v),
          out['pct'],
          reason: 'pct(${jsonEncode(c['v'])})',
        );
        expect(whatIfKwh(v), out['kwh'], reason: 'kwh(${jsonEncode(c['v'])})');
        expect(
          whatIfWatts(v),
          out['watts'],
          reason: 'watts(${jsonEncode(c['v'])})',
        );
      }
    });
  });

  group('what is asked of the server', () {
    for (final c in (vectors['queries'] as List).cast<Map<String, dynamic>>()) {
      test(c['name'] as String, () {
        final p = c['params'] as Map<String, dynamic>;
        final params = WhatIfParams(
          extraBatteries: (p['extra_batteries'] as int?) ?? 0,
          extraPanels: (p['extra_panels'] as int?) ?? 0,
          consumptionPercent: (p['consumption_percent'] as int?) ?? 0,
          outageStartHour: p['outage_start_hour'] as int?,
          outageHours: p['outage_hours'] as int?,
          sky: p['sky'] as String?,
          mode: p['mode'] as String?,
          baseDay: p['base_day'] as String?,
          panelsConnected: p['panels_connected'] as bool?,
        );
        expect(
          params
              .query(c['inverter_id'] as int)
              .entries
              .map((e) => '${e.key}=${e.value}')
              .join('&'),
          c['query'],
        );
      });
    }
  });

  for (final c in answers) {
    final name = c['name'] as String;
    final fixture = c['fixture'] as String;
    final chart = c['chart'] as Map<String, dynamic>?;
    if (chart == null) {
      continue;
    }
    group('$name ($fixture)', () {
      late final WhatIfAnswer answer;
      setUpAll(
        () => answer = WhatIfAnswer.fromJson(_json('test/fixtures/$fixture')),
      );

      test('one of everything, or two of everything', () {
        expect(answer.single, chart['same']);
        expect(answer.sameReading, chart['same_reading']);
        expect(answer.scenario!.series!.length, chart['n']);
        expect(answer.windowHours, chart['hours']);
      });

      test('the words under the chart', () {
        expect(whatIfChartNote(answer), chart['note']);
        expect(whatIfChartSemantics(answer), chart['aria']);
        expect(whatIfTagTexts(answer), chart['tags']);
        expect(whatIfLegendLabels(answer), chart['legend']);
        expect(
          'Dourado: o sol sozinho sustenta a casa naquele momento.',
          chart['sun_note'],
        );
      });

      test('the strips: every stretch where the page puts it', () {
        final tracks = (chart['tracks'] as List).cast<Map<String, dynamic>>();
        expect(tracks.length, answer.single ? 1 : 2);
        for (final track in tracks) {
          final variant = track['which'] == 'now'
              ? answer.baseline!
              : answer.scenario!;
          final series = variant.series!;
          final runs = whatIfRuns(variant.kinds);
          final page = (track['runs'] as List).cast<Map<String, dynamic>>();
          expect(runs.length, page.length);
          for (final (i, run) in runs.indexed) {
            final left =
                (series.t[run.from] - answer.windowStart!) /
                answer.windowSeconds *
                100;
            final right =
                (series.t[run.to] + series.step - answer.windowStart!) /
                answer.windowSeconds *
                100;
            expect(run.value.name, page[i]['kind']);
            expect(left, closeTo((page[i]['left'] as num).toDouble(), 0.001));
            expect(
              right - left,
              closeTo((page[i]['width'] as num).toDouble(), 0.002),
            );
          }
          final marker = answer.markerOf(variant);
          final mark = track['mark'] as num?;
          final single = answer.single;
          final shown = single
              ? answer.markerOf(answer.scenario) ??
                    answer.markerOf(answer.baseline)
              : marker;
          expect(shown == null, mark == null);
          if (shown != null && mark != null) {
            expect(shown.fraction * 100, closeTo(mark.toDouble(), 0.001));
          }
        }
      });

      test('the lines of the battery and the shading of the failure', () {
        void same(List<(double, double)> points, Object? page) {
          final expected = (page as List).cast<List<dynamic>>();
          expect(points.length, expected.length);
          for (final (i, (x, y)) in points.indexed) {
            expect(x, closeTo((expected[i][0] as num).toDouble(), 1e-4));
            expect(y, closeTo((expected[i][1] as num).toDouble(), 0.06));
          }
        }

        same(whatIfLinePoints(answer, answer.scenario!), chart['line_sim']);
        if (answer.single) {
          expect(chart['line_now'], isNull);
        } else {
          same(whatIfLinePoints(answer, answer.baseline!), chart['line_now']);
        }
        final series = answer.scenario!.series!;
        final outage = whatIfOutageRuns(series);
        final page = (chart['outage'] as List).cast<Map<String, dynamic>>();
        expect(outage.length, page.length);
        for (final (i, run) in outage.indexed) {
          final left =
              (series.t[run.from] - answer.windowStart!) /
              answer.windowSeconds *
              100;
          final right =
              (series.t[run.to] + series.step - answer.windowStart!) /
              answer.windowSeconds *
              100;
          expect(left, closeTo((page[i]['left'] as num).toDouble(), 0.001));
          expect(
            right - left,
            closeTo((page[i]['width'] as num).toDouble(), 0.002),
          );
        }
      });

      test('what each run says for a touched moment', () {
        for (final instant
            in (chart['instants'] as List).cast<Map<String, dynamic>>()) {
          final data = whatIfInstant(answer, instant['index'] as int);
          expect(
            data.clock,
            instant['clock'],
            reason: 'at ${instant['index']}',
          );
          expect(data.nextDay, instant['next_day']);
          final rows = (instant['rows'] as List).cast<Map<String, dynamic>>();
          expect(data.rows.length, rows.length);
          for (final (i, row) in data.rows.indexed) {
            expect(row.name, rows[i]['name']);
            expect([for (final chip in row.chips) chip.said], rows[i]['chips']);
          }
        }
      });

      test('the three numbers, antes e depois', () {
        final numbers = c['numbers'] as Map<String, dynamic>;
        final tiles = whatIfNumberTiles(answer);
        final page = (numbers['tiles'] as List).cast<Map<String, dynamic>>();
        expect(whatIfNumbersLabel(tiles), numbers['group']);
        expect(tiles.length, page.length);
        for (final (i, tile) in tiles.indexed) {
          expect(tile.title, page[i]['label']);
          expect(tile.hint, page[i]['hint']);
          expect(tile.changed, page[i]['changed']);
          expect(tile.after, page[i]['after']);
          expect(tile.bad, page[i]['bad']);
          if (tile.changed) {
            expect(tile.before, page[i]['before']);
            expect(tile.beforeSaid ?? tile.before, page[i]['before_said']);
          }
        }
      });

      test('the warnings and the button of the panels', () {
        final warnings = c['warnings'] as Map<String, dynamic>;
        expect(answer.warnings.isNotEmpty, warnings['present']);
        expect(answer.warnings, warnings['paragraphs']);
        expect(whatIfPanelsOffer(answer), warnings['offer']);
      });

      test('"De onde vêm esses números"', () {
        final sources = c['sources'] as Map<String, dynamic>;
        expect(answer.confidenceTitle, sources['confidence_title']);
        expect(answer.confidenceSentence, sources['confidence_reason']);
        expect(answer.assumptions, sources['assumptions']);
        expect(
          'É uma estimativa, não uma previsão exata. Nada aqui altera o equipamento nem o seu cadastro.',
          sources['note'],
        );
        expect(answer.summaryText, c['headline']);
      });
    });
  }
}
