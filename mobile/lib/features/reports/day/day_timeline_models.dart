import '../../../shared/formatters.dart';

String? _text(Object? value) {
  final text = value?.toString().trim();
  return text == null || text.isEmpty ? null : text;
}

List<double?> _numbers(Object? value, int length) {
  final list = value is List ? value : const [];
  return List<double?>.generate(
    length,
    (i) => i < list.length ? parseNumber(list[i]) : null,
    growable: false,
  );
}

List<String?> _strings(Object? value, int length) {
  final list = value is List ? value : const [];
  return List<String?>.generate(
    length,
    (i) => i < list.length ? _text(list[i]) : null,
    growable: false,
  );
}

/// The 24 hours of one local day, for every inverter that has a battery.
class DayTimeline {
  const DayTimeline({
    required this.date,
    required this.label,
    required this.startsEpoch,
    required this.complete,
    required this.inverters,
    this.nowEpoch,
    this.generatedAt,
    this.previousDate,
    this.nextDate,
    this.offsetMinutes = -180,
    this.bucketSeconds = 300,
    this.solarMinWatts = 5,
  });

  factory DayTimeline.fromJson(Object? json) {
    final map = asJsonMap(json);
    final info = asJsonMap(map['info']);
    return DayTimeline(
      date: _text(map['date']) ?? '',
      label: _text(map['label']) ?? 'Dia',
      startsEpoch: parseNumber(map['starts_epoch'])?.round() ?? 0,
      nowEpoch: parseNumber(map['now_epoch'])?.round(),
      complete: map['complete'] != false,
      generatedAt: parseTimestamp(map['generated_at']),
      previousDate: _text(map['previous_date']),
      nextDate: _text(map['next_date']),
      offsetMinutes: offsetOf(_text(map['starts_at'])),
      bucketSeconds: parseNumber(info['bucket_seconds'])?.round() ?? 300,
      solarMinWatts: parseNumber(info['solar_min_watts'])?.round() ?? 5,
      inverters: asJsonMaps(map['inverters'])
          .map(DayInverter.fromJson)
          .toList(growable: false),
    );
  }

  final String date;

  /// "Hoje, sex 27/11", "Ontem, qui 26/11", "qua 25/11" (from the server).
  final String label;
  final int startsEpoch;

  /// Set while the day is still running.
  final int? nowEpoch;
  final bool complete;
  final DateTime? generatedAt;
  final String? previousDate;
  final String? nextDate;
  final int offsetMinutes;
  final int bucketSeconds;
  final int solarMinWatts;
  final List<DayInverter> inverters;

  bool get isRunning => !complete;

  /// Position of "now" along the day, 0..1 (running day only).
  double? get nowFraction {
    final now = nowEpoch;
    if (now == null) {
      return null;
    }
    return ((now - startsEpoch) / 86400).clamp(0.0, 1.0);
  }

  static int offsetOf(String? iso) {
    final match = RegExp(r'([+-])(\d\d):(\d\d)$').firstMatch(iso ?? '');
    if (match == null) {
      return -180;
    }
    final sign = match.group(1) == '-' ? -1 : 1;
    return sign *
        (int.parse(match.group(2)!) * 60 + int.parse(match.group(3)!));
  }
}

/// A day the server answered with 404/422: no battery registered, or no
/// readings that day. The message is the server's, already in plain language.
class DayTimelineResult {
  const DayTimelineResult.data(DayTimeline this.timeline)
    : message = null,
      previousDate = null,
      nextDate = null;

  const DayTimelineResult.empty({
    required String this.message,
    this.previousDate,
    this.nextDate,
  }) : timeline = null;

  final DayTimeline? timeline;
  final String? message;
  final String? previousDate;
  final String? nextDate;

  bool get isEmpty => timeline == null;
}

class DayInverter {
  const DayInverter({
    required this.id,
    required this.name,
    required this.hasData,
    required this.headline,
    required this.hours,
    required this.segments,
    required this.outages,
    required this.gaps,
    this.message,
    this.series,
    this.totals,
    this.omittedText,
    this.omittedKwh,
  });

