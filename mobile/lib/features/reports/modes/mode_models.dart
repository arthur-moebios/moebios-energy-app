import 'package:intl/intl.dart';

/// Typed view of GET /plants/{plant}/inverters/{inverter}/modes.
///
/// Every parser is tolerant: missing keys, nulls and wrong types become
/// harmless defaults so a partial payload never crashes the screen.

Map<String, dynamic> _map(Object? value) {
  if (value is Map<String, dynamic>) {
    return value;
  }
  if (value is Map) {
    return value.map((key, item) => MapEntry(key.toString(), item));
  }
  return const <String, dynamic>{};
}

List<Map<String, dynamic>> _maps(Object? value) => value is List
    ? value.whereType<Map>().map(_map).toList(growable: false)
    : const <Map<String, dynamic>>[];

String? _str(Object? value) {
  if (value == null) {
    return null;
  }
  final text = value.toString();
  return text.isEmpty ? null : text;
}

double? _num(Object? value) {
  if (value is num && value.isFinite) {
    return value.toDouble();
  }
  if (value is String) {
    final parsed = double.tryParse(value);
    return parsed != null && parsed.isFinite ? parsed : null;
  }
  return null;
}

int? _int(Object? value) => _num(value)?.round();

bool _bool(Object? value) => value == true || value == 1 || value == '1';

List<double> _series(Object? value) => value is List
    ? value.map((item) => _num(item) ?? 0.0).toList(growable: false)
    : const <double>[];

class ModesTitledText {
  const ModesTitledText({required this.title, required this.body});

  factory ModesTitledText.fromJson(Object? json) {
    final map = _map(json);
    return ModesTitledText(
      title: _str(map['title']) ?? '',
      body: _str(map['body']) ?? '',
    );
  }

  static ModesTitledText? maybe(Object? json) {
    final value = ModesTitledText.fromJson(json);
    return value.body.isEmpty ? null : value;
  }

  final String title;
  final String body;
}

class ModesPanels {
  const ModesPanels({
    this.enabled = false,
    this.count = 0,
    this.moduleWp = 460,
    this.allowedModuleWp = const [],
    this.registeredModules = 0,
    this.recommendedModules = 0,
    this.defaultCount = 0,
    this.kwp = 0,
    this.maxCount = 200,
  });

  factory ModesPanels.fromJson(Object? json) {
    final map = _map(json);
    return ModesPanels(
      enabled: _bool(map['enabled']),
      count: _int(map['count']) ?? 0,
      moduleWp: _int(map['module_wp']) ?? 460,
      allowedModuleWp: (map['allowed_module_wp'] is List)
          ? (map['allowed_module_wp'] as List)
                .map(_int)
                .whereType<int>()
                .toList(growable: false)
          : const [],
      registeredModules: _int(map['registered_modules']) ?? 0,
      recommendedModules: _int(map['recommended_modules']) ?? 0,
      defaultCount: _int(map['default_count']) ?? 0,
      kwp: _num(map['kwp']) ?? 0,
      maxCount: _int(map['max_count']) ?? 200,
    );
  }

  final bool enabled;
  final int count;
  final int moduleWp;
  final List<int> allowedModuleWp;
  final int registeredModules;
  final int recommendedModules;
  final int defaultCount;
  final double kwp;
  final int maxCount;
}

class ModesCurrent {
  const ModesCurrent({
    this.available = false,
    this.title = '',
    this.modeKey,
    this.modeLabel,
    this.detail = '',
  });

  factory ModesCurrent.fromJson(Object? json) {
    final map = _map(json);
    return ModesCurrent(
      available: _bool(map['available']),
      title: _str(map['title']) ?? '',
      modeKey: _str(map['mode_key']),
      modeLabel: _str(map['mode_label']),
      detail: _str(map['detail']) ?? '',
    );
  }

  final bool available;
  final String title;
  final String? modeKey;
  final String? modeLabel;
  final String detail;
}

class ModesHighlight {
  const ModesHighlight({
    required this.title,
    required this.value,
    required this.detail,
  });

  factory ModesHighlight.fromJson(Object? json) {
    final map = _map(json);
    return ModesHighlight(
      title: _str(map['title']) ?? '',
      value: _str(map['value']) ?? '—',
      detail: _str(map['detail']) ?? '',
    );
  }

