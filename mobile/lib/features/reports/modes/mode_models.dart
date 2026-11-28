// Typed view of GET /plants/{plant}/inverters/{inverter}/modes.
//
// Every parser is tolerant: missing keys, nulls and wrong types become
// harmless defaults so a partial payload never crashes the screen.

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
    this.winners = const [],
  });

  factory ModesHighlight.fromJson(Object? json) {
    final map = _map(json);
    return ModesHighlight(
      title: _str(map['title']) ?? '',
      value: _str(map['value']) ?? '—',
      detail: _str(map['detail']) ?? '',
      winners: map['winners'] is List
          ? (map['winners'] as List).map(_str).whereType<String>().toList()
          : const [],
    );
  }

  final String title;
  final String value;
  final String detail;

  /// The scenarios that keep the most reserve (only on "Se faltar às 18h").
  final List<String> winners;
}

/// What the numbers were worked out from: the history, the battery now, the
/// bank and the limits where the inverter swaps between battery and grid.
class ModesProvenance {
  const ModesProvenance({
    this.text = '',
    this.daysUsed,
    this.socPercent,
    this.socKnown,
    this.capacityKwh,
    this.socMinPercent,
    this.socReturnPercent,
    this.thresholds,
    this.chargingDescription,
    this.measuredSolarKwhDay,
    this.filledHours,
  });

  factory ModesProvenance.fromJson(Object? json) {
    final map = _map(json);
    return ModesProvenance(
      text: _str(map['text']) ?? '',
      daysUsed: _int(map['days_used']),
      socPercent: _num(map['soc_percent']),
      socKnown: map['soc_known'] is bool ? map['soc_known'] as bool : null,
      capacityKwh: _num(map['capacity_kwh']),
      socMinPercent: _num(map['soc_min_percent']),
      socReturnPercent: _num(map['soc_return_percent']),
      thresholds: _str(map['thresholds']),
      chargingDescription: _str(_map(map['charging'])['description']),
      measuredSolarKwhDay: _num(map['measured_solar_kwh_day']),
      filledHours: _int(map['filled_hours']),
    );
  }

  final String text;
  final int? daysUsed;
  final double? socPercent;

  /// Null when the answer does not say (the website only warns on `false`).
  final bool? socKnown;
  final double? capacityKwh;
  final double? socMinPercent;
  final double? socReturnPercent;
  final String? thresholds;
  final String? chargingDescription;
  final double? measuredSolarKwhDay;
  final int? filledHours;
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
    this.socSeries,
    this.gridSeries,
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
      socSeries: series['soc_percent'] is List
          ? _series(series['soc_percent'])
          : null,
      gridSeries: series['grid_kwh'] is List
          ? _series(series['grid_kwh'])
          : null,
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

  /// Battery charge (%) and grid energy (kWh) hour by hour, 3 days; null when
  /// the server did not send the series.
  final List<double>? socSeries;
  final List<double>? gridSeries;
  final String noteBody;

  double? metric(String name) => _num(metrics[name]);
}

class ModesBalance {
  const ModesBalance({
    this.load,
    this.solarToLoad,
    this.batteryToLoad,
    this.gridToLoad,
    this.gridToBattery,
  });

  factory ModesBalance.fromJson(Object? json) {
    final map = _map(json);
    return ModesBalance(
      load: _num(map['load_kwh_day']),
      solarToLoad: _num(map['solar_to_load_kwh_day']),
      batteryToLoad: _num(map['battery_to_load_kwh_day']),
      gridToLoad: _num(map['grid_to_load_kwh_day']),
      gridToBattery: _num(map['grid_to_battery_kwh_day']),
    );
  }

  /// Null where the server sent nothing (the website then draws nothing).
  final double? load;
  final double? solarToLoad;
  final double? batteryToLoad;
  final double? gridToLoad;
  final double? gridToBattery;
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
      applies: _bool(map['applies']),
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
  });

  factory ModesRow.fromJson(Object? json) {
    final map = _map(json);
    final direction = _str(map['direction']);
    return ModesRow(
      id: _str(map['id']) ?? '',
      section: _str(map['section']) ?? '',
      label: _str(map['label']) ?? '',
      direction: direction == 'min' || direction == 'max' ? direction : null,
      cells: _maps(map['cells']).map(ModesCell.fromJson).toList(),
    );
  }

  final String id;
  final String section;
  final String label;
  final String? direction;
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
    this.inverterId,
    this.inverterName,
    this.bankLabel,
    this.panels = const ModesPanels(),
    this.current = const ModesCurrent(),
    this.provenance = const ModesProvenance(),
    this.now,
    this.night,
    this.life,
    this.tip,
    this.cloudNote,
    this.scenarios = const [],
    this.defaultA,
    this.defaultB,
    this.baselineKey,
    this.table = const [],
    this.nightHour,
    this.nowHour,
    this.daysRequested,
    this.daysWithData,
    this.firstDay,
  });

  factory ModesReport.fromJson(Object? json) {
    final map = _map(json);
    final highlights = _map(map['highlights']);
    final sentences = _map(map['sentences']);
    final pair = _map(map['default_pair']);
    final bank = _map(map['bank']);
    return ModesReport(
      status: _str(map['status']) ?? 'ok',
      message: _str(map['message']),
      inverterId: _int(_map(map['inverter'])['id']),
      inverterName: _str(_map(map['inverter'])['name']),
      bankLabel: _str(bank['label']),
      panels: ModesPanels.fromJson(map['panels']),
      current: ModesCurrent.fromJson(map['current']),
      provenance: ModesProvenance.fromJson(map['provenance']),
      now: highlights['now'] is Map
          ? ModesHighlight.fromJson(highlights['now'])
          : null,
      night: highlights['night'] is Map
          ? ModesHighlight.fromJson(highlights['night'])
          : null,
      life: ModesTitledText.maybe(sentences['life']),
      tip: ModesTitledText.maybe(sentences['tip']),
      cloudNote: _str(sentences['cloud_note']),
      scenarios: _maps(map['scenarios']).map(ModesScenario.fromJson).toList(),
      defaultA: _str(pair['a']),
      defaultB: _str(pair['b']),
      baselineKey: _str(map['baseline_key']),
      table: _maps(map['table']).map(ModesRow.fromJson).toList(),
      nightHour: _int(map['night_hour']),
      nowHour: _int(map['now_hour']),
      daysRequested: _int(map['days_requested']),
      daysWithData: _int(map['days_with_data']),
      firstDay: _str(map['first_day']),
    );
  }

  final String status;
  final String? message;
  final int? inverterId;
  final String? inverterName;
  final String? bankLabel;
  final ModesPanels panels;
  final ModesCurrent current;
  final ModesProvenance provenance;
  final ModesHighlight? now;
  final ModesHighlight? night;
  final ModesTitledText? life;
  final ModesTitledText? tip;
  final String? cloudNote;
  final List<ModesScenario> scenarios;
  final String? defaultA;
  final String? defaultB;
  final String? baselineKey;
  final List<ModesRow> table;
  final int? nightHour;
  final int? nowHour;

  /// The days asked for, the days of this inverter that really have a
  /// measurement (and since when). Each one is null in an old cached answer.
  final int? daysRequested;
  final int? daysWithData;
  final String? firstDay;

  /// The complete days the average used.
  int? get daysUsed => provenance.daysUsed;

  /// The comparison can be drawn (the website's "status ok").
  bool get isOk => status == 'ok';

  ModesScenario? scenario(String? key) {
    for (final item in scenarios) {
      if (item.key == key) {
        return item;
      }
    }
    return null;
  }
}
