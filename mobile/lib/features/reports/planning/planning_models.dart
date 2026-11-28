import '../../../shared/formatters.dart';
import '../history/history_models.dart';

/// What the Planejamento tab shows, read from the `planning_summary` of the
/// answer of `/reports/energy`.
///
/// Nothing is calculated here: the consumption of the sun hours and of the
/// rest of the day are the server's, and the number of panels is the power
/// the server worked out divided by the power of one panel (rounded up to a
/// whole panel), as it always was. The sentences are the ones of the website.

/// How many days the bars of Planejamento show at most.
const planningChartDays = 30;

/// "9h": hours are said the way the whole product says them.
String hourText(int hour) => '${hour}h';

/// "Horas de sol: das 9h às 14h · Resto do dia: das 14h às 9h da manhã
/// seguinte (19 horas)".
String windowsSentence(int sunStart, int sunEnd, int restStart, int restEnd) =>
    'Horas de sol: das ${hourText(sunStart)} às ${hourText(sunEnd)} · Resto do dia: das ${hourText(restStart)} às ${hourText(restEnd)} da manhã seguinte (${24 - (sunEnd - sunStart)} horas)';

/// The same sentence from the windows of an answer; null when the answer
/// has none (the screen then says the hours it is asking for).
String? planningWindowsOf(Map<String, dynamic>? report) {
  final summary = asJsonMap(report?['planning_summary']);
  final sun = asJsonMap(summary['day_window']);
  final rest = asJsonMap(summary['night_window']);
  int? hour(Map<String, dynamic> window, String key) =>
      parseNumber(window[key])?.round();
  final values = [
    hour(sun, 'start_hour'),
    hour(sun, 'end_hour'),
    hour(rest, 'start_hour'),
    hour(rest, 'end_hour'),
  ];
  if (values.contains(null)) {
    return null;
  }
  return windowsSentence(values[0]!, values[1]!, values[2]!, values[3]!);
}

/// Whole panels for a required power: rounded up, except when the division
/// is a whole number already (so 2,0000000001 does not become 3).
int wholePanelCount(double required) {
  if (!required.isFinite || required <= 0) {
    return 0;
  }
  final nearest = required.round();
  return (required - nearest).abs() < 1e-9 ? nearest : required.ceil();
}

/// Panels for [kwp] (the power the server asked for) with panels of
/// [panelWatts]; null without a power.
int? panelCount(Object? kwp, int? panelWatts) {
  final power = parseNumber(kwp);
  if (power == null || panelWatts == null || panelWatts <= 0) {
    return null;
  }
  return wholePanelCount(power * 1000 / panelWatts);
}

String panelUnit(int count) => count == 1 ? 'placa' : 'placas';

/// "dados completos" / "dia incompleto": how one part of a day stands.
typedef PartQuality = ({bool ok, String text});

/// The consumption of one part of a day (the sun hours or the rest of it).
class PlanningPart {
  const PlanningPart({this.kwh, this.coverage, this.complete = false});

  factory PlanningPart.fromJson(Object? json) {
    final map = asJsonMap(json);
    return PlanningPart(
      kwh: parseNumber(map['consumption_kwh']),
      coverage: parseNumber(map['coverage_percent']),
      complete: map['complete'] == true,
    );
  }

  final double? kwh;
  final double? coverage;

  /// The part has ended.
  final bool complete;

  /// Ended, with readings at least 95% of the time: it counts for averages.
  bool get isFinal => complete && (coverage ?? 0) >= 95;

  PartQuality get quality {
    final cov = coverage;
    if (cov == null) {
      return (ok: false, text: 'sem leituras');
    }
    if (isFinal) {
      return (ok: true, text: 'dados completos');
    }
    return (
      ok: false,
      text: complete
          ? 'leituras parciais (${histWhole(cov)}%)'
          : 'ainda em andamento (${histWhole(cov)}%)',
    );
  }
}

/// One day: from the start of the sun hours to the start of the next ones.
class PlanningDay {
  const PlanningDay({
    required this.date,
    required this.sun,
    required this.rest,
    required this.scenario,
  });

  factory PlanningDay.fromJson(Map<String, dynamic> json) => PlanningDay(
    date: json['date']?.toString() ?? '',
    sun: PlanningPart.fromJson(json['day']),
    rest: PlanningPart.fromJson(json['night']),
    scenario: asJsonMap(json['solar_scenario']),
  );

  final String date;
  final PlanningPart sun;
  final PlanningPart rest;

  /// `solar_scenario` of the day: the power of panels the server asked for.
  final Map<String, dynamic> scenario;

  bool get isFinal => sun.isFinal && rest.isFinal;
}

/// The average of the complete days of one side.
class PlanningAverage {
  const PlanningAverage({this.kwh, this.days = 0});

  factory PlanningAverage.fromJson(Object? json) {
    final map = asJsonMap(json);
    return PlanningAverage(
      kwh: parseNumber(map['consumption_kwh']),
      days: parseNumber(map['complete_periods'])?.round() ?? 0,
    );
  }

  final double? kwh;
  final int days;
}

/// How many panels a day asks for.
class PanelNeed {
  const PanelNeed({this.forConsumption, this.withRecharge});

  /// Only for the consumption of the sun hours.
  final int? forConsumption;

  /// For the consumption and for charging the battery.
  final int? withRecharge;

  bool get isEmpty => forConsumption == null && withRecharge == null;
}

class PlanningModel {
  PlanningModel._({
    required this.analysisDays,
    required this.plant,
    required this.inverter,
    required this.group,
    required this.days,
    required this.panelWatts,
    required this.sunStart,
    required this.sunEnd,
    required this.restStart,
    required this.restEnd,
    required this.sun,
    required this.rest,
    this.firstDate,
    this.lastDate,
    this.measuredDays = 0,
  });