  final String title;
  final String value;
  final String detail;
}

class ModesScenario {
  const ModesScenario({
    required this.key,
    required this.modeKey,
    required this.label,
    required this.description,
    required this.group,
    required this.panels,
    required this.isCurrent,
    required this.metrics,
    required this.balance,
    required this.life,
    required this.socSeries,
    required this.gridSeries,
    this.noteTitle = '',
    this.noteBody = '',
    this.needsSolarOnlySetting = false,
  });

  factory ModesScenario.fromJson(Object? json) {
    final map = _map(json);
    final note = _map(map['note']);
    final key = _str(map['key']) ?? '';
    final series = _map(map['series']);
    return ModesScenario(
      key: key,
      modeKey: _str(map['mode_key']) ?? key.replaceAll('_p', ''),
      label: _str(map['label']) ?? key.toUpperCase(),
      description: _str(map['description']) ?? '',
      group:
          _str(map['group']) ??
          (_bool(map['panels']) || key.endsWith('_p') ? 'panels' : 'today'),
      panels: _bool(map['panels']) || key.endsWith('_p'),
      isCurrent: _bool(map['is_current']),
      needsSolarOnlySetting: _bool(map['needs_solar_only_setting']),
      metrics: _map(map['metrics']),
      balance: ModesBalance.fromJson(map['balance']),
      life: _map(map['life']),
      socSeries: _series(series['soc_percent']),
      gridSeries: _series(series['grid_kwh']),
      noteTitle: _str(note['title']) ?? '',
      noteBody: _str(note['body']) ?? '',
    );
  }

  final String key;
  final String modeKey;
  final String label;
  final String description;
  final String group;
  final bool panels;
  final bool isCurrent;
  final bool needsSolarOnlySetting;
  final Map<String, dynamic> metrics;
  final ModesBalance balance;
  final Map<String, dynamic> life;
  final List<double> socSeries;
  final List<double> gridSeries;
  final String noteTitle;
  final String noteBody;

  double? metric(String name) => _num(metrics[name]);
  double? lifeValue(String name) => _num(life[name]);
  bool get calendarLimited => _bool(life['calendar_limited']);

  /// "Vida até 80%" in plain text, used on the compact cards.
  String get lifeText {
    final years = lifeValue('years_to_end_of_life');
    if (years == null) {
      return '—';
    }
    return years <= 0 ? 'já atingido' : '${formatDecimal(years, 1)} anos';
  }

  /// "Reserva à noite" in plain text.
  String get reserveText {
    final hours = metric('night_autonomy_hours');
    if (hours == null) {
      return '—';
    }
    return metrics['night_sustained'] == true
        ? 'mais de 72 h'
        : '${formatDecimal(hours, 1)} h';
  }

  String get gridText {
    final grid = metric('grid_kwh_day');
    return grid == null ? '—' : '${formatDecimal(grid, 1)} kWh';
  }
}

class ModesBalance {
  const ModesBalance({
    this.load = 0,
    this.solarToLoad = 0,
    this.batteryToLoad = 0,
    this.gridToLoad = 0,
    this.gridToBattery = 0,
    this.note = '',
    this.text = '',
  });

  factory ModesBalance.fromJson(Object? json) {
    final map = _map(json);
    return ModesBalance(
      load: _num(map['load_kwh_day']) ?? 0,
      solarToLoad: _num(map['solar_to_load_kwh_day']) ?? 0,
      batteryToLoad: _num(map['battery_to_load_kwh_day']) ?? 0,
      gridToLoad: _num(map['grid_to_load_kwh_day']) ?? 0,
      gridToBattery: _num(map['grid_to_battery_kwh_day']) ?? 0,
      note: _str(map['note']) ?? '',
      text: _str(map['text']) ?? '',
    );
  }

  final double load;
  final double solarToLoad;
  final double batteryToLoad;
  final double gridToLoad;
  final double gridToBattery;
  final String note;
  final String text;

  double get total => solarToLoad + batteryToLoad + gridToLoad;
}

class ModesChip {
  const ModesChip({
    required this.unit,
    required this.eps,
    required this.digits,
  });

  final String unit;
  final double eps;
  final int digits;
}

class ModesCell {
  const ModesCell({
    required this.scenario,
    required this.applies,
    required this.value,
    required this.text,
    this.sub,
  });

