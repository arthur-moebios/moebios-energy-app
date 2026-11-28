import '../../../shared/formatters.dart';

String? _text(Object? value) {
  final text = value?.toString().trim();
  return text == null || text.isEmpty ? null : text;
}

int? _int(Object? value) => parseNumber(value)?.round();

/// A [from, to] stretch of epoch seconds.
typedef EpochSpan = (int from, int to);

List<EpochSpan> _spans(Object? value) {
  final out = <EpochSpan>[];
  for (final item in value is List ? value : const []) {
    if (item is List && item.length >= 2) {
      final a = _int(item[0]);
      final b = _int(item[1]);
      if (a != null && b != null) {
        out.add((a, b));
      }
    }
  }
  return out;
}

/// An (epoch seconds, percent) point; the percent is null where the inverter
/// sent no reading.
typedef LevelPoint = (int epoch, double? percent);

List<LevelPoint> _points(Object? value) {
  final out = <LevelPoint>[];
  for (final item in value is List ? value : const []) {
    if (item is List && item.length >= 2) {
      final t = _int(item[0]);
      if (t != null) {
        out.add((t, parseNumber(item[1])));
      }
    }
  }
  return out;
}

/// Where a block of the screen stands: the server builds the slow ones in the
/// background and the screen asks again while one is `loading`.
enum BlockStatus {
  ok,
  loading,
  empty,
  unavailable;

  static BlockStatus parse(Object? value) => switch (value?.toString()) {
    'ok' => ok,
    'empty' => empty,
    'unavailable' => unavailable,
    'loading' => loading,
    // A block that is not there at all is still being built.
    _ => loading,
  };
}

enum BatteryViewStatus {
  ok,

  /// No inverter of the plant has a battery (also the plant that only has an
  /// on-grid inverter): the server's own sentence says which.
  noBattery,
  unavailable;

  static BatteryViewStatus parse(Object? value) => switch (value?.toString()) {
    'ok' => ok,
    'no_battery' || 'no_inverters' => noBattery,
    _ => unavailable,
  };
}

/// The "Bateria" tab: one answer per question and per inverter (never summed).
class BatteryViewData {
  const BatteryViewData({
    required this.status,
    required this.inverters,
    required this.withoutBattery,
    this.message,
    this.loading = false,
    this.generatedAt,
    this.offsetMinutes = -180,
  });

  factory BatteryViewData.fromJson(Object? json) {
    final map = asJsonMap(json);
    final generated = _text(map['generated_at']);
    final match = RegExp(r'([+-])(\d\d):(\d\d)$').firstMatch(generated ?? '');
    return BatteryViewData(
      status: BatteryViewStatus.parse(map['status']),
      message: _text(map['message']),
      loading: map['loading'] == true,
      generatedAt: parseTimestamp(generated),
      offsetMinutes: match == null
          ? -180
          : (match.group(1) == '-' ? -1 : 1) *
                (int.parse(match.group(2)!) * 60 + int.parse(match.group(3)!)),
      inverters: asJsonMaps(map['inverters'])
          .map(BatteryInverter.fromJson)
          .toList(growable: false),
      withoutBattery: asJsonMaps(map['without_battery'])
          .map((item) => _text(item['name']))
          .whereType<String>()
          .toList(),
    );
  }

  final BatteryViewStatus status;
  final String? message;

  /// Some block is still being built: ask again in a few seconds.
  final bool loading;
  final DateTime? generatedAt;
  final int offsetMinutes;
  final List<BatteryInverter> inverters;

  /// Inverters of the plant with no battery registered (not on the screen).
  final List<String> withoutBattery;

  /// The moment of the answer in epoch seconds.
  int get nowEpoch =>
      ((generatedAt?.millisecondsSinceEpoch ??
                  DateTime.now().millisecondsSinceEpoch) /
              1000)
          .round();
}

class BatteryReserve {
  const BatteryReserve({required this.percent, this.text});