  /// [inverterId] null is the whole plant.
  static PlanningModel? fromReport(
    Map<String, dynamic> report, {
    required int? inverterId,
    required int panelWatts,
  }) {
    final summary = asJsonMap(report['planning_summary']);
    if (summary.isEmpty) {
      return null;
    }
    final raw = asJsonMaps(summary['inverters']);
    final plant = inverterId == null;
    final chosen = plant
        ? null
        : raw
                  .where((item) => '${item['inverter_id']}' == '$inverterId')
                  .firstOrNull ??
              raw.firstOrNull;
    final group = plant ? asJsonMap(summary['consolidated']) : chosen ?? {};
    final every =
        asJsonMaps(group['daily_periods']).map(PlanningDay.fromJson).toList()
          ..sort((a, b) => a.date.compareTo(b.date));
    // The bars are drawn for the last 30 days: more than that cannot be told
    // apart on a phone. The averages are the server's, for the whole period.
    final days = every.length > planningChartDays
        ? every.sublist(every.length - planningChartDays)
        : every;
    final dayWindow = asJsonMap(summary['day_window']);
    final restWindow = asJsonMap(summary['night_window']);
    int hour(Map<String, dynamic> window, String key, int fallback) =>
        parseNumber(window[key])?.round() ?? fallback;
    return PlanningModel._(
      plant: plant,
      inverter: chosen,
      group: group,
      days: days,
      panelWatts: panelWatts,
      sunStart: hour(dayWindow, 'start_hour', 10),
      sunEnd: hour(dayWindow, 'end_hour', 16),
      restStart: hour(restWindow, 'start_hour', 16),
      restEnd: hour(restWindow, 'end_hour', 10),
      analysisDays:
          parseNumber(summary['days_requested'])?.round() ??
          parseNumber(summary['analysis_days'])?.round() ??
          every.length,
      sun: PlanningAverage.fromJson(group['day']),
      rest: PlanningAverage.fromJson(group['night']),
      firstDate: every.isEmpty ? null : every.first.date,
      lastDate: every.isEmpty ? null : every.last.date,
      measuredDays: every.length,
    );
  }

  final bool plant;

  /// The chosen inverter (null for the whole plant).
  final Map<String, dynamic>? inverter;
  final Map<String, dynamic> group;
  final List<PlanningDay> days;
  final int panelWatts;
  final int sunStart;
  final int sunEnd;
  final int restStart;
  final int restEnd;

  /// The days the average is made from (the period asked for).
  final int analysisDays;
  final PlanningAverage sun;
  final PlanningAverage rest;

  /// First and last of the days of the period (the bars only show the last
  /// [planningChartDays] of them).
  final String? firstDate;
  final String? lastDate;
  final int measuredDays;

  /// The bars show fewer days than the average is made from.
  bool get chartIsTrimmed => measuredDays > days.length;

  String get who => plant
      ? 'Soma dos inversores da planta'
      : inverter?['name']?.toString() ?? '';

  /// "9h às 14h" (said "das 9h às 14h").
  String get sunText => '${hourText(sunStart)} às ${hourText(sunEnd)}';

  /// "14h às 9h" (said "das 14h às 9h da manhã seguinte").
  String get restText => '${hourText(restStart)} às ${hourText(restEnd)}';

  int get restHours => 24 - (sunEnd - sunStart);

  /// "Horas de sol: das 9h às 14h · Resto do dia: ... (19 horas)".
  String get windowsText =>
      windowsSentence(sunStart, sunEnd, restStart, restEnd);

  bool get hasDays => days.isNotEmpty;

  bool get anyIncomplete => days.any((day) => !day.isFinal);

  PlanningDay? dayOf(String? date) =>
      days.where((day) => day.date == date).firstOrNull;

  /// The last complete day, else the last one there is.
  String? get defaultDate {
    for (var i = days.length - 1; i >= 0; i--) {
      if (days[i].isFinal) {
        return days[i].date;
      }
    }
    return days.isEmpty ? null : days.last.date;
  }

  PanelNeed needOf(PlanningDay day) => PanelNeed(
    forConsumption: panelCount(
      day.scenario['day_window_minimum_kwp'],
      panelWatts,
    ),
    withRecharge: panelCount(
      day.scenario['minimum_kwp_with_battery_recharge'],
      panelWatts,
    ),
  );

  /// The panels of one inverter come from its own battery and sun.
  Map<String, dynamic> get solar => asJsonMap(inverter?['solar']);

  Map<String, dynamic> get battery => asJsonMap(inverter?['battery']);

  String get panelWattsText => '$panelWatts W';
}

/// "qui 26/11".
String planningShortDay(String iso) {
  final p = dayParts(iso);
  return '${p.weekday} ${dayMonth(iso)}';
}

/// The server names where a charge limit comes from ("limite de carga FV do
/// inversor"): "FV" and "PV" are said "solar" on the screen.
String plainLimitSource(String text) =>
    text.replaceAll(RegExp(r'\b(FV|PV)\b'), 'solar');

/// "26 de nov. de 2026".
String planningLongDay(String iso) {
  final p = dayParts(iso);
  return '${shortDate(iso)} de ${p.year}';
}

/// The top of the vertical axis, a round number above the tallest bar.
double planningMax(double peak) {
  const steps = [
    1,
    2,
    3,
    4,
    5,
    6,
    8,
    10,
    12,
    14,
    16,
    20,
    25,
    30,
    40,
    50,
    60,
    80,
    100,
    150,
    200,
  ];
  for (final step in steps) {
    if (step >= peak * 1.06) {
      return step.toDouble();
    }
  }
  return (peak * 1.06 / 50).ceilToDouble() * 50;
}
