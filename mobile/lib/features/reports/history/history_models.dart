import 'dart:math' as math;

import 'package:intl/intl.dart';

import '../../../shared/formatters.dart';

/// What the Histórico tab shows, read from the answer of `/reports/energy`.
///
/// Nothing is calculated here that the server did not already send: the
/// "Horas de sol" and "Resto do dia" numbers are the `day` and `night` values
/// of the answer, and the only sum is of those two (the total). The sentences
/// are the ones of the website, so both say the same thing.

const _monthNames = [
  'janeiro',
  'fevereiro',
  'março',
  'abril',
  'maio',
  'junho',
  'julho',
  'agosto',
  'setembro',
  'outubro',
  'novembro',
  'dezembro',
];
const _monthShort = [
  'jan',
  'fev',
  'mar',
  'abr',
  'mai',
  'jun',
  'jul',
  'ago',
  'set',
  'out',
  'nov',
  'dez',
];
const _weekdayShort = ['dom', 'seg', 'ter', 'qua', 'qui', 'sex', 'sáb'];

final _kwhFormat = NumberFormat.decimalPatternDigits(
  locale: 'pt_BR',
  decimalDigits: 2,
);
final _wholeFormat = NumberFormat.decimalPatternDigits(
  locale: 'pt_BR',
  decimalDigits: 0,
);

/// "9,10": always two decimals, "—" when there is no value.
String histKwh(num? value) => value == null ? '—' : _kwhFormat.format(value);

String histWhole(num value) => _wholeFormat.format(value.round());

/// A calendar day written as year-month-day.
typedef DayParts = ({int year, int month, int day, String weekday});

DayParts dayParts(String iso) {
  final raw = iso.split('-').map(int.tryParse).toList();
  final y = raw.isNotEmpty ? raw[0] ?? 1970 : 1970;
  final m = raw.length > 1 ? raw[1] ?? 1 : 1;
  final d = raw.length > 2 ? raw[2] ?? 1 : 1;
  final moment = DateTime.utc(y, m, d, 12);
  return (
    year: y,
    month: m.clamp(1, 12),
    day: d,
    weekday: _weekdayShort[moment.weekday % 7],
  );
}

/// "27 de novembro de 2026".
String longDate(String iso) {
  final p = dayParts(iso);
  return '${p.day} de ${_monthNames[p.month - 1]} de ${p.year}';
}

/// "27 de nov." (inside "16h de 27 de nov. às 16h do dia seguinte").
String shortDate(String iso) {
  final p = dayParts(iso);
  return '${p.day} de ${_monthShort[p.month - 1]}.';
}

/// "27/11".
String dayMonth(String iso) {
  final p = dayParts(iso);
  return '${p.day.toString().padLeft(2, '0')}/${p.month.toString().padLeft(2, '0')}';
}

/// "qui, 26 de nov.".
String weekdayDate(String iso) {
  final p = dayParts(iso);
  return '${p.weekday}, ${p.day} de ${_monthShort[p.month - 1]}.';
}

/// "outubro de 2026" for a "2026-10" key.
String monthYear(String key) {
  final month = int.tryParse(key.substring(5, 7)) ?? 1;
  return '${_monthNames[month.clamp(1, 12) - 1]} de ${key.substring(0, 4)}';
}

/// "11h às 12h".
String hourSpan(int hour) => '${hour}h às ${hour + 1}h';

/// "jan", "fev"...: [key] is "2026-01".
String monthAbbreviation(String key) =>
    _monthShort[(int.tryParse(key.substring(5, 7)) ?? 1).clamp(1, 12) - 1];

/// How an hour of the chart stands.
enum HourState { none, live, short, gaps, ok }

/// How a day or a month of the chart stands.
enum GroupState { none, open, cut, gaps, ok }

class HistoryHour {
  const HistoryHour({
    required this.index,
    required this.date,
    required this.hour,
    required this.sun,
    required this.kwh,
    required this.solar,
    required this.state,
  });

  final int index;