  factory DayInverter.fromJson(Map<String, dynamic> map) {
    final series = map['series'];
    final omitted = asJsonMap(map['segments_omitted']);
    final hasSeries = series is Map && (series['t'] is List);
    return DayInverter(
      id: parseNumber(map['inverter_id'])?.round() ?? 0,
      name: _text(map['name']) ?? 'Inversor',
      hasData: map['has_data'] == true && hasSeries,
      message: _text(map['message']),
      headline: _text(map['headline']) ?? '',
      series: hasSeries ? DaySeries.fromJson(series) : null,
      hours: asJsonMaps(map['hours'])
          .map(DayHour.fromJson)
          .toList(growable: false),
      segments: asJsonMaps(map['segments'])
          .map(DaySegment.fromJson)
          .toList(growable: false),
      outages: asJsonMaps(map['grid_outages'])
          .map(DayOutage.fromJson)
          .toList(growable: false),
      gaps: asJsonMaps(map['gaps'])
          .map((gap) => _text(gap['label']))
          .whereType<String>()
          .toList(),
      totals: map['totals'] is Map ? DayTotals.fromJson(map['totals']) : null,
      omittedText: (parseNumber(omitted['count']) ?? 0) > 0
          ? _text(omitted['text'])
          : null,
      omittedKwh: parseNumber(omitted['consumption_kwh']),
    );
  }

  final int id;

  /// The nickname, or the name when there is none (the server decides).
  final String name;
  final bool hasData;
  final String? message;
  final String headline;
  final DaySeries? series;
  final DayTotals? totals;
  final List<DayHour> hours;
  final List<DaySegment> segments;
  final List<DayOutage> outages;
  final List<String> gaps;
  final String? omittedText;
  final double? omittedKwh;

  /// Consumption of the house while it was fed by [source] ('battery'/'grid'),
  /// from the stretches the server listed.
  double kwhFrom(String source) => segments
      .where((segment) => segment.source == source)
      .fold(0.0, (sum, segment) => sum + (segment.consumptionKwh ?? 0));
}

/// 5-minute buckets of the day, side by side. Missing readings are null.
class DaySeries {
  const DaySeries({
    required this.t,
    required this.loadW,
    required this.solarW,
    required this.batteryW,
    required this.soc,
    required this.mode,
    required this.grid,
  });

  factory DaySeries.fromJson(Object? json) {
    final map = asJsonMap(json);
    final times = (map['t'] as List? ?? const [])
        .map((value) => parseNumber(value)?.round() ?? 0)
        .toList(growable: false);
    final n = times.length;
    return DaySeries(
      t: times,
      loadW: _numbers(map['load_w'], n),
      solarW: _numbers(map['solar_w'], n),
      batteryW: _numbers(map['battery_w'], n),
      soc: _numbers(map['soc'], n),
      mode: _strings(map['mode'], n),
      grid: _numbers(map['grid'], n),
    );
  }

  final List<int> t;
  final List<double?> loadW;
  final List<double?> solarW;

  /// Positive: discharging. Negative: charging.
  final List<double?> batteryW;
  final List<double?> soc;

  /// 'battery' or 'grid': who fed the house.
  final List<String?> mode;

  /// 1 grid present, 0 grid absent.
  final List<double?> grid;

  int get length => t.length;

  bool get hasMode => mode.any((value) => value != null);
  bool get hasGrid => grid.any((value) => value != null);
  bool get hasSun => solarW.any((value) => value != null && value > 5);
  bool get hasSoc => soc.any((value) => value != null);

  double get peakWatts {
    var peak = 0.0;
    for (final value in loadW) {
      if (value != null && value > peak) {
        peak = value;
      }
    }
    for (final value in solarW) {
      if (value != null && value > peak) {
        peak = value;
      }
    }
    return peak;
  }

  bool known(int index) =>
      loadW[index] != null ||
      solarW[index] != null ||
      soc[index] != null ||
      mode[index] != null ||
      grid[index] != null;
}