  static BatteryReserve? maybe(Object? json) {
    final map = asJsonMap(json);
    final percent = parseNumber(map['percent']);
    return percent == null
        ? null
        : BatteryReserve(percent: percent, text: _text(map['text']));
  }

  final double percent;
  final String? text;
}

class BatteryInverter {
  const BatteryInverter({
    required this.id,
    required this.name,
    required this.state,
    required this.outage,
    required this.history,
    required this.outages,
    required this.night,
    required this.sources,
    this.message,
    this.lastReadingLabel,
    this.dataAgeSeconds,
    this.capacityKwh,
    this.reserve,
    this.now,
  });

  factory BatteryInverter.fromJson(Map<String, dynamic> map) => BatteryInverter(
    id: _int(map['inverter_id']) ?? 0,
    name: _text(map['name']) ?? 'Inversor',
    state: _text(map['state']) ?? 'ok',
    message: _text(map['message']),
    lastReadingLabel: _text(map['last_reading_label']),
    dataAgeSeconds: _int(map['data_age_seconds']),
    capacityKwh: parseNumber(map['capacity_kwh']),
    reserve: BatteryReserve.maybe(map['reserve']),
    now: map['now'] is Map ? BatteryNow.fromJson(map['now']) : null,
    outage: OutageBlock.fromJson(map['outage']),
    history: HistoryBlock.fromJson(map['history']),
    outages: OutagesBlock.fromJson(map['outages']),
    night: NightBlock.fromJson(map['night']),
    sources: [
      for (final item in asJsonMaps(asJsonMap(map['sources'])['items']))
        if (_text(item['title']) != null && _text(item['text']) != null)
          (title: _text(item['title'])!, text: _text(item['text'])!),
    ],
  );

  final int id;

  /// Nickname, or the name when there is none (the server decides).
  final String name;

  /// ok, stale, no_data or no_soc.
  final String state;
  final String? message;

  /// "12:10".
  final String? lastReadingLabel;
  final int? dataAgeSeconds;
  final double? capacityKwh;
  final BatteryReserve? reserve;
  final BatteryNow? now;
  final OutageBlock outage;
  final HistoryBlock history;
  final OutagesBlock outages;
  final NightBlock night;
  final List<({String title, String text})> sources;

  /// The latest reading is old: nothing of "now" is shown as current.
  bool get isOld =>
      state == 'stale' ||
      state == 'no_data' ||
      (dataAgeSeconds != null && dataAgeSeconds! > 120);
}

/// The charge as the inverter's battery reports it, and what the house does
/// with it.
class BatteryNow {
  const BatteryNow({
    required this.percent,
    required this.level,
    required this.state,
    required this.stateLabel,
    required this.detail,
    this.storedKwh,
    this.houseKwh,
    this.capacityKwh,
    this.loadW,
  });

  factory BatteryNow.fromJson(Object? json) {
    final map = asJsonMap(json);
    return BatteryNow(
      percent: parseNumber(map['percent']) ?? 0,
      level: _text(map['level']) ?? 'high',
      state: _text(map['state']) ?? 'idle',
      stateLabel: _text(map['state_label']) ?? '',
      detail: _text(map['detail']) ?? '',
      storedKwh: parseNumber(map['stored_kwh']),
      houseKwh: parseNumber(map['house_kwh']),
      capacityKwh: parseNumber(map['capacity_kwh']),
      loadW: parseNumber(map['load_w']),
    );
  }

  final double percent;

  /// high, low or near_reserve.
  final String level;

  /// feeding_house, charging, full_idle or idle.
  final String state;
  final String stateLabel;
  final String detail;
  final double? storedKwh;
  final double? houseKwh;
  final double? capacityKwh;
  final double? loadW;
}

// ------------------------------------------------------------------ outage

class OutageHeadline {
  const OutageHeadline({
    required this.loadW,
    required this.durationLabel,
    required this.beyondHorizon,
    this.minutes,
    this.runsOutLabel,
  });