  /// yyyy-MM-dd of the hour (Brasília).
  final String date;
  final int hour;

  /// Inside the "Horas de sol" window.
  final bool sun;
  final double? kwh;

  /// What the panels gave in that hour (only drawn in the 16h–16h view).
  final double? solar;
  final HourState state;

  bool get incomplete =>
      state == HourState.live ||
      state == HourState.short ||
      state == HourState.gaps;

  String get stateText => switch (state) {
    HourState.none => 'sem leituras nessa hora',
    HourState.live => 'hora em andamento',
    HourState.short => 'só parte dessa hora entra na conta',
    HourState.gaps => 'faltam leituras em parte dessa hora',
    HourState.ok => '',
  };
}

class HistoryGroup {
  const HistoryGroup({
    required this.index,
    required this.key,
    required this.sun,
    required this.rest,
    required this.state,
    required this.byDay,
  });

  final int index;

  /// yyyy-MM-dd for a day, yyyy-MM for a month.
  final String key;
  final double? sun;
  final double? rest;
  final GroupState state;
  final bool byDay;

  double? get total =>
      sun == null && rest == null ? null : (sun ?? 0) + (rest ?? 0);

  bool get incomplete => state != GroupState.ok && state != GroupState.none;

  String get stateText => switch (state) {
    GroupState.none => 'sem leituras',
    GroupState.open =>
      byDay ? 'dia ainda em andamento' : 'mês ainda em andamento',
    GroupState.cut => 'só parte dos dias desse mês entra na conta',
    GroupState.gaps => 'faltam leituras em parte desse período',
    GroupState.ok => '',
  };
}

class HistoryModel {
  HistoryModel._({
    required this.scale,
    required this.mode,
    required this.sunStart,
    required this.sunEnd,
    required this.ids,
    required this.who,
    required this.selectedDate,
    required this.today,
    required this.hours,
    required this.groups,
    required this.sun,
    required this.rest,
    required this.coverage,
    required this.ongoing,
    required this.trimmedKey,
    required this.avgDaysSun,
    required this.avgDaysRest,
    required this.generatedAt,
  });