  factory ModesCell.fromJson(Object? json) {
    final map = _map(json);
    return ModesCell(
      scenario: _str(map['scenario']) ?? '',
      applies: map['applies'] == null ? true : _bool(map['applies']),
      value: _num(map['value']),
      text: _str(map['text']) ?? '—',
      sub: _str(map['sub']),
    );
  }

  final String scenario;
  final bool applies;
  final double? value;
  final String text;
  final String? sub;
}

class ModesRow {
  const ModesRow({
    required this.id,
    required this.section,
    required this.label,
    required this.cells,
    this.direction,
    this.chip,
  });

  factory ModesRow.fromJson(Object? json) {
    final map = _map(json);
    final chipMap = _map(map['chip']);
    final direction = _str(map['direction']);
    return ModesRow(
      id: _str(map['id']) ?? '',
      section: _str(map['section']) ?? '',
      label: _str(map['label']) ?? '',
      direction: direction == 'min' || direction == 'max' ? direction : null,
      chip: map['chip'] is Map && chipMap.isNotEmpty
          ? ModesChip(
              unit: _str(chipMap['unit']) ?? '',
              eps: _num(chipMap['eps']) ?? 0,
              digits: _int(chipMap['digits']) ?? 1,
            )
          : null,
      cells: _maps(map['cells']).map(ModesCell.fromJson).toList(),
    );
  }

  final String id;
  final String section;
  final String label;
  final String? direction;
  final ModesChip? chip;
  final List<ModesCell> cells;

  ModesCell? cellFor(String scenario) {
    for (final cell in cells) {
      if (cell.scenario == scenario) {
        return cell;
      }
    }
    return null;
  }
}

class ModesReport {
  const ModesReport({
    required this.status,
    this.message,
    this.inverterName,
    this.bankLabel,
    this.panels = const ModesPanels(),
    this.current = const ModesCurrent(),
    this.provenanceText,
    this.now,
    this.night,
    this.gridSentence,
    this.baselineSentence,
    this.life,
    this.tip,
    this.cloudNote,
    this.disclaimer,
    this.scenarios = const [],
    this.defaultA,
    this.defaultB,
    this.pairSummaries = const {},
    this.baselineKey,
    this.table = const [],
    this.nightHour,
    this.nowHour,
    this.daysRequested,
    this.daysWithData,
    this.firstDay,
    this.daysUsed,
  });

  factory ModesReport.fromJson(Object? json) {
    final map = _map(json);
    final provenance = _map(map['provenance']);
    final highlights = _map(map['highlights']);
    final sentences = _map(map['sentences']);
    final pair = _map(map['default_pair']);
    final bank = _map(map['bank']);
    final summaries = <String, String>{};
    _map(map['pair_summaries']).forEach((key, value) {
      final text = _str(value);
      if (text != null) {
        summaries[key] = text;
      }
    });
    return ModesReport(
      status: _str(map['status']) ?? 'ok',
      message: _str(map['message']),
      inverterName: _str(_map(map['inverter'])['name']),
      bankLabel: _str(bank['label']),
      panels: ModesPanels.fromJson(map['panels']),
      current: ModesCurrent.fromJson(map['current']),
      provenanceText: _str(provenance['text']),
      now: highlights['now'] is Map
          ? ModesHighlight.fromJson(highlights['now'])
          : null,
      night: highlights['night'] is Map
          ? ModesHighlight.fromJson(highlights['night'])
          : null,
      gridSentence: _str(sentences['grid']),
      baselineSentence: _str(sentences['baseline']),
      life: ModesTitledText.maybe(sentences['life']),
      tip: ModesTitledText.maybe(sentences['tip']),
      cloudNote: _str(sentences['cloud_note']),
      disclaimer: _str(map['disclaimer']),
      scenarios: _maps(map['scenarios']).map(ModesScenario.fromJson).toList(),
      defaultA: _str(pair['a']),
      defaultB: _str(pair['b']),
      pairSummaries: summaries,
      baselineKey: _str(map['baseline_key']),
      table: _maps(map['table']).map(ModesRow.fromJson).toList(),
      nightHour: _int(map['night_hour']),
      nowHour: _int(map['now_hour']),
      daysRequested: _int(map['days_requested']),
      daysWithData: _int(map['days_with_data']),
      firstDay: _str(map['first_day']),
      daysUsed: _int(provenance['days_used']),
    );
  }