  static OutageHeadline? maybe(Object? json) {
    final map = asJsonMap(json);
    final load = parseNumber(map['load_w']);
    if (load == null) {
      return null;
    }
    return OutageHeadline(
      loadW: load,
      minutes: _int(map['minutes']),
      durationLabel: _text(map['duration_label']) ?? '',
      runsOutLabel: _text(map['runs_out_label']),
      beyondHorizon: map['beyond_horizon'] == true,
    );
  }

  final double loadW;
  final int? minutes;

  /// "15 h 6 min", "Mais de 36 h", "No limite da reserva".
  final String durationLabel;

  /// "05:22 da madrugada".
  final String? runsOutLabel;
  final bool beyondHorizon;
}

class OutageCurve {
  const OutageCurve({
    required this.key,
    required this.loadW,
    required this.beyondHorizon,
    required this.points,
    this.endsAt,
  });

  factory OutageCurve.fromJson(Map<String, dynamic> map) => OutageCurve(
    key: _text(map['key']) ?? 'current',
    loadW: parseNumber(map['load_w']) ?? 0,
    endsAt: _int(map['ends_at']),
    beyondHorizon: map['beyond_horizon'] == true,
    points: [
      for (final point in _points(map['points']))
        if (point.$2 != null) (point.$1, point.$2!),
    ],
  );

  /// current (consumption of now) or normal (consumption of these hours).
  final String key;
  final double loadW;
  final int? endsAt;
  final bool beyondHorizon;
  final List<(int, double)> points;

  bool get isNormal => key == 'normal';
}

class SunHelp {
  const SunHelp({required this.available, required this.bands, this.text});

  factory SunHelp.fromJson(Object? json) {
    final map = asJsonMap(json);
    return SunHelp(
      available: map['available'] == true,
      bands: _spans(map['bands']),
      text: _text(map['text']),
    );
  }

  final bool available;
  final List<EpochSpan> bands;
  final String? text;
}

class OutageChart {
  const OutageChart({
    required this.from,
    required this.now,
    required this.to,
    required this.horizonHours,
    required this.startPercent,
    required this.reservePercent,
    required this.curves,
    required this.past,
    required this.night,
    required this.sun,
  });

  factory OutageChart.fromJson(Object? json) {
    final map = asJsonMap(json);
    return OutageChart(
      from: _int(map['from']) ?? 0,
      now: _int(map['now']) ?? 0,
      to: _int(map['to']) ?? 0,
      horizonHours: _int(map['horizon_hours']) ?? 36,
      startPercent: parseNumber(map['start_percent']) ?? 0,
      reservePercent: parseNumber(map['reserve_percent']) ?? 0,
      curves: asJsonMaps(map['curves'])
          .map(OutageCurve.fromJson)
          .toList(growable: false),
      past: [
        for (final point in _points(map['past']))
          if (point.$2 != null) (point.$1, point.$2!),
      ],
      night: _spans(map['night']),
      sun: SunHelp.fromJson(map['sun']),
    );
  }

  final int from;
  final int now;
  final int to;
  final int horizonHours;
  final double startPercent;
  final double reservePercent;
  final List<OutageCurve> curves;

  /// Charge measured since the outage began (only while the grid is out).
  final List<(int, double)> past;
  final List<EpochSpan> night;
  final SunHelp sun;
}

class OutageBar {
  const OutageBar({
    required this.key,
    required this.label,
    required this.watts,
  });

  final String key;
  final String label;
  final double watts;
}

class BatteryTip {
  const BatteryTip({
    required this.kind,
    required this.key,
    required this.label,
    this.minutes,
    this.kwh,
    this.batteryPercent,
  });

  factory BatteryTip.fromJson(Map<String, dynamic> map) => BatteryTip(
    kind: _text(map['kind']) ?? 'info',
    key: _text(map['key']) ?? '',
    label: _text(map['label']) ?? '',
    minutes: _int(map['minutes']),
    kwh: parseNumber(map['kwh']),
    batteryPercent: _int(map['battery_percent']),
  );

  /// appliance or info.
  final String kind;
  final String key;
  final String label;
  final int? minutes;
  final double? kwh;
  final int? batteryPercent;
}