  /// Builds the view of [data].
  ///
  /// [scale], [dateMode] and [selectedDate] are what the screen asked for;
  /// the answer's own values win when it has them.
  factory HistoryModel.fromReport(
    Map<String, dynamic> data, {
    String scale = 'date',
    String dateMode = 'day',
    String? selectedDate,
    int sunStart = 10,
    int sunEnd = 16,
    String? inverterName,
  }) {
    final realScale = data['scale']?.toString() ?? scale;
    final realMode = realScale == 'date'
        ? (data['date_mode']?.toString() ?? dateMode)
        : 'day';
    final start = parseNumber(data['day_start_hour'])?.round() ?? sunStart;
    final end = parseNumber(data['day_end_hour'])?.round() ?? sunEnd;
    final ids = [
      for (final id in (data['inverter_ids'] as List? ?? const []))
        if (int.tryParse('$id') != null) int.parse('$id'),
    ];
    final inverters = asJsonMaps(data['inverters']);
    String nameOf(int id) {
      final found = inverters
          .where((item) => '${item['id']}' == '$id')
          .firstOrNull;
      final nick = found?['nickname']?.toString().trim() ?? '';
      if (nick.isNotEmpty) {
        return nick;
      }
      return found?['name']?.toString() ?? 'Inversor $id';
    }

    final who = ids.length > 1
        ? 'Planta inteira · ${ids.length} inversores somados'
        : ids.length == 1
        ? (inverterName != null && inverters.isEmpty
              ? inverterName
              : nameOf(ids.first))
        : '';
    final generated =
        DateTime.tryParse(data['generated_at']?.toString() ?? '')?.toUtc() ??
        DateTime.now().toUtc();
    // Brasília is UTC-3 all year.
    final todayMoment = generated.subtract(const Duration(hours: 3));
    final today = DateFormat('yyyy-MM-dd').format(todayMoment);
    final chosen = data['selected_date']?.toString() ?? selectedDate ?? today;
    final hourly = realScale == 'hour' || realScale == 'date';
    final cycle = realScale == 'date' && realMode == 'battery_cycle';
    final night = realScale == 'date' && realMode == 'battery_night';

    if (hourly) {
      final totals = asJsonMap(
        realScale == 'hour'
            ? (data['last_24_hours'] ?? data['hourly_totals'])
            : data['hourly_totals'],
      );
      final daySide = asJsonMap(totals['day']);
      final restSide = asJsonMap(totals['night']);
      final sun = parseNumber(daySide['consumption_kwh']);
      final rest = parseNumber(restSide['consumption_kwh']);
      final covered =
          (parseNumber(daySide['covered_seconds']) ?? 0) +
          (parseNumber(restSide['covered_seconds']) ?? 0);
      final expected =
          (parseNumber(daySide['expected_seconds']) ?? 0) +
          (parseNumber(restSide['expected_seconds']) ?? 0);
      final n = math.max(1, ids.length);
      final nowMs = generated.millisecondsSinceEpoch;
      final points = <HistoryHour>[];
      for (final (i, row) in asJsonMaps(data['hourly']).indexed) {
        final text = row['start']?.toString() ?? '';
        final hour = text.length >= 13
            ? int.tryParse(text.substring(11, 13))
            : null;
        final startMs = DateTime.tryParse(text)?.millisecondsSinceEpoch;
        final expectedSeconds = parseNumber(row['expected_seconds']) ?? 0;
        final kwh = parseNumber(row['consumption_kwh']);
        final cov = parseNumber(row['coverage_percent']) ?? 0;
        final short = expectedSeconds > 0 && expectedSeconds < 3600 * n - 1;
        final live = startMs != null && startMs + 3600000 > nowMs;
        points.add(
          HistoryHour(
            index: i,
            date: text.length >= 10 ? text.substring(0, 10) : chosen,
            hour: hour ?? 0,
            sun: (hour ?? -1) >= start && (hour ?? -1) < end,
            kwh: kwh,
            solar: parseNumber(row['solar_kwh']),
            state: kwh == null
                ? HourState.none
                : live
                ? HourState.live
                : short
                ? HourState.short
                : cov < 95
                ? HourState.gaps
                : HourState.ok,
          ),
        );
      }
      var ongoing = realScale == 'hour';
      if (realScale == 'date') {
        final midnight = DateTime.tryParse('${chosen}T00:00:00-03:00');
        if (midnight != null) {
          final endMs =
              midnight.millisecondsSinceEpoch +
              (cycle ? 40 : (night ? 34 : 24)) * 3600000;
          ongoing = endMs > nowMs;
        }
      }
      return HistoryModel._(
        scale: realScale,
        mode: realMode,
        sunStart: start,
        sunEnd: end,
        ids: ids,
        who: who,
        selectedDate: chosen,
        today: today,
        hours: points,
        groups: const [],
        sun: sun,
        rest: rest,
        coverage: expected > 0 ? math.min(100, covered / expected * 100) : null,
        ongoing: ongoing,
        trimmedKey: null,
        avgDaysSun: 0,
        avgDaysRest: 0,
        generatedAt: generated,
      );
    }

    // Days (7 days) or months (last year, this year).
    final byDay = realScale == 'day';
    final order = <String>[];
    final sunSum = <String, double?>{};
    final restSum = <String, double?>{};
    final loadSeconds = <String, double>{};
    final expectedSeconds = <String, double>{};
    final open = <String, bool>{};
    final dates = <String, Set<String>>{};
    var loadAll = 0.0;
    var expectedAll = 0.0;
    for (final period in asJsonMaps(data['periods'])) {
      final date = period['date']?.toString() ?? '';
      if (date.length < 10) {
        continue;
      }
      final key = byDay ? date : date.substring(0, 7);
      if (!sunSum.containsKey(key)) {
        order.add(key);
        sunSum[key] = null;
        restSum[key] = null;
        loadSeconds[key] = 0;
        expectedSeconds[key] = 0;
        open[key] = false;
        dates[key] = <String>{};
      }
      dates[key]!.add(date);
      final kwh = parseNumber(period['consumption_kwh']);
      if (kwh != null) {
        if (period['period'] == 'day') {
          sunSum[key] = (sunSum[key] ?? 0) + kwh;
        } else {
          restSum[key] = (restSum[key] ?? 0) + kwh;
        }
      }
      final load = parseNumber(period['load_seconds']) ?? 0;
      final expected = parseNumber(period['expected_sensor_seconds']) ?? 0;
      loadSeconds[key] = loadSeconds[key]! + load;
      expectedSeconds[key] = expectedSeconds[key]! + expected;
      loadAll += load;
      expectedAll += expected;
      if (period['complete'] != true) {
        open[key] = true;
      }
    }
    var groups = <HistoryGroup>[];
    for (final key in order) {
      final total = sunSum[key] == null && restSum[key] == null
          ? null
          : (sunSum[key] ?? 0) + (restSum[key] ?? 0);
      final cov = expectedSeconds[key]! > 0
          ? loadSeconds[key]! / expectedSeconds[key]! * 100
          : null;
      final daysInMonth = byDay
          ? 1
          : DateTime.utc(
              int.parse(key.substring(0, 4)),
              int.parse(key.substring(5, 7)) + 1,
              0,
            ).day;
      final cut = !byDay && dates[key]!.length < daysInMonth;
      groups.add(
        HistoryGroup(
          index: groups.length,
          key: key,
          sun: sunSum[key],
          rest: restSum[key],
          byDay: byDay,
          state: total == null
              ? GroupState.none
              : open[key]!
              ? GroupState.open
              : cut
              ? GroupState.cut
              : cov != null && cov < 95
              ? GroupState.gaps
              : GroupState.ok,
        ),
      );
    }
    final firstData = groups.indexWhere((g) => g.state != GroupState.none);
    final trimmed = firstData > 0 ? groups[firstData].key : null;
    if (firstData > 0) {
      groups = groups.sublist(firstData);
    }
    groups = [
      for (final (i, g) in groups.indexed)
        HistoryGroup(
          index: i,
          key: g.key,
          sun: g.sun,
          rest: g.rest,
          byDay: g.byDay,
          state: g.state,
        ),
    ];
    final averages = asJsonMap(data['period_averages']);
    final avgDay = asJsonMap(averages['day']);
    final avgNight = asJsonMap(averages['night']);
    return HistoryModel._(
      scale: realScale,
      mode: realMode,
      sunStart: start,
      sunEnd: end,
      ids: ids,
      who: who,
      selectedDate: chosen,
      today: today,
      hours: const [],
      groups: groups,
      sun: parseNumber(avgDay['consumption_kwh']),
      rest: parseNumber(avgNight['consumption_kwh']),
      coverage: expectedAll > 0
          ? math.min(100, loadAll / expectedAll * 100)
          : null,
      ongoing: false,
      trimmedKey: trimmed,
      avgDaysSun: parseNumber(avgDay['complete_periods'])?.round() ?? 0,
      avgDaysRest: parseNumber(avgNight['complete_periods'])?.round() ?? 0,
      generatedAt: generated,
    );
  }

