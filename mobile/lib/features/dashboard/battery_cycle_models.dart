import '../../shared/formatters.dart';

/// How one inverter used its battery during a 16h→16h cycle.
///
/// `battery`: ran on the battery the whole cycle; `mixed`: some hours on the
/// battery, the rest with the grid connected; `gridOnly`: the battery was not
/// used (the grid fed the house all cycle long).
enum BatteryUsage {
  battery,
  mixed,
  gridOnly,
  unknown;

  static BatteryUsage parse(Object? value) => switch (value?.toString()) {
    'battery' => battery,
    'mixed' => mixed,
    'grid_only' => gridOnly,
    _ => unknown,
  };
}

String? _text(Object? value) {
  final text = value?.toString().trim();
  return text == null || text.isEmpty ? null : text;
}

/// One stretch of the cycle in which the house ran on the battery.
class BatteryUsePeriod {
  const BatteryUsePeriod({
    this.startsAt,
    this.endsAt,
    this.label,
    this.hours,
    this.dischargedKwh,
  });

  factory BatteryUsePeriod.fromJson(Object? json) {
    final map = asJsonMap(json);
    return BatteryUsePeriod(
      startsAt: _text(map['starts_at']),
      endsAt: _text(map['ends_at']),
      label: _text(map['label']),
      hours: parseNumber(map['hours']),
      dischargedKwh: parseNumber(map['discharged_kwh']),
    );
  }

  final String? startsAt;
  final String? endsAt;

  /// "19:42–23:10", straight from the server.
  final String? label;
  final double? hours;
  final double? dischargedKwh;
}

/// The part of the cycle in which the battery was in use.
class BatteryUse {
  const BatteryUse({
    this.hours,
    this.dischargedKwh,
    this.chargedKwh,
    this.loadKwh,
    this.socStartPercent,
    this.socMinPercent,
    this.socMinAtLabel,
    this.periods = const [],
    this.periodsOmitted = 0,
  });

  factory BatteryUse.fromJson(Object? json) {
    final map = asJsonMap(json);
    return BatteryUse(
      hours: parseNumber(map['hours']),
      dischargedKwh: parseNumber(map['discharged_kwh']),
      chargedKwh: parseNumber(map['charged_kwh']),
      loadKwh: parseNumber(map['load_kwh']),
      socStartPercent: parseNumber(map['soc_start_percent']),
      socMinPercent: parseNumber(map['soc_min_percent']),
      socMinAtLabel: _text(map['soc_min_at_label']),
      periods: asJsonMaps(map['periods'])
          .map(BatteryUsePeriod.fromJson)
          .toList(growable: false),
      periodsOmitted: _omittedCount(map['periods_omitted']),
    );
  }

  /// `periods_omitted` is `{count, hours, discharged_kwh}`; a bare number is
  /// accepted too.
  static int _omittedCount(Object? value) {
    final count = value is Map ? value['count'] : value;
    return parseNumber(count)?.round() ?? 0;
  }

  final double? hours;
  final double? dischargedKwh;

  /// Charged while the house ran on the battery (often 0).
  final double? chargedKwh;
  final double? loadKwh;
  final double? socStartPercent;
  final double? socMinPercent;
  final String? socMinAtLabel;
  final List<BatteryUsePeriod> periods;

  /// How many periods the server left out of [periods].
  final int periodsOmitted;

  /// False for the all-zero block the server sends when the battery was not
  /// used (or there are no readings).
  bool get hasUse =>
      (hours ?? 0) > 0 ||
      (dischargedKwh ?? 0) > 0 ||
      (chargedKwh ?? 0) > 0 ||
      (loadKwh ?? 0) > 0 ||
      periods.isNotEmpty ||
      socStartPercent != null ||
      socMinPercent != null;
}

/// The part of the cycle in which the grid was connected.
class GridConnected {
  const GridConnected({
    this.hours,
    this.consumptionKwh,
    this.gridKwh,
    this.chargedKwh,
    this.dischargedKwh,
  });

  factory GridConnected.fromJson(Object? json) {
    final map = asJsonMap(json);
    return GridConnected(
      hours: parseNumber(map['hours']),
      consumptionKwh: parseNumber(map['consumption_kwh']),
      gridKwh: parseNumber(map['grid_kwh']),
      chargedKwh: parseNumber(map['charged_kwh']),
      dischargedKwh: parseNumber(map['discharged_kwh']),
    );
  }

  final double? hours;
  final double? consumptionKwh;
  final double? gridKwh;
  final double? chargedKwh;
  final double? dischargedKwh;

  /// True when the server measured anything for the grid-connected stretch.
  bool get hasValues =>
      hours != null ||
      consumptionKwh != null ||
      gridKwh != null ||
      chargedKwh != null ||
      dischargedKwh != null;
}

