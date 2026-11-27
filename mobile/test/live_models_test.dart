import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/features/live/live_chart_model.dart';
import 'package:moebios_mobile/features/live/live_models.dart';

import 'support.dart';

LiveRecent _recent(String name) => LiveRecent.fromJson(fixture(name));

void main() {
  test('parses the last hour of each inverter, oldest first', () {
    final recent = _recent('live_recent_grid.json');
    expect(recent.bucketSeconds, 30);
    expect(recent.minutes, 60);
    expect(recent.inverters.map((s) => s.name), ['Inversor A', 'Inversor B']);

    final a = recent.forInverter(1)!;
    expect(a.points.length, greaterThan(50));
    expect(
      a.points.first.t,
      lessThan(a.points.last.t),
      reason: 'points come oldest first',
    );
    expect(a.last!.loadW, 2128);
    expect(a.last!.batteryPercent, 77);
    expect(a.last!.source, PowerSource.grid);
    expect(a.hasSun, isFalse, reason: 'this plant has no panels on the line');

    // Each inverter has its own curve; nothing is summed.
    expect(recent.forInverter(2)!.last!.loadW, 96);
    expect(recent.forInverter(99), isNull);
    expect(recent.forInverter(null), isNull);
  });

  test('a point without numbers is ignored, a broken payload is empty', () {
    final recent = LiveRecent.fromJson({
      'server_time': 1000,
      'inverters': [
        {
          'id': 7,
          'name': 'Inversor Z',
          'points': [
            {'t': 940, 'load_w': 300, 'mode': 'battery', 'grid': 0},
            {'load_w': 5},
            'lixo',
            {'t': 910, 'load_w': null, 'solar_w': 12, 'grid': null},
          ],
        },
        {'name': 'sem id'},
      ],
    });
    expect(recent.inverters, hasLength(1));
    final series = recent.inverters.single;
    expect(series.points.map((p) => p.t), [910, 940]);
    expect(series.points.first.gridPresent, isNull);
    expect(series.points.last.source, PowerSource.noGrid);
    expect(series.hasSun, isTrue);

    final empty = LiveRecent.fromJson({});
    expect(empty.inverters, isEmpty);
    expect(empty.bucketSeconds, 30);
    expect(empty.minutes, 60);
  });

  test('where the energy came from: grid, battery and no grid', () {
    LivePoint p(double t, {bool battery = false, int? grid}) => LivePoint(
      t: t,
      onBattery: battery,
      gridPresent: grid == null ? null : grid == 1,
    );
    expect(p(0).source, PowerSource.grid);
    expect(p(0, battery: true, grid: 1).source, PowerSource.battery);
    expect(
      p(0, battery: true).source,
      PowerSource.battery,
      reason: 'unknown grid is not "sem rede"',
    );
    expect(p(0, battery: true, grid: 0).source, PowerSource.noGrid);
    expect(p(0, grid: 0).source, PowerSource.grid);
  });

  test('the outage start is read from the series only when it is in it', () {
    final transition = _recent('live_recent_transition.json');
    final since = transition.forInverter(1)!.noGridSince!;
    // The server says 14:22:37; the fixture keeps one bucket in two.
    expect(clockBrasilia(since), anyOf('14:22', '14:23'));

    // On the grid all hour, or without grid all hour: no start to give.
    expect(
      _recent('live_recent_grid.json').forInverter(1)!.noGridSince,
      isNull,
    );
    expect(
      _recent('live_recent_outage.json').forInverter(1)!.noGridSince,
      isNull,
    );
    expect(
      const LiveSeries(inverterId: 1, name: 'x', points: []).noGridSince,
      isNull,
    );
  });

  test('Brasília clock does not depend on the phone time zone', () {
    // 2026-11-26 14:22:37 -03:00
    expect(clockBrasilia(1795713757), '14:22');
    expect(clockBrasilia(1795747662), '23:47');
  });

  test('the scale rounds up to a stable step', () {
    expect(niceMax(250), 300);
    expect(niceMax(731), 750);
    expect(niceMax(2307), 3000);
    expect(niceMax(15000), 15000);
    expect(niceMax(15001), 20000);
  });

  test('the strip merges neighbours and leaves holes empty', () {
    LivePoint p(double t, PowerSource source) => LivePoint(
      t: t,
      onBattery: source != PowerSource.grid,
      gridPresent: source == PowerSource.noGrid ? false : true,
    );
    // Window 0..3600 s, 30 s buckets: grid 0..300, no grid 300..600, a hole
    // until 3000, then grid again to the end.
    final points = [
      for (var t = 0.0; t < 300; t += 30) p(t, PowerSource.grid),
      for (var t = 300.0; t < 600; t += 30) p(t, PowerSource.noGrid),
      for (var t = 3000.0; t < 3600; t += 30) p(t, PowerSource.grid),
    ];
    final runs = bandRuns(points, tEnd: 3600, minutes: 60, bucketSeconds: 30);
    expect(runs.map((r) => r.source), [
      PowerSource.grid,
      PowerSource.noGrid,
      PowerSource.grid,
    ]);
    expect(runs[0].start, 0);
    expect(runs[0].end, closeTo(300 / 3600, 1e-9));
    expect(runs[1].end, closeTo(600 / 3600, 1e-9));
    expect(runs[2].start, closeTo(3000 / 3600, 1e-9));
    expect(runs[2].end, closeTo(1, 1e-9));
  });

  test('the strip of a real outage that begins inside the hour', () {
    final series = _recent('live_recent_transition.json').forInverter(1)!;
    final runs = bandRuns(
      series.points,
      tEnd: 1795714800,
      minutes: 60,
      bucketSeconds: 30,
    );
    expect(runs.first.source, PowerSource.grid);
    expect(runs.last.source, PowerSource.noGrid);
    expect(runs.last.end, closeTo(1, 0.02));
    // 14:22 of a window 13:40..14:40 is about 70% of the way.
    final boundary = runs.firstWhere((r) => r.source == PowerSource.noGrid);
    expect(boundary.start, closeTo(42 / 60, 0.02));
  });

  test('finds the bucket nearest to a touch', () {
    final points = [for (var t = 0.0; t <= 300; t += 30) LivePoint(t: t)];
    expect(nearestIndex(points, -50), 0);
    expect(nearestIndex(points, 44), 1);
    expect(nearestIndex(points, 46), 2);
    expect(nearestIndex(points, 9999), points.length - 1);
    expect(nearestIndex(const [], 5), -1);
  });
}