  /// hour, date, day, month or year.
  final String scale;

  /// day, battery_night or battery_cycle (only meaningful for one chosen day).
  final String mode;
  final int sunStart;
  final int sunEnd;
  final List<int> ids;

  /// "127v" or "Planta inteira · 2 inversores somados".
  final String who;
  final String selectedDate;
  final String today;
  final List<HistoryHour> hours;
  final List<HistoryGroup> groups;

  /// Horas de sol: the value for the period (hour by hour views) or the
  /// average of the complete days (day by day and month by month views).
  final double? sun;
  final double? rest;

  /// Percent of the expected readings that arrived.
  final double? coverage;
  final bool ongoing;

  /// The first month with readings when the older ones are empty.
  final String? trimmedKey;
  final int avgDaysSun;
  final int avgDaysRest;
  final DateTime generatedAt;

  bool get isHourly => scale == 'hour' || scale == 'date';
  bool get isCycle => scale == 'date' && mode == 'battery_cycle';
  bool get isNight => scale == 'date' && mode == 'battery_night';
  bool get isCivilDay => scale == 'date' && mode == 'day';
  bool get byDay => scale == 'day';

  /// "9h às 14h".
  String get sunText => '${sunStart}h às ${sunEnd}h';

  double? get total =>
      sun == null && rest == null ? null : (sun ?? 0) + (rest ?? 0);