/// "Se a rede cair agora".
class OutageBlock {
  const OutageBlock({
    required this.status,
    this.message,
    this.gridDown = false,
    this.title,
    this.current,
    this.normal,
    this.focus = 'current',
    this.chart,
    this.bars = const [],
    this.tips = const [],
  });

  factory OutageBlock.fromJson(Object? json) {
    final map = asJsonMap(json);
    final status = BlockStatus.parse(map['status']);
    if (status != BlockStatus.ok) {
      return OutageBlock(status: status, message: _text(map['message']));
    }
    final headline = asJsonMap(map['headline']);
    return OutageBlock(
      status: status,
      gridDown: map['grid_down'] == true,
      title: _text(map['title']),
      current: OutageHeadline.maybe(headline['current']),
      normal: OutageHeadline.maybe(headline['normal']),
      focus: _text(headline['focus']) ?? 'current',
      chart: OutageChart.fromJson(map['chart']),
      bars: [
        for (final bar in asJsonMaps(map['bars']))
          if (parseNumber(bar['watts']) != null)
            OutageBar(
              key: _text(bar['key']) ?? '',
              label: _text(bar['label']) ?? '',
              watts: parseNumber(bar['watts'])!,
            ),
      ],
      tips: asJsonMaps(map['tips'])
          .map(BatteryTip.fromJson)
          .toList(growable: false),
    );
  }

  final BlockStatus status;
  final String? message;
  final bool gridDown;
  final String? title;
  final OutageHeadline? current;
  final OutageHeadline? normal;

  /// Which headline leads: current when there is a consumption of now.
  final String focus;
  final OutageChart? chart;
  final List<OutageBar> bars;
  final List<BatteryTip> tips;

  OutageHeadline? get main => focus == 'normal' ? normal : (current ?? normal);
}

// ----------------------------------------------------------------- history

class MinMaxMark {
  const MinMaxMark({required this.percent, required this.at});

  static MinMaxMark? maybe(Object? json) {
    final map = asJsonMap(json);
    final percent = parseNumber(map['percent']);
    final at = _int(map['at']);
    return percent == null || at == null
        ? null
        : MinMaxMark(percent: percent, at: at);
  }

  final double percent;
  final int at;
}

class HistoryRange {
  const HistoryRange({
    required this.key,
    required this.label,
    required this.from,
    required this.to,
    required this.points,
    required this.gridOut,
    required this.battery,
    required this.charging,
    required this.summary,
    this.min,
    this.max,
  });

  factory HistoryRange.fromJson(String key, Object? json) {
    final map = asJsonMap(json);
    final bands = asJsonMap(map['bands']);
    return HistoryRange(
      key: key,
      label: _text(map['label']) ?? key,
      from: _int(map['from']) ?? 0,
      to: _int(map['to']) ?? 0,
      points: _points(map['points']),
      gridOut: _spans(bands['grid_out']),
      battery: _spans(bands['battery']),
      charging: _spans(bands['charging']),
      min: MinMaxMark.maybe(map['min']),
      max: MinMaxMark.maybe(map['max']),
      summary: _text(map['summary']) ?? '',
    );
  }

  final String key;

  /// "24 horas", "3 dias", "7 dias".
  final String label;
  final int from;
  final int to;
  final List<LevelPoint> points;
  final List<EpochSpan> gridOut;
  final List<EpochSpan> battery;
  final List<EpochSpan> charging;
  final MinMaxMark? min;
  final MinMaxMark? max;

  /// One sentence about the range, from the server.
  final String summary;
}

/// "Como a bateria se comportou": the charge over 24 h, 3 and 7 days.
class HistoryBlock {
  const HistoryBlock({
    required this.status,
    this.message,
    this.defaultRange = '24h',
    this.ranges = const [],
  });

  factory HistoryBlock.fromJson(Object? json) {
    final map = asJsonMap(json);
    final status = BlockStatus.parse(map['status']);
    if (status != BlockStatus.ok) {
      return HistoryBlock(status: status, message: _text(map['message']));
    }
    final ranges = asJsonMap(map['ranges']);
    return HistoryBlock(
      status: status,
      defaultRange: _text(map['default_range']) ?? '24h',
      ranges: [
        for (final entry in ranges.entries)
          HistoryRange.fromJson(entry.key, entry.value),
      ],
    );
  }