class DayTotals {
  const DayTotals({
    this.consumptionKwh,
    this.solarKwh,
    this.batteryDischargedKwh,
    this.minutesOnBattery = 0,
    this.minutesOnGrid = 0,
    this.minutesGridAbsent = 0,
    this.minutesWithSolar = 0,
    this.peakLoadW,
    this.peakLoadAt,
    this.socStart,
    this.socMin,
    this.socMinAt,
    this.socEnd,
    this.coveragePercent,
  });

  factory DayTotals.fromJson(Object? json) {
    final map = asJsonMap(json);
    int minutes(String key) => parseNumber(map[key])?.round() ?? 0;
    return DayTotals(
      consumptionKwh: parseNumber(map['consumption_kwh']),
      solarKwh: parseNumber(map['solar_kwh']),
      batteryDischargedKwh: parseNumber(map['battery_discharged_kwh']),
      minutesOnBattery: minutes('minutes_on_battery'),
      minutesOnGrid: minutes('minutes_on_grid'),
      minutesGridAbsent: minutes('minutes_grid_absent'),
      minutesWithSolar: minutes('minutes_with_solar'),
      peakLoadW: parseNumber(map['peak_load_w']),
      peakLoadAt: _text(map['peak_load_at_label']),
      socStart: parseNumber(map['soc_start']),
      socMin: parseNumber(map['soc_min']),
      socMinAt: _text(map['soc_min_at_label']),
      socEnd: parseNumber(map['soc_end']),
      coveragePercent: parseNumber(map['coverage_percent']),
    );
  }

  final double? consumptionKwh;
  final double? solarKwh;
  final double? batteryDischargedKwh;
  final int minutesOnBattery;
  final int minutesOnGrid;
  final int minutesGridAbsent;
  final int minutesWithSolar;
  final double? peakLoadW;
  final String? peakLoadAt;
  final double? socStart;
  final double? socMin;
  final String? socMinAt;
  final double? socEnd;
  final double? coveragePercent;

  bool get generatedSun => (solarKwh ?? 0) >= 0.05 && minutesWithSolar > 0;
}

/// A stretch in which the house was fed by the battery or by the grid.
class DaySegment {
  const DaySegment({
    required this.label,
    required this.minutes,
    required this.source,
    required this.text,
    this.consumptionKwh,
  });

  factory DaySegment.fromJson(Map<String, dynamic> map) => DaySegment(
    label: _text(map['label']) ?? '',
    minutes: parseNumber(map['minutes'])?.round() ?? 0,
    source: _text(map['source']) ?? 'grid',
    text: _text(map['text']) ?? '',
    consumptionKwh: parseNumber(map['consumption_kwh']),
  );

  /// "14:22–24:00".
  final String label;
  final int minutes;
  final String source;
  final String text;
  final double? consumptionKwh;

  bool get onBattery => source == 'battery';
}

class DayOutage {
  const DayOutage({
    required this.label,
    required this.minutes,
    this.ongoing = false,
  });

  factory DayOutage.fromJson(Map<String, dynamic> map) => DayOutage(
    label: _text(map['label']) ?? '',
    minutes: parseNumber(map['minutes'])?.round() ?? 0,
    ongoing: map['ongoing'] == true,
  );

  final String label;
  final int minutes;
  final bool ongoing;
}

class DayHour {
  const DayHour({
    required this.hour,
    required this.label,
    this.consumptionKwh,
    this.solarKwh,
    this.mode,
    this.gridAvailable,
    this.hadSolar = false,
    this.socEnd,
  });

  factory DayHour.fromJson(Map<String, dynamic> map) => DayHour(
    hour: parseNumber(map['hour'])?.round() ?? 0,
    label: _text(map['label']) ?? '',
    consumptionKwh: parseNumber(map['consumption_kwh']),
    solarKwh: parseNumber(map['solar_kwh']),
    mode: _text(map['mode']),
    gridAvailable: _text(map['grid_available']),
    hadSolar: map['had_solar'] == true,
    socEnd: parseNumber(map['soc_end']),
  );

  final int hour;
  final String label;
  final double? consumptionKwh;
  final double? solarKwh;

  /// 'battery', 'grid', 'mixed' or null.
  final String? mode;

  /// 'yes', 'no', 'partial' or null.
  final String? gridAvailable;
  final bool hadSolar;
  final double? socEnd;
}
