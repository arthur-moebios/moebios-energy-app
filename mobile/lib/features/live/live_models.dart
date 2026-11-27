import '../../shared/formatters.dart';

/// Who fed the house during one bucket of the "Última hora" chart.
enum PowerSource {
  /// The house ran on the grid.
  grid,

  /// The house ran on the battery while the grid was there (or unknown).
  battery,

  /// The grid was gone and the house ran on the battery.
  noGrid,
}

/// One 30 s bucket of `GET /plants/{id}/live/recent`.
class LivePoint {
  const LivePoint({
    required this.t,
    this.loadW,
    this.solarW,
    this.batteryW,
    this.batteryPercent,
    this.onBattery = false,
    this.gridPresent,
  });

  /// Start of the bucket, epoch seconds.
  final double t;

  /// Mean consumption of the house (W).
  final double? loadW;

  /// Mean power of the panels (W).
  final double? solarW;

  /// Positive while the battery gives energy to the house, negative while it
  /// charges.
  final double? batteryW;

  /// Charge of the battery (%), when the server has one for the bucket.
  final double? batteryPercent;

  /// True when the house was fed by the battery for most of the bucket.
  final bool onBattery;

  /// True/false when the server read the grid; null when it did not.
  final bool? gridPresent;

  PowerSource get source => onBattery
      ? (gridPresent == false ? PowerSource.noGrid : PowerSource.battery)
      : PowerSource.grid;

  static LivePoint? tryParse(Object? raw) {
    final json = asJsonMap(raw);
    final t = parseNumber(json['t']);
    if (t == null) {
      return null;
    }
    final grid = parseNumber(json['grid']);
    return LivePoint(
      t: t,
      loadW: parseNumber(json['load_w']),
      solarW: parseNumber(json['solar_w']),
      batteryW: parseNumber(json['battery_w']),
      batteryPercent: parseNumber(json['battery_percent']),
      onBattery: json['mode'] == 'battery',
      gridPresent: grid == null ? null : grid >= 0.5,
    );
  }
}

/// The recent series of ONE inverter. Inverters are never summed.
class LiveSeries {
  const LiveSeries({
    required this.inverterId,
    required this.name,
    required this.points,
  });

  final int inverterId;
  final String name;

  /// Oldest first.
  final List<LivePoint> points;

  LivePoint? get last => points.isEmpty ? null : points.last;

  /// True when the panels gave more than a trickle at some point.
  bool get hasSun => points.any((point) => (point.solarW ?? 0) > 5);

  /// Biggest consumption or sun value of the window (W).
  double get peakW {
    var peak = 0.0;
    for (final point in points) {
      peak = _max(peak, point.loadW ?? 0);
      peak = _max(peak, point.solarW ?? 0);
    }
    return peak;
  }

  /// When the grid went away, read from the series: the first bucket without
  /// grid after buckets with grid. Null when the grid is there, when the
  /// whole window is without grid (the start is older than the window) or
  /// when there is no reading of the grid.
  double? get noGridSince {
    var index = points.length - 1;
    while (index >= 0 && points[index].gridPresent == null) {
      index--;
    }
    if (index < 0 || points[index].gridPresent == true) {
      return null;
    }
    for (var i = index - 1; i >= 0; i--) {
      final grid = points[i].gridPresent;
      if (grid == true) {
        return points[i + 1].t;
      }
    }
    return null;
  }

  static LiveSeries? tryParse(Object? raw) {
    final json = asJsonMap(raw);
    final id = parseNumber(json['id'])?.toInt();
    if (id == null) {
      return null;
    }
    final points = <LivePoint>[
      for (final item in (json['points'] is List ? json['points'] as List : []))
        ?LivePoint.tryParse(item),
    ]..sort((a, b) => a.t.compareTo(b.t));
    return LiveSeries(
      inverterId: id,
      name: json['name']?.toString() ?? 'Inversor',
      points: points,
    );
  }
}

/// Answer of `GET /plants/{id}/live/recent`.
class LiveRecent {
  const LiveRecent({
    required this.serverTime,
    required this.bucketSeconds,
    required this.minutes,
    required this.inverters,
  });

  final double serverTime;
  final int bucketSeconds;
  final int minutes;
  final List<LiveSeries> inverters;

  LiveSeries? forInverter(Object? id) {
    final wanted = parseNumber(id)?.toInt();
    if (wanted == null) {
      return null;
    }
    for (final series in inverters) {
      if (series.inverterId == wanted) {
        return series;
      }
    }
    return null;
  }

  factory LiveRecent.fromJson(Map<String, dynamic> json) {
    final bucket = parseNumber(json['bucket_seconds'])?.toInt() ?? 30;
    final minutes = parseNumber(json['minutes'])?.toInt() ?? 60;
    return LiveRecent(
      serverTime:
          parseNumber(json['server_time']) ??
          DateTime.now().millisecondsSinceEpoch / 1000,
      bucketSeconds: bucket > 0 ? bucket : 30,
      minutes: minutes > 0 ? minutes : 60,
      inverters: [
        for (final item
            in (json['inverters'] is List ? json['inverters'] as List : []))
          ?LiveSeries.tryParse(item),
      ],
    );
  }
}

double _max(double a, double b) => a > b ? a : b;

/// "14:22": the clock of Brasília (UTC-3, no daylight saving) of an epoch.
String clockBrasilia(double epochSeconds) {
  final moment = DateTime.fromMillisecondsSinceEpoch(
    (epochSeconds * 1000).round(),
    isUtc: true,
  ).subtract(const Duration(hours: 3));
  final hour = moment.hour.toString().padLeft(2, '0');
  final minute = moment.minute.toString().padLeft(2, '0');
  return '$hour:$minute';
}