  final BlockStatus status;
  final String? message;
  final String defaultRange;
  final List<HistoryRange> ranges;

  HistoryRange? rangeFor(String? key) {
    for (final range in ranges) {
      if (range.key == key) {
        return range;
      }
    }
    for (final range in ranges) {
      if (range.key == defaultRange) {
        return range;
      }
    }
    return ranges.isEmpty ? null : ranges.first;
  }
}

// ----------------------------------------------------------------- outages

class OutageDay {
  const OutageDay({
    required this.date,
    required this.label,
    required this.weekday,
    required this.seconds,
    required this.level,
    this.durationLabel,
  });

  factory OutageDay.fromJson(Map<String, dynamic> map) => OutageDay(
    date: _text(map['date']) ?? '',
    label: _text(map['label']) ?? '',
    weekday: _text(map['weekday']) ?? '',
    seconds: _int(map['seconds']) ?? 0,
    level: (_int(map['level']) ?? 0).clamp(0, 4),
    durationLabel: _text(map['duration_label']),
  );

  final String date;

  /// "29/10".
  final String label;

  /// "qui".
  final String weekday;
  final int seconds;

  /// 0 (no outage) to 4 (more than 4 hours).
  final int level;
  final String? durationLabel;
}

class GridOutage {
  const GridOutage({
    required this.startedLabel,
    required this.durationSeconds,
    required this.durationLabel,
    required this.date,
    this.endedLabel,
    this.ongoing = false,
    this.startPercent,
    this.endPercent,
    this.held,
  });

  factory GridOutage.fromJson(Map<String, dynamic> map) => GridOutage(
    startedLabel: _text(map['started_label']) ?? '',
    endedLabel: _text(map['ended_label']),
    ongoing: map['ongoing'] == true,
    durationSeconds: _int(map['duration_seconds']) ?? 0,
    durationLabel: _text(map['duration_label']) ?? '',
    date: _text(map['date']) ?? '',
    startPercent: parseNumber(map['start_percent']),
    endPercent: parseNumber(map['end_percent']),
    held: map['held'] is bool ? map['held'] as bool : null,
  );

  final String startedLabel;
  final String? endedLabel;
  final bool ongoing;
  final int durationSeconds;
  final String durationLabel;

  /// yyyy-MM-dd of the start: opens that day in "Meu dia".
  final String date;
  final double? startPercent;
  final double? endPercent;

  /// The battery held the house through the outage (null when unknown).
  final bool? held;
}

/// "Quedas de rede (30 dias)".
class OutagesBlock {
  const OutagesBlock({
    required this.status,
    this.message,
    this.summary = '',
    this.strip = const [],
    this.list = const [],
    this.more = 0,
  });

  factory OutagesBlock.fromJson(Object? json) {
    final map = asJsonMap(json);
    final status = BlockStatus.parse(map['status']);
    if (status != BlockStatus.ok) {
      return OutagesBlock(status: status, message: _text(map['message']));
    }
    return OutagesBlock(
      status: status,
      summary: _text(map['summary']) ?? '',
      strip: asJsonMaps(map['strip'])
          .map(OutageDay.fromJson)
          .toList(growable: false),
      list: asJsonMaps(map['list'])
          .map(GridOutage.fromJson)
          .toList(growable: false),
      more: _int(map['more']) ?? 0,
    );
  }

  final BlockStatus status;
  final String? message;
  final String summary;
  final List<OutageDay> strip;
  final List<GridOutage> list;

  /// Older outages that are not listed.
  final int more;
}

// ------------------------------------------------------------------- night

class NightHour {
  const NightHour({
    required this.startEpoch,
    required this.hour,
    required this.kwh,
    required this.batteryKwh,
    required this.gridKwh,
  });

