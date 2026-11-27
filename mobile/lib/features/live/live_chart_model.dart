import 'live_models.dart';

/// Upper limit of the chart for a given peak (W): the next "round" step, so
/// the scale does not jump at every refresh.
double niceMax(double value) {
  const steps = [
    300.0,
    500.0,
    750.0,
    1000.0,
    1500.0,
    2000.0,
    3000.0,
    4000.0,
    5000.0,
    7500.0,
    10000.0,
    15000.0,
  ];
  for (final step in steps) {
    if (value <= step) {
      return step;
    }
  }
  return (value / 5000).ceil() * 5000.0;
}

/// A stretch of the colored strip under the chart, in 0..1 of the width.
class BandRun {
  const BandRun(this.source, this.start, this.end);

  final PowerSource source;
  final double start;
  final double end;
}

/// Where the shown window starts, in epoch seconds.
double windowStart(double tEnd, int minutes) => tEnd - minutes * 60;

/// The strip "de onde veio a energia": consecutive buckets of the same source
/// are merged; a hole in the data stays empty.
List<BandRun> bandRuns(
  List<LivePoint> points, {
  required double tEnd,
  required int minutes,
  required int bucketSeconds,
}) {
  final span = minutes * 60.0;
  final t0 = windowStart(tEnd, minutes);
  final gap = _gap(bucketSeconds);
  double fraction(double t) => ((t - t0) / span).clamp(0.0, 1.0);

  final runs = <BandRun>[];
  for (var i = 0; i < points.length; i++) {
    final point = points[i];
    final next = i + 1 < points.length ? points[i + 1] : null;
    final end = next != null && next.t - point.t <= gap
        ? next.t
        : point.t + bucketSeconds;
    final a = fraction(point.t);
    final b = fraction(end < tEnd ? end : tEnd);
    if (b <= a) {
      continue;
    }
    if (runs.isNotEmpty &&
        runs.last.source == point.source &&
        a - runs.last.end < 0.004) {
      final previous = runs.removeLast();
      runs.add(BandRun(previous.source, previous.start, b));
    } else {
      runs.add(BandRun(point.source, a, b));
    }
  }
  return runs;
}

/// Two buckets further apart than this are not joined by a line.
double _gap(int bucketSeconds) => bucketSeconds * 2.5;

double gapSeconds(int bucketSeconds) => _gap(bucketSeconds);

/// Index of the bucket closest to [t]; -1 for an empty list.
int nearestIndex(List<LivePoint> points, double t) {
  if (points.isEmpty) {
    return -1;
  }
  var low = 0;
  var high = points.length - 1;
  while (low < high) {
    final mid = (low + high) >> 1;
    if (points[mid].t < t) {
      low = mid + 1;
    } else {
      high = mid;
    }
  }
  if (low > 0 && (points[low - 1].t - t).abs() < (points[low].t - t).abs()) {
    low--;
  }
  return low;
}

/// Minutes of the window spent in each source, for the spoken description.
Map<PowerSource, int> minutesBySource(
  List<LivePoint> points,
  int bucketSeconds,
) {
  final counts = <PowerSource, int>{for (final s in PowerSource.values) s: 0};
  for (final point in points) {
    counts[point.source] = counts[point.source]! + 1;
  }
  return {
    for (final entry in counts.entries)
      entry.key: (entry.value * bucketSeconds / 60).round(),
  };
}