  bool get hasData => isHourly
      ? hours.any((p) => p.kwh != null)
      : groups.any((g) => g.total != null);

  bool get multiDate => hours.map((p) => p.date).toSet().length > 1;

  /// Sum of the panels' generation of the hours that came (16h–16h view).
  double get panelsTotal => hours.fold(0, (t, p) => t + (p.solar ?? 0));

  bool get hasPanels =>
      isCycle || hours.any((p) => p.solar != null && p.solar! > 0);

  HistoryHour? get peak {
    HistoryHour? best;
    for (final p in hours) {
      if (p.kwh != null && (best == null || p.kwh! > best.kwh!)) {
        best = p;
      }
    }
    return best;
  }

  /// The "Resto do dia" average of the day by day views is not shown when
  /// there is no complete day.
  double? get averageTotal => isHourly ? null : total;

  /// All the bars that appear in the chart, added up.
  double get sumTotal => groups.fold(0, (t, g) => t + (g.total ?? 0));

  bool get hasGaps => coverage != null && coverage! < 95;

  bool get anyIncomplete => isHourly
      ? hours.any((p) => p.incomplete)
      : groups.any((g) => g.incomplete);

  /// Runs of at least three sun hours, as inclusive index pairs (the shaded
  /// band behind the bars).
  List<(int, int)> get sunRuns {
    final runs = <(int, int)>[];
    int? from;
    for (final (i, p) in hours.indexed) {
      if (p.sun && from == null) {
        from = i;
      }
      if (from != null && (!p.sun || i == hours.length - 1)) {
        final to = p.sun ? i : i - 1;
        if (to - from + 1 >= 3) {
          runs.add((from, to));
        }
        from = null;
      }
    }
    return runs;
  }

  // ------------------------------------------------------------ the words

  String get title {
    if (scale == 'hour') {
      return 'Consumo das últimas 24 horas';
    }
    if (isCycle) {
      return 'Consumo das 16h de ${shortDate(selectedDate)} às 16h do dia seguinte';
    }
    if (isNight) {
      return 'Consumo das 16h de ${shortDate(selectedDate)} às 10h do dia seguinte';
    }
    if (isCivilDay) {
      return selectedDate == today
          ? 'Consumo de hoje'
          : 'Consumo em ${longDate(selectedDate)}';
    }
    return switch (scale) {
      'day' => 'Consumo médio por dia',
      'month' => 'Consumo médio por dia no último ano',
      _ => 'Consumo médio por dia neste ano',
    };
  }

  String get sentence {
    if (scale == 'hour') {
      return 'Soma de todas as horas, até agora.';
    }
    if (isCycle || isNight) {
      return 'Soma de todas as horas dessa janela${ongoing ? ', até agora' : ''}.';
    }
    if (isCivilDay) {
      return selectedDate == today
          ? 'Soma das horas de hoje, da meia-noite até agora.'
          : 'Soma das 24 horas desse dia.';
    }
    final span = switch (scale) {
      'day' => 'dos últimos 7 dias',
      'month' => 'do último ano',
      _ => 'deste ano',
    };
    return 'Média dos dias completos $span: as horas de sol mais o resto do dia que vem depois, até as ${sunStart}h da manhã seguinte.';
  }