  factory NightHour.fromJson(Map<String, dynamic> map) => NightHour(
    startEpoch: _int(map['start_epoch']) ?? 0,
    hour: _int(map['hour']) ?? 0,
    kwh: parseNumber(map['kwh']) ?? 0,
    batteryKwh: parseNumber(map['battery_kwh']) ?? 0,
    gridKwh: parseNumber(map['grid_kwh']) ?? 0,
  );

  final int startEpoch;
  final int hour;
  final double kwh;
  final double batteryKwh;
  final double gridKwh;
}

/// What a full battery would have done over the period.
class FullBattery {
  const FullBattery({
    required this.available,
    this.message,
    this.minutes,
    this.endsAt,
    this.endsClock,
    this.heldAll = false,
    this.remainingLabel,
  });

  factory FullBattery.fromJson(Object? json) {
    final map = asJsonMap(json);
    return FullBattery(
      available: map['available'] == true,
      message: _text(map['message']),
      minutes: _int(map['minutes']),
      endsAt: _int(map['ends_at']),
      endsClock: _text(map['ends_clock']),
      heldAll: map['held_all'] == true,
      remainingLabel: _text(map['remaining_label']),
    );
  }

  final bool available;
  final String? message;
  final int? minutes;
  final int? endsAt;
  final String? endsClock;
  final bool heldAll;
  final String? remainingLabel;
}

/// "Desde as 16h de ontem": the consumption of the period without sun.
class NightBlock {
  const NightBlock({
    required this.status,
    this.message,
    this.title,
    this.fromHour,
    this.toHour,
    this.consumptionKwh = 0,
    this.averageW,
    this.coveragePercent = 100,
    this.batteryKwh = 0,
    this.gridKwh = 0,
    this.hours = const [],
    this.fullBattery,
    this.startEpoch = 0,
    this.windowEndEpoch = 0,
    this.nowEpoch,
    this.previousDate,
    this.nextDate,
  });

  factory NightBlock.fromJson(Object? json) {
    final map = asJsonMap(json);
    final status = BlockStatus.parse(map['status']);
    if (status != BlockStatus.ok) {
      return NightBlock(
        status: status,
        message: _text(map['message']),
        title: _text(map['title']),
        previousDate: _text(map['previous_date']),
        nextDate: _text(map['next_date']),
      );
    }
    return NightBlock(
      status: status,
      message: _text(map['message']),
      title: _text(map['title']),
      fromHour: _int(map['from_hour']),
      toHour: _int(map['to_hour']),
      consumptionKwh: parseNumber(map['consumption_kwh']) ?? 0,
      averageW: parseNumber(map['average_w']),
      coveragePercent: parseNumber(map['coverage_percent']) ?? 100,
      batteryKwh: parseNumber(map['battery_kwh']) ?? 0,
      gridKwh: parseNumber(map['grid_kwh']) ?? 0,
      hours: asJsonMaps(map['hours'])
          .map(NightHour.fromJson)
          .toList(growable: false),
      fullBattery: map['full_battery'] is Map
          ? FullBattery.fromJson(map['full_battery'])
          : null,
      startEpoch: _int(map['start_epoch']) ?? 0,
      windowEndEpoch: _int(map['window_end_epoch']) ?? 0,
      nowEpoch: _int(map['now_epoch']),
      previousDate: _text(map['previous_date']),
      nextDate: _text(map['next_date']),
    );
  }

  final BlockStatus status;
  final String? message;

  /// "Desde as 16h de ontem".
  final String? title;
  final int? fromHour;
  final int? toHour;
  final double consumptionKwh;
  final double? averageW;
  final double coveragePercent;
  final double batteryKwh;
  final double gridKwh;
  final List<NightHour> hours;
  final FullBattery? fullBattery;
  final int startEpoch;
  final int windowEndEpoch;

  /// Set while the period is still running.
  final int? nowEpoch;
  final String? previousDate;
  final String? nextDate;

  /// How many hourly bars the period has.
  int get totalHours =>
      ((windowEndEpoch - startEpoch) / 3600).round().clamp(1, 48);
}