  final String status;
  final String? message;
  final String? inverterName;
  final String? bankLabel;
  final ModesPanels panels;
  final ModesCurrent current;
  final String? provenanceText;
  final ModesHighlight? now;
  final ModesHighlight? night;
  final String? gridSentence;
  final String? baselineSentence;
  final ModesTitledText? life;
  final ModesTitledText? tip;
  final String? cloudNote;
  final String? disclaimer;
  final List<ModesScenario> scenarios;
  final String? defaultA;
  final String? defaultB;
  final Map<String, String> pairSummaries;
  final String? baselineKey;
  final List<ModesRow> table;
  final int? nightHour;
  final int? nowHour;

  /// The days asked for, the days of this inverter that really have a
  /// measurement (and since when) and the complete days the average used.
  /// Each one is null in an old cached answer.
  final int? daysRequested;
  final int? daysWithData;
  final String? firstDay;
  final int? daysUsed;

  bool get isOk => status == 'ok' && scenarios.length >= 2;

  ModesScenario? scenario(String? key) {
    for (final item in scenarios) {
      if (item.key == key) {
        return item;
      }
    }
    return null;
  }

  /// Selected pair, falling back to the server's default when the saved
  /// choice is stale (different keys, same scenario twice, panels turned off).
  (ModesScenario, ModesScenario)? resolvePair(String? a, String? b) {
    if (scenarios.length < 2) {
      return null;
    }
    final first = scenario(a);
    final second = scenario(b);
    if (first != null && second != null && first.key != second.key) {
      return (first, second);
    }
    final defaultFirst = scenario(defaultA) ?? scenarios.first;
    var defaultSecond = scenario(defaultB);
    if (defaultSecond == null || defaultSecond.key == defaultFirst.key) {
      defaultSecond = scenarios.firstWhere(
        (item) => item.key != defaultFirst.key,
      );
    }
    return (defaultFirst, defaultSecond);
  }

  String? summaryFor(String a, String b) => pairSummaries['$a|$b'];
}

/// Formats [value] in pt-BR with a fixed number of decimals.
String formatDecimal(double value, int digits) =>
    NumberFormat.decimalPatternDigits(
      locale: 'pt_BR',
      decimalDigits: digits,
    ).format(value);

/// Rows are only highlighted when exactly one applicable cell holds the best
/// value and the spread among applicable values is at least 0.05.
String? uniqueBestScenario(ModesRow row, [Iterable<String>? only]) {
  final direction = row.direction;
  if (direction == null) {
    return null;
  }
  final eligible = row.cells
      .where(
        (cell) =>
            cell.applies &&
            cell.value != null &&
            (only == null || only.contains(cell.scenario)),
      )
      .toList();
  if (eligible.length < 2) {
    return null;
  }
  final values = eligible.map((cell) => cell.value!).toList();
  final lowest = values.reduce((a, b) => a < b ? a : b);
  final highest = values.reduce((a, b) => a > b ? a : b);
  if (highest - lowest < 0.05) {
    return null;
  }
  final best = direction == 'min' ? lowest : highest;
  final winners = eligible.where((cell) => (cell.value! - best).abs() < 1e-9);
  return winners.length == 1 ? winners.first.scenario : null;
}

class ModesDelta {
  const ModesDelta({required this.winner, required this.text});

  final String winner;
  final String text;
}

/// Delta chip for a two-scenario comparison: only on the unique winner and
/// only when the difference reaches `chip.eps`.
ModesDelta? deltaChip(ModesRow row, String a, String b) {
  final chip = row.chip;
  final cellA = row.cellFor(a);
  final cellB = row.cellFor(b);
  if (chip == null ||
      cellA == null ||
      cellB == null ||
      !cellA.applies ||
      !cellB.applies ||
      cellA.value == null ||
      cellB.value == null) {
    return null;
  }
  final winner = uniqueBestScenario(row, [a, b]);
  if (winner == null) {
    return null;
  }
  final diff = (cellA.value! - cellB.value!).abs();
  if (diff < chip.eps) {
    return null;
  }
  final sign = row.direction == 'min' ? '−' : '+';
  return ModesDelta(
    winner: winner,
    text: '$sign${formatDecimal(diff, chip.digits)}${chip.unit}',
  );
}