  /// The heading of the chart card.
  String get chartTitle {
    if (scale == 'hour') {
      return 'Hora a hora · últimas 24 horas';
    }
    if (isCycle) {
      return 'Hora a hora, com a geração das placas';
    }
    if (isNight) {
      return 'Hora a hora, das 16h às 10h';
    }
    if (isCivilDay) {
      return 'Hora a hora · ${longDate(selectedDate)}';
    }
    return switch (scale) {
      'day' => 'Dia a dia · últimos 7 dias',
      'month' => 'Mês a mês · último ano',
      _ => 'Mês a mês · este ano',
    };
  }

  /// What "Resto do dia" means for this view.
  String get restWords {
    if (scale == 'hour') {
      return 'todas as outras horas, fora das $sunText';
    }
    if (isCycle || isNight) {
      return 'as horas dessa janela fora das $sunText';
    }
    if (isCivilDay) {
      return 'de 0h às ${sunStart}h e de ${sunEnd}h às 24h';
    }
    return 'das ${sunEnd}h às ${sunStart}h da manhã seguinte';
  }

  /// Short notes under the cards of the hero.
  List<String> get notes {
    final out = <String>[];
    const gaps =
        'Faltam leituras em parte desse período; o consumo real pode ser um pouco maior que o mostrado.';
    if (isHourly) {
      if (hasGaps) {
        out.add(gaps);
      }
      return out;
    }
    if (total == null) {
      out.add(
        'Ainda não há um dia completo com leituras suficientes para calcular a média.',
      );
    } else {
      final a = avgDaysSun;
      final b = avgDaysRest;
      out.add(
        a == b
            ? 'Média de $a ${a == 1 ? 'dia completo' : 'dias completos'}. Dias incompletos ficam de fora.'
            : 'Média de $a dias nas horas de sol e $b no resto do dia. Dias incompletos ficam de fora.',
      );
    }
    if (hasData) {
      out.add(
        'Somando tudo o que aparece no gráfico: ${histKwh(sumTotal)} kWh.',
      );
    }
    if (hasGaps) {
      out.add(gaps);
    }
    return out;
  }

  String get chartSemantics {
    if (isHourly) {
      final p = peak;
      final top = p == null
          ? ''
          : ' Maior consumo: ${hourSpan(p.hour)}, ${histKwh(p.kwh)} kWh.';
      return '$chartTitle, em kWh. Total ${histKwh(total)} kWh: ${histKwh(sun)} nas horas de sol e ${histKwh(rest)} no resto do dia.$top';
    }
    return '$chartTitle, em kWh. Média por dia: ${histKwh(averageTotal)} kWh.';
  }

  /// "Atualizado às 19:43 · horário de Brasília".
  String get updatedText => _updatedText(generatedAt);
}

String _updatedText(DateTime moment) {
  final local = moment.toUtc().subtract(const Duration(hours: 3));
  return 'Atualizado às ${DateFormat('HH:mm').format(local)} · horário de Brasília';
}

/// The "Atualizado às ..." line of an answer, null without one.
String? updatedText(Map<String, dynamic>? report) {
  final moment = DateTime.tryParse(report?['generated_at']?.toString() ?? '');
  return moment == null ? null : _updatedText(moment);
}

/// The top of the vertical axis: the first "round" step above the peak.
double niceMax(double peak) {
  const steps = [
    0.5, 1, 2, 3, 4, 5, 6, 8, 10, 12, 15, 20, 25, 30, 40, 50, 60, 80, 100, //
    120, 150, 200, 250, 300, 400, 500, 600, 800, 1000, 1500, 2000, 3000, 5000,
  ];
  for (final step in steps) {
    if (step >= peak * 1.14) {
      return step.toDouble();
    }
  }
  return (peak * 1.14 / 1000).ceilToDouble() * 1000;
}

/// "1,5" / "3": the axis labels.
String axisNumber(double value) {
  final rounded = (value * 100).round() / 100;
  final text = rounded == rounded.roundToDouble()
      ? rounded.toStringAsFixed(0)
      : rounded.toString();
  return text.replaceAll('.', ',');
}