/// One inverter (one battery bank) in a cycle. Never summed with another.
class BatteryCycleInverter {
  const BatteryCycleInverter({
    required this.name,
    required this.usage,
    this.inverterId,
    this.coveragePercent,
    this.consumptionKwh,
    this.solarKwh,
    this.socStartPercent,
    this.socMinPercent,
    this.socMinAt,
    this.socMinAtLabel,
    this.socEndPercent,
    this.batteryUse,
    this.gridConnected,
  });

  factory BatteryCycleInverter.fromJson(Object? json) {
    final map = asJsonMap(json);
    return BatteryCycleInverter(
      inverterId: parseNumber(map['inverter_id'])?.round(),
      name: _text(map['name']) ?? 'Inversor',
      usage: BatteryUsage.parse(map['usage']),
      coveragePercent: parseNumber(map['coverage_percent']),
      consumptionKwh: parseNumber(map['consumption_kwh']),
      solarKwh: parseNumber(map['solar_kwh']),
      socStartPercent: parseNumber(map['soc_start_percent']),
      socMinPercent: parseNumber(map['soc_min_percent']),
      socMinAt: _text(map['soc_min_at']),
      socMinAtLabel: _text(map['soc_min_at_label']),
      socEndPercent: parseNumber(map['soc_end_percent']),
      batteryUse: asJsonMap(map['battery_use']).isEmpty
          ? null
          : BatteryUse.fromJson(map['battery_use']),
      gridConnected: asJsonMap(map['grid_connected']).isEmpty
          ? null
          : GridConnected.fromJson(map['grid_connected']),
    );
  }

  final int? inverterId;
  final String name;
  final BatteryUsage usage;
  final double? coveragePercent;

  /// Consumption of the whole cycle.
  final double? consumptionKwh;
  final double? solarKwh;

  /// Whole-cycle SoC (the battery-use block has its own, narrower figures).
  final double? socStartPercent;
  final double? socMinPercent;
  final String? socMinAt;
  final String? socMinAtLabel;
  final double? socEndPercent;
  final BatteryUse? batteryUse;
  final GridConnected? gridConnected;

  /// False for an inverter the server lists without any reading in the
  /// cycle: null totals and SoC, an all-zero `battery_use` and an all-null
  /// `grid_connected`.
  bool get hasReadings =>
      consumptionKwh != null ||
      solarKwh != null ||
      coveragePercent != null ||
      socStartPercent != null ||
      socMinPercent != null ||
      socEndPercent != null ||
      (batteryUse?.hasUse ?? false) ||
      (gridConnected?.hasValues ?? false);
}

class BatteryCycleTotals {
  const BatteryCycleTotals({
    this.consumptionKwh,
    this.solarKwh,
    this.batteryHours,
    this.batteryDischargedKwh,
    this.gridConsumptionKwh,
  });

  factory BatteryCycleTotals.fromJson(Object? json) {
    final map = asJsonMap(json);
    return BatteryCycleTotals(
      consumptionKwh: parseNumber(map['consumption_kwh']),
      solarKwh: parseNumber(map['solar_kwh']),
      batteryHours: parseNumber(map['battery_hours']),
      batteryDischargedKwh: parseNumber(map['battery_discharged_kwh']),
      gridConsumptionKwh: parseNumber(map['grid_consumption_kwh']),
    );
  }

  final double? consumptionKwh;
  final double? solarKwh;
  final double? batteryHours;
  final double? batteryDischargedKwh;
  final double? gridConsumptionKwh;
}

/// Response of `GET /plants/{plant}/reports/battery-cycle`.
class BatteryCycle {
  const BatteryCycle({
    required this.label,
    required this.complete,
    required this.inverters,
    required this.totals,
    this.cycleDate,
    this.startsAt,
    this.endsAt,
    this.previousDate,
    this.nextDate,
  });

  factory BatteryCycle.fromJson(Map<String, dynamic> json) => BatteryCycle(
    cycleDate: _text(json['cycle_date']),
    startsAt: _text(json['starts_at']),
    endsAt: _text(json['ends_at']),
    label: _text(json['label']) ?? '',
    complete: json['complete'] == true,
    previousDate: _text(json['previous_date']),
    nextDate: _text(json['next_date']),
    inverters: asJsonMaps(json['inverters'])
        .map(BatteryCycleInverter.fromJson)
        .toList(growable: false),
    totals: BatteryCycleTotals.fromJson(json['totals']),
  );

  /// Day (yyyy-MM-dd) on which the 16h→16h cycle starts; also the `date`
  /// the Relatórios screen uses for `battery_cycle`.
  final String? cycleDate;
  final String? startsAt;
  final String? endsAt;

  /// "26/11 16h → 27/11 16h".
  final String label;
  final bool complete;
  final String? previousDate;
  final String? nextDate;
  final List<BatteryCycleInverter> inverters;
  final BatteryCycleTotals totals;
}
