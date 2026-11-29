import '../../../shared/formatters.dart';
import '../day/day_style.dart' show clockText;
import '../day/day_timeline_models.dart' show DayTimeline;
import 'simulation_calc.dart' show jsIsNum, jsNumber;

/// "Simular um dia": the models of the answer of
/// `GET /plants/{plant}/reports/what-if` (one inverter at a time) and of what
/// is asked. The accounts are the server's; what the app does here is to say
/// it and draw it the way the website does (`public/js/whatif-view.js`).

// ---------------------------------------------------------------- numbers

/// `Math.round`: halves go up.
double jsRound(double value) {
  final floor = value.floorToDouble();
  final rounded = value - floor >= 0.5 ? floor + 1 : floor;
  // `Math.round(-0.4)` is -0.
  return rounded == 0 && value < 0 ? -0.0 : rounded;
}

/// "51%", "—" without a number.
String whatIfPercent(Object? value) => jsIsNum(value)
    ? '${formatValue(jsRound(jsNumber(value)), decimals: 0)}%'
    : '—';

/// "10,0 kWh", "—" without a number.
String whatIfKwh(Object? value) =>
    jsIsNum(value) ? '${formatValue(jsNumber(value))} kWh' : '—';

/// "10,0", the same without the unit.
String whatIfKwhNumber(Object? value) =>
    jsIsNum(value) ? formatValue(jsNumber(value)) : '—';

/// "1.234 W", "—" without a number.
String whatIfWatts(Object? value) => jsIsNum(value)
    ? '${formatValue(jsRound(jsNumber(value)), decimals: 0)} W'
    : '—';

/// "0 h", "45 min", "2 h", "17 h 5 min".
String whatIfHours(Object? hours) {
  final number = jsNumber(hours);
  // Not a number, or no end to it: nothing to say, so no hours.
  final minutes = jsRound(number.isFinite ? number * 60 : 0).toInt();
  if (minutes < 1) {
    return '0 h';
  }
  if (minutes < 60) {
    return '$minutes min';
  }
  return minutes % 60 == 0
      ? '${minutes ~/ 60} h'
      : '${minutes ~/ 60} h ${minutes % 60} min';
}

/// What the "Consumo da casa" slider says in words.
String whatIfConsumptionWords(int percent) => percent == 0
    ? 'igual ao de hoje'
    : percent < 0
    ? '${-percent}% a menos'
    : '$percent% a mais';

/// "Rede cai às 18h por 6 h" and the other shortcuts, in the words of the
/// website.
String whatIfFirstLower(String text) =>
    text.isEmpty ? text : text[0].toLowerCase() + text.substring(1);

String whatIfFirstUpper(String text) =>
    text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);

// ---------------------------------------------------------- what is asked

/// The two runs have names that say what they are: with a simulated grid
/// failure "como está hoje" is also a simulation.
const whatIfNowLabel = 'Do jeito que está';
const whatIfSimLabel = 'Com as mudanças';

/// The route takes 30 requests a minute per user (`throttle:30,1,mobile-what-if`:
/// a bucket of its own, the other requests of the app do not spend it), so one
/// request goes out 600 ms after the last change and an answer is kept for five
/// minutes.
const whatIfDebounce = Duration(milliseconds: 600);
const whatIfCacheTtl = Duration(minutes: 5);
const whatIfCacheMax = 40;
const whatIfTimeout = Duration(seconds: 45);

/// How long a grid failure lasts when only its hour was chosen.
const whatIfDefaultOutageHours = 4;

/// A limit the server sends: the app invents none.
class WhatIfLimit {
  const WhatIfLimit({required this.min, required this.max, this.step = 1});

  factory WhatIfLimit.parse(
    Object? json, {
    int min = 0,
    int max = 0,
    int step = 1,
  }) {
    final map = asJsonMap(json);
    int read(String key, int fallback) =>
        parseNumber(map[key])?.round() ?? fallback;
    final stepValue = read('step', step);
    return WhatIfLimit(
      min: read('min', min),
      max: read('max', max),
      step: stepValue < 1 ? 1 : stepValue,
    );
  }

  final int min;
  final int max;
  final int step;

  int clamp(int value) => value < min ? min : (value > max ? max : value);

  bool contains(int value) => value >= min && value <= max;

  @override
  bool operator ==(Object other) =>
      other is WhatIfLimit &&
      other.min == min &&
      other.max == max &&
      other.step == step;

  @override
  int get hashCode => Object.hash(min, max, step);
}

/// A choice of "Como estará o céu" or of "Dia usado como base".
class WhatIfChoice {
  const WhatIfChoice({
    required this.value,
    required this.label,
    this.available = true,
    this.note = '',
  });

  factory WhatIfChoice.fromJson(Map<String, dynamic> json) => WhatIfChoice(
    value: '${json['value'] ?? ''}',
    label: '${json['label'] ?? json['value'] ?? ''}',
    available: json['available'] != false,
    note: '${json['note'] ?? ''}',
  );

  final String value;
  final String label;
  final bool available;
  final String note;
}

/// A way the inverter shares the work between sun, battery and grid.
class WhatIfModeChoice {
  const WhatIfModeChoice({
    required this.code,
    required this.label,
    required this.text,
    required this.current,
  });

  factory WhatIfModeChoice.fromJson(Map<String, dynamic> json) =>
      WhatIfModeChoice(
        code: '${json['code'] ?? ''}',
        label: '${json['label'] ?? ''}',
        text: '${json['text'] ?? ''}',
        current: json['current'] == true,
      );

  final String code;
  final String label;
  final String text;
  final bool current;
}

/// Everything the controls are made from: limits, steps, labels and choices.
class WhatIfOptions {
  const WhatIfOptions({
    required this.extraBatteries,
    required this.extraBatteriesLabel,
    required this.extraPanels,
    required this.extraPanelsLabel,
    required this.consumption,
    required this.consumptionLabel,
    required this.outageStart,
    required this.outageStartLabel,
    required this.outageHours,
    required this.outageHoursLabel,
    required this.skyDefault,
    required this.skyChoices,
    required this.modeLabel,
    required this.modeCurrent,
    required this.modeKnown,
    required this.modeHelp,
    required this.modes,
    required this.baseDays,
    required this.panelsApplicable,
    required this.panelsLabel,
    required this.panelsHelp,
    required this.panelsValue,
    required this.panelsAlternativeLabel,
    required this.panelsAlternativeValue,
  });

  /// Null when the answer has no limits (a failure, an inverter with no
  /// battery): there are no controls then.
  static WhatIfOptions? fromJson(Object? raw) {
    final json = asJsonMap(raw);
    if (json['extra_panels'] is! Map ||
        json['extra_batteries'] is! Map ||
        json['consumption_percent'] is! Map) {
      return null;
    }
    final outage = asJsonMap(json['outage']);
    final sky = asJsonMap(json['sky']);
    final mode = asJsonMap(json['mode']);
    final panels = asJsonMap(json['panels_connected']);
    final alternative = asJsonMap(panels['alternative']);
    String label(Object? value, String fallback) {
      final text = '${value ?? ''}'.trim();
      return text.isEmpty ? fallback : text;
    }

    final start = asJsonMap(outage['start_hour']);
    final hours = asJsonMap(outage['hours']);
    return WhatIfOptions(
      extraBatteries: WhatIfLimit.parse(json['extra_batteries']),
      extraBatteriesLabel:
          '${asJsonMap(json['extra_batteries'])['label'] ?? ''}',
      extraPanels: WhatIfLimit.parse(json['extra_panels']),
      extraPanelsLabel: '${asJsonMap(json['extra_panels'])['label'] ?? ''}',
      consumption: WhatIfLimit.parse(
        json['consumption_percent'],
        min: -50,
        max: 100,
        step: 5,
      ),
      consumptionLabel: label(
        asJsonMap(json['consumption_percent'])['label'],
        'Consumo da casa',
      ),
      outageStart: WhatIfLimit.parse(start, min: 0, max: 23),
      outageStartLabel: label(start['label'], 'A rede cai às'),
      outageHours: WhatIfLimit.parse(hours, min: 1, max: 48),
      outageHoursLabel: label(hours['label'], 'e fica fora por'),
      skyDefault: sky['default']?.toString(),
      skyChoices: asJsonMaps(sky['choices'])
          .map(WhatIfChoice.fromJson)
          .toList(growable: false),
      modeLabel: label(mode['label'], 'Modo de uso do inversor'),
      modeCurrent: mode['current']?.toString(),
      modeKnown: mode['known'] != false,
      modeHelp: '${mode['help'] ?? ''}',
      modes: asJsonMaps(json['modes'])
          .map(WhatIfModeChoice.fromJson)
          .toList(growable: false),
      baseDays: asJsonMaps(asJsonMap(json['base_day'])['choices'])
          .map(WhatIfChoice.fromJson)
          .toList(growable: false),
      panelsApplicable: panels['applicable'] == true,
      panelsLabel: '${panels['label'] ?? ''}',
      panelsHelp: '${panels['help'] ?? ''}',
      panelsValue: panels['value'] == true,
      panelsAlternativeLabel: '${alternative['label'] ?? ''}',
      panelsAlternativeValue: alternative['value'] is bool
          ? alternative['value'] as bool
          : null,
    );
  }

  final WhatIfLimit extraBatteries;
  final String extraBatteriesLabel;
  final WhatIfLimit extraPanels;
  final String extraPanelsLabel;
  final WhatIfLimit consumption;
  final String consumptionLabel;
  final WhatIfLimit outageStart;
  final String outageStartLabel;
  final WhatIfLimit outageHours;
  final String outageHoursLabel;
  final String? skyDefault;
  final List<WhatIfChoice> skyChoices;
  final String modeLabel;
  final String? modeCurrent;

  /// False when the inverter's own mode could not be confirmed.
  final bool modeKnown;
  final String modeHelp;
  final List<WhatIfModeChoice> modes;
  final List<WhatIfChoice> baseDays;

  /// "Considerar os painéis que você já tem ligados neste inversor" exists
  /// only when the panels are shared between inverters.
  final bool panelsApplicable;
  final String panelsLabel;
  final String panelsHelp;
  final bool panelsValue;
  final String panelsAlternativeLabel;
  final bool? panelsAlternativeValue;

  /// What changes the controls: the same signature means the controls need not
  /// be rebuilt.
  String get signature => [
    extraBatteries.min,
    extraBatteries.max,
    extraPanels.max,
    consumption.min,
    consumption.max,
    skyChoices.map((c) => '${c.value}${c.available ? '+' : '-'}').join(','),
    baseDays.map((c) => c.value).join(','),
    modes.map((m) => '${m.code}${m.current ? '*' : ''}').join(','),
    modeKnown,
    panelsApplicable,
    extraBatteriesLabel,
    extraPanelsLabel,
  ].join('|');
}

/// A shortcut: a few controls set at once.
class WhatIfPreset {
  const WhatIfPreset(
    this.id,
    this.label, {
    this.outageStartHour,
    this.outageHours,
    this.extraBatteries,
    this.extraPanels,
    this.consumptionPercent,
  });

  final String id;
  final String label;
  final int? outageStartHour;
  final int? outageHours;
  final int? extraBatteries;
  final int? extraPanels;
  final int? consumptionPercent;

  bool isOn(WhatIfParams p) =>
      (outageStartHour == null || p.outageStartHour == outageStartHour) &&
      (outageHours == null || p.outageHours == outageHours) &&
      (extraBatteries == null || p.extraBatteries == extraBatteries) &&
      (extraPanels == null || p.extraPanels == extraPanels) &&
      (consumptionPercent == null ||
          p.consumptionPercent == consumptionPercent);

  /// A shortcut that does not fit the limits of the inverter is turned off.
  bool fits(WhatIfOptions o) =>
      (outageStartHour == null || o.outageStart.contains(outageStartHour!)) &&
      (outageHours == null || o.outageHours.contains(outageHours!)) &&
      (extraBatteries == null || o.extraBatteries.contains(extraBatteries!)) &&
      (extraPanels == null || o.extraPanels.contains(extraPanels!)) &&
      (consumptionPercent == null ||
          o.consumption.contains(consumptionPercent!));

  /// On: put the controls it sets back to nothing; off: set them.
  WhatIfParams toggle(WhatIfParams p) {
    final off = isOn(p);
    return p.copyWith(
      outageStartHour: outageStartHour == null
          ? p.outageStartHour
          : (off ? null : outageStartHour),
      outageHours: outageHours == null
          ? p.outageHours
          : (off ? null : outageHours),
      extraBatteries: extraBatteries == null
          ? p.extraBatteries
          : (off ? 0 : extraBatteries),
      extraPanels: extraPanels == null
          ? p.extraPanels
          : (off ? 0 : extraPanels),
      consumptionPercent: consumptionPercent == null
          ? p.consumptionPercent
          : (off ? 0 : consumptionPercent),
    );
  }
}

const whatIfPresets = <WhatIfPreset>[
  WhatIfPreset(
    'outage',
    'Rede cai às 18h por 6 h',
    outageStartHour: 18,
    outageHours: 6,
  ),
  WhatIfPreset('battery', 'Mais 1 bateria', extraBatteries: 1),
  WhatIfPreset('panels', 'Mais 4 placas', extraPanels: 4),
  WhatIfPreset('less', 'Gastar 20% menos', consumptionPercent: -20),
  WhatIfPreset('more', 'Gastar 20% mais', consumptionPercent: 20),
];

const _keep = Object();

/// What was chosen on the screen. Only what differs from the default goes to
/// the server ([query]).
class WhatIfParams {
  const WhatIfParams({
    this.extraBatteries = 0,
    this.extraPanels = 0,
    this.consumptionPercent = 0,
    this.outageStartHour,
    this.outageHours,
    this.sky,
    this.mode,
    this.baseDay,
    this.panelsConnected,
  });

  final int extraBatteries;
  final int extraPanels;
  final int consumptionPercent;
  final int? outageStartHour;
  final int? outageHours;

  /// Null is the server's default sky, the inverter's own mode, the typical
  /// day and the panels the way the inverter measured them.
  final String? sky;
  final String? mode;
  final String? baseDay;
  final bool? panelsConnected;

  bool get isDefault => this == const WhatIfParams();

  WhatIfParams copyWith({
    Object? extraBatteries = _keep,
    Object? extraPanels = _keep,
    Object? consumptionPercent = _keep,
    Object? outageStartHour = _keep,
    Object? outageHours = _keep,
    Object? sky = _keep,
    Object? mode = _keep,
    Object? baseDay = _keep,
    Object? panelsConnected = _keep,
  }) => WhatIfParams(
    extraBatteries: identical(extraBatteries, _keep)
        ? this.extraBatteries
        : extraBatteries! as int,
    extraPanels: identical(extraPanels, _keep)
        ? this.extraPanels
        : extraPanels! as int,
    consumptionPercent: identical(consumptionPercent, _keep)
        ? this.consumptionPercent
        : consumptionPercent! as int,
    outageStartHour: identical(outageStartHour, _keep)
        ? this.outageStartHour
        : outageStartHour as int?,
    outageHours: identical(outageHours, _keep)
        ? this.outageHours
        : outageHours as int?,
    sky: identical(sky, _keep) ? this.sky : sky as String?,
    mode: identical(mode, _keep) ? this.mode : mode as String?,
    baseDay: identical(baseDay, _keep) ? this.baseDay : baseDay as String?,
    panelsConnected: identical(panelsConnected, _keep)
        ? this.panelsConnected
        : panelsConnected as bool?,
  );

  /// Another inverter has other batteries, panels, mode and days: what depends
  /// on the equipment goes back to the default. The grid failure, the
  /// consumption and the sky stay.
  WhatIfParams forAnotherInverter() => WhatIfParams(
    consumptionPercent: consumptionPercent,
    outageStartHour: outageStartHour,
    outageHours: outageHours,
    sky: sky,
  );

  /// The query of the request, in the order of the names: `inverter_id` always,
  /// the rest only when it differs from the default.
  Map<String, String> query(int inverterId) {
    final map = <String, String>{'inverter_id': '$inverterId'};
    if (extraBatteries > 0) {
      map['extra_batteries'] = '$extraBatteries';
    }
    if (extraPanels > 0) {
      map['extra_panels'] = '$extraPanels';
    }
    if (consumptionPercent != 0) {
      map['consumption_percent'] = '$consumptionPercent';
    }
    if (outageStartHour != null && outageHours != null) {
      map['outage_start_hour'] = '$outageStartHour';
      map['outage_hours'] = '$outageHours';
    }
    if (sky != null && sky!.isNotEmpty) {
      map['sky'] = sky!;
    }
    if (mode != null && mode!.isNotEmpty) {
      map['mode'] = mode!;
    }
    if (baseDay != null && baseDay!.isNotEmpty) {
      map['base_day'] = baseDay!;
    }
    if (panelsConnected != null) {
      map['panels_connected'] = panelsConnected! ? '1' : '0';
    }
    return Map.fromEntries(
      map.entries.toList()..sort((a, b) => a.key.compareTo(b.key)),
    );
  }

  /// What an answer is kept under.
  String key(int inverterId) =>
      query(inverterId).entries.map((e) => '${e.key}=${e.value}').join('&');

  /// What no longer fits the limits of the inverter (another inverter, another
  /// day) goes back inside them. Null when nothing had to change.
  WhatIfParams? clampedTo(WhatIfOptions o) {
    var changed = false;
    int fit(int value, WhatIfLimit limit) {
      final next = limit.clamp(value);
      changed = changed || next != value;
      return next;
    }

    int? fitNull(int? value, WhatIfLimit limit) =>
        value == null ? null : fit(value, limit);

    final next = WhatIfParams(
      extraBatteries: fit(extraBatteries, o.extraBatteries),
      extraPanels: fit(extraPanels, o.extraPanels),
      consumptionPercent: fit(consumptionPercent, o.consumption),
      outageStartHour: fitNull(outageStartHour, o.outageStart),
      outageHours: fitNull(outageHours, o.outageHours),
      sky: sky,
      mode: mode,
      baseDay: baseDay,
      panelsConnected: panelsConnected,
    );
    var result = next;
    if (sky != null &&
        !o.skyChoices.any((c) => c.value == sky && c.available)) {
      result = result.copyWith(sky: null);
      changed = true;
    }
    if (mode != null && !o.modes.any((m) => m.code == mode)) {
      result = result.copyWith(mode: null);
      changed = true;
    }
    if (baseDay != null && !o.baseDays.any((c) => c.value == baseDay)) {
      result = result.copyWith(baseDay: null);
      changed = true;
    }
    return changed ? result : null;
  }

  @override
  bool operator ==(Object other) =>
      other is WhatIfParams &&
      other.extraBatteries == extraBatteries &&
      other.extraPanels == extraPanels &&
      other.consumptionPercent == consumptionPercent &&
      other.outageStartHour == outageStartHour &&
      other.outageHours == outageHours &&
      other.sky == sky &&
      other.mode == mode &&
      other.baseDay == baseDay &&
      other.panelsConnected == panelsConnected;

  @override
  int get hashCode => Object.hash(
    extraBatteries,
    extraPanels,
    consumptionPercent,
    outageStartHour,
    outageHours,
    sky,
    mode,
    baseDay,
    panelsConnected,
  );
}

// ------------------------------------------------------------ the answer

/// Who feeds the house in a quarter of an hour.
enum WhatIfKind {
  sun('Sol', 'Casa no sol'),
  battery('Bateria', 'Casa na bateria'),
  grid('Rede', 'Casa na rede'),
  none('Sem energia', 'Sem energia na casa');

  const WhatIfKind(this.label, this.chip);

  /// The word in the strip and in the legend.
  final String label;

  /// What the reading of a touched moment says.
  final String chip;
}

/// Who feeds the house in each step of a day, worked out here exactly as the
/// website does (`kindsOf` of `whatif-view.js`, see `whatif_vectors.json`):
/// `source = none` is no energy; the sun when it alone holds the house up
/// (with the grid first, "uti", only while the grid is away); otherwise the
/// battery or the grid.
List<WhatIfKind> whatIfKinds({
  required List<Object?> source,
  required List<Object?> solarW,
  required List<Object?> loadW,
  required List<Object?> gridPresent,
  required String? mode,
}) {
  double read(List<Object?> list, int i) {
    final value = i < list.length ? jsNumber(list[i]) : double.nan;
    return value.isNaN ? 0 : value;
  }

  final uti = mode == 'uti';
  return [
    for (var i = 0; i < source.length; i++)
      if (source[i] == 'none')
        WhatIfKind.none
      else if (read(loadW, i) > 0 &&
          read(solarW, i) >= read(loadW, i) &&
          (!uti ||
              (i < gridPresent.length
                      ? jsNumber(gridPresent[i])
                      : double.nan) ==
                  0))
        WhatIfKind.sun
      else if (source[i] == 'battery')
        WhatIfKind.battery
      else
        WhatIfKind.grid,
  ];
}

/// The day in steps of 15 minutes.
class WhatIfSeries {
  const WhatIfSeries({
    required this.t,
    required this.loadW,
    required this.solarW,
    required this.batteryPercent,
    required this.source,
    required this.gridPresent,
  });

  /// Null when a column is missing or does not have the length of `t`.
  static WhatIfSeries? fromJson(Object? raw) {
    final json = asJsonMap(raw);
    final t = json['t'];
    if (t is! List || t.length < 2) {
      return null;
    }
    List<Object?>? column(String key) {
      final value = json[key];
      return value is List && value.length == t.length
          ? List<Object?>.unmodifiable(value)
          : null;
    }

    final load = column('load_w');
    final solar = column('solar_w');
    final battery = column('battery_percent');
    final source = column('source');
    final grid = column('grid_present');
    if (load == null ||
        solar == null ||
        battery == null ||
        source == null ||
        grid == null) {
      return null;
    }
    return WhatIfSeries(
      t: List<int>.unmodifiable(
        t.map((value) => (parseNumber(value) ?? 0).round()),
      ),
      loadW: load,
      solarW: solar,
      batteryPercent: battery,
      source: source,
      gridPresent: grid,
    );
  }

  final List<int> t;
  final List<Object?> loadW;
  final List<Object?> solarW;
  final List<Object?> batteryPercent;
  final List<Object?> source;
  final List<Object?> gridPresent;

  int get length => t.length;

  /// Seconds between two steps.
  int get step => t[1] - t[0];

  static bool _same(List<Object?> a, List<Object?> b) {
    if (a.length != b.length) {
      return false;
    }
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) {
        return false;
      }
    }
    return true;
  }

  /// What the strips and the battery line draw: the steps, the level of the
  /// battery and where the grid is away (`sameChart` of the website).
  bool sameChartAs(WhatIfSeries other) =>
      _same(t, other.t) &&
      _same(batteryPercent, other.batteryPercent) &&
      _same(gridPresent, other.gridPresent);

  /// What only the reading of a touched moment says: the consumption and the
  /// sun.
  bool sameLoadAs(WhatIfSeries other) =>
      _same(loadW, other.loadW) && _same(solarW, other.solarW);
}

/// One of the two runs of the day: the way it is, and with the changes.
class WhatIfVariant {
  WhatIfVariant({
    required this.mode,
    required this.hoursWithoutPower,
    required this.gridKwh,
    required this.batteryMinPercent,
    required this.batteryStartPercent,
    required this.powerOutAt,
    required this.powerOutAtLabel,
    required this.powerOutNextDay,
    required this.series,
  }) : kinds = series == null
           ? const []
           : whatIfKinds(
               source: series.source,
               solarW: series.solarW,
               loadW: series.loadW,
               gridPresent: series.gridPresent,
               mode: mode,
             );

  factory WhatIfVariant.fromJson(Object? raw) {
    final json = asJsonMap(raw);
    return WhatIfVariant(
      mode: json['mode']?.toString(),
      hoursWithoutPower: json['hours_without_power'],
      gridKwh: json['grid_kwh'],
      batteryMinPercent: json['battery_min_percent'],
      batteryStartPercent: json['battery_start_percent'],
      powerOutAt: json['power_out_at']?.toString(),
      powerOutAtLabel: json['power_out_at_label']?.toString(),
      powerOutNextDay: json['power_out_next_day'] == true,
      series: WhatIfSeries.fromJson(json['series']),
    );
  }

  final String? mode;
  final Object? hoursWithoutPower;
  final Object? gridKwh;
  final Object? batteryMinPercent;
  final Object? batteryStartPercent;
  final String? powerOutAt;
  final String? powerOutAtLabel;
  final bool powerOutNextDay;
  final WhatIfSeries? series;
  final List<WhatIfKind> kinds;
}

/// The moment the energy runs out, where it falls in the drawn window.
class WhatIfMarker {
  const WhatIfMarker({
    required this.fraction,
    required this.label,
    required this.nextDay,
  });

  /// 0 to 1 along the window.
  final double fraction;

  /// "06:54", as the server says it.
  final String label;
  final bool nextDay;
}

class WhatIfAnswer {
  WhatIfAnswer({
    required this.status,
    required this.message,
    required this.inverterName,
    required this.options,
    required this.windowLabel,
    required this.windowStart,
    required this.windowHours,
    required this.offsetMinutes,
    required this.baseline,
    required this.scenario,
    required this.summaryText,
    required this.warnings,
    required this.assumptions,
    required this.confidenceLabel,
    required this.confidenceReason,
    required this.extraPanels,
    required this.panelsConnected,
    required this.panelsConnectedSource,
  });

  factory WhatIfAnswer.fromJson(Map<String, dynamic> json) {
    final base = asJsonMap(json['base']);
    final window = asJsonMap(base['window']);
    final startsAt = window['starts_at']?.toString();
    final start = DateTime.tryParse(startsAt ?? '');
    final confidence = asJsonMap(json['confidence']);
    final inputs = asJsonMap(json['inputs']);
    List<String> texts(Object? value) => value is List
        ? [
            for (final item in value)
              if (item != null && '$item'.trim().isNotEmpty) '$item',
          ]
        : const [];
    return WhatIfAnswer(
      status: '${json['status'] ?? ''}',
      message: json['message']?.toString(),
      inverterName: asJsonMap(json['inverter'])['name']?.toString(),
      options: WhatIfOptions.fromJson(json['options']),
      windowLabel: base['window_label']?.toString(),
      windowStart: start == null
          ? null
          : (start.millisecondsSinceEpoch / 1000).round(),
      windowHours: (parseNumber(window['hours'])?.round() ?? 24) <= 0
          ? 24
          : (parseNumber(window['hours'])?.round() ?? 24),
      offsetMinutes: DayTimeline.offsetOf(startsAt),
      baseline: json['baseline'] is Map
          ? WhatIfVariant.fromJson(json['baseline'])
          : null,
      scenario: json['scenario'] is Map
          ? WhatIfVariant.fromJson(json['scenario'])
          : null,
      summaryText: '${json['summary_text'] ?? ''}',
      warnings: texts(json['warnings']),
      assumptions: texts(json['assumptions']),
      confidenceLabel: confidence['label']?.toString(),
      confidenceReason: confidence['reason']?.toString(),
      extraPanels: jsNumber(inputs['extra_panels']),
      panelsConnected: inputs['panels_connected'] is bool
          ? inputs['panels_connected'] as bool
          : null,
      panelsConnectedSource: inputs['panels_connected_source']?.toString(),
    );
  }

  final String status;

  /// The server's own sentence for a status that is not "ok".
  final String? message;
  final String? inverterName;
  final WhatIfOptions? options;

  /// "Amanhã (dom, 29/11)".
  final String? windowLabel;

  /// Epoch seconds of the first step of the window.
  final int? windowStart;

  /// 24, or 48 for a grid failure that goes into the next day.
  final int windowHours;
  final int offsetMinutes;
  final WhatIfVariant? baseline;
  final WhatIfVariant? scenario;
  final String summaryText;
  final List<String> warnings;
  final List<String> assumptions;
  final String? confidenceLabel;
  final String? confidenceReason;
  final double extraPanels;
  final bool? panelsConnected;
  final String? panelsConnectedSource;

  bool get isOk => status == 'ok';

  /// The statuses the server answers with. Anything else (the page of a Wi-Fi
  /// portal, an empty body) is not an answer of the server.
  bool get isKnown => const {
    'ok',
    'no_battery',
    'on_grid_only',
    'insufficient_history',
  }.contains(status);

  /// "dia simulado: amanhã (dom, 29/11)".
  String? get windowSentence {
    final label = windowLabel;
    return label == null || label.isEmpty
        ? null
        : 'dia simulado: ${whatIfFirstLower(label)}';
  }

  /// The inverter and the day, under the title.
  String get subtitle => [
    if (inverterName != null && inverterName!.isNotEmpty) inverterName!,
    ?windowSentence,
  ].join(' · ');

  /// Both runs have a day to draw.
  bool get hasChart =>
      windowStart != null &&
      baseline?.series != null &&
      scenario?.series != null &&
      baseline!.series!.length == scenario!.series!.length;

  /// The two runs draw the same day (the change did not alter it): one strip,
  /// one battery line, one tag and a legend with no names. The website decides
  /// it by the steps, the level of the battery, where the grid is away, who
  /// feeds the house and the level the day starts with (`sameChart`).
  bool get single {
    if (!hasChart) {
      return false;
    }
    final b = baseline!;
    final c = scenario!;
    return b.series!.sameChartAs(c.series!) &&
        _sameKinds(b.kinds, c.kinds) &&
        jsNumber(b.batteryStartPercent) == jsNumber(c.batteryStartPercent);
  }

  /// The two runs say the same in a touched moment too, so the reading has one
  /// column: the same chart, and the same consumption and sun
  /// (`sameReading`). With only the consumption different there is one strip
  /// and two columns.
  bool get sameReading =>
      single && baseline!.series!.sameLoadAs(scenario!.series!);

  static bool _sameKinds(List<WhatIfKind> a, List<WhatIfKind> b) {
    if (a.length != b.length) {
      return false;
    }
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) {
        return false;
      }
    }
    return true;
  }

  /// "06:54" of an epoch of the window, in the plant's own clock.
  String clock(int epochSeconds) => clockText(epochSeconds, offsetMinutes);

  /// Seconds the drawn window lasts.
  int get windowSeconds => windowHours * 3600;

  /// Where the energy runs out in this run, if it does inside the window.
  WhatIfMarker? markerOf(WhatIfVariant? variant) {
    final start = windowStart;
    final at = DateTime.tryParse(variant?.powerOutAt ?? '');
    if (variant == null || start == null || at == null) {
      return null;
    }
    final seconds = at.millisecondsSinceEpoch / 1000;
    final fraction = (seconds - start) / windowSeconds;
    if (fraction < 0 || fraction > 1) {
      return null;
    }
    final label = variant.powerOutAtLabel;
    return WhatIfMarker(
      fraction: fraction,
      label: label == null || label.isEmpty ? clock(seconds.round()) : label,
      nextDay: variant.powerOutNextDay,
    );
  }

  /// The moment is already in the day after the one that was asked for.
  bool isNextDay(int epochSeconds) =>
      windowStart != null && epochSeconds - windowStart! >= 86400;

  /// "Confiança: Média" and the reason, with a capital and a full stop.
  String? get confidenceTitle {
    final label = confidenceLabel;
    return label == null || label.isEmpty ? null : 'Confiança: $label';
  }

  String? get confidenceSentence {
    final reason = confidenceReason;
    if (reason == null || reason.isEmpty) {
      return null;
    }
    return '${whatIfFirstUpper(reason)}${RegExp(r'[.!?]$').hasMatch(reason) ? '' : '.'}';
  }
}

// ------------------------------------------------------ what the screen says

/// A stretch of equal values: steps [from] to [to] (both included).
class WhatIfRun<T> {
  const WhatIfRun(this.from, this.to, this.value);

  final int from;
  final int to;
  final T value;
}

List<WhatIfRun<T>> whatIfRuns<T>(List<T> values) {
  final out = <WhatIfRun<T>>[];
  var start = 0;
  for (var i = 1; i <= values.length; i++) {
    if (i == values.length || values[i] != values[start]) {
      out.add(WhatIfRun<T>(start, i - 1, values[start]));
      start = i;
    }
  }
  return out;
}

/// The stretches of the day without grid in a run.
List<WhatIfRun<bool>> whatIfOutageRuns(WhatIfSeries series) => whatIfRuns<bool>(
  [for (final value in series.gridPresent) jsNumber(value) == 0],
).where((run) => run.value).toList(growable: false);

/// "rede das 00:00 às 18:00; bateria das 18:00 às 24:00", for a screen reader.
String whatIfDescribeTrack(WhatIfAnswer answer, WhatIfVariant variant) {
  final series = variant.series!;
  return [
    for (final run in whatIfRuns<WhatIfKind>(variant.kinds))
      '${run.value.label.toLowerCase()} das ${answer.clock(series.t[run.from])} às ${answer.clock(series.t[run.to] + series.step)}',
  ].join('; ');
}

/// What the chart says under its title.
String whatIfChartNote(WhatIfAnswer answer) => answer.single
    ? 'O dia inteiro, da esquerda (0h) para a direita. Toque ou arraste para ver cada hora.'
    : '$whatIfNowLabel e como ficaria com as mudanças, da esquerda (0h) para a direita. Toque ou arraste para ver cada hora.';

/// "Do jeito que está: a energia acaba às 14:30 (dia seguinte)", one for each
/// run where the energy runs out; one without the name when both runs draw the
/// same day.
List<String> whatIfTagTexts(WhatIfAnswer answer) {
  String text(String? who, WhatIfMarker marker) =>
      '${who == null ? 'A' : '$who: a'} energia acaba às ${marker.label}${marker.nextDay ? ' (dia seguinte)' : ''}';
  final b = answer.markerOf(answer.baseline);
  final c = answer.markerOf(answer.scenario);
  if (answer.single) {
    final marker = c ?? b;
    return [if (marker != null) text(null, marker)];
  }
  return [
    if (b != null) text(whatIfNowLabel, b),
    if (c != null) text(whatIfSimLabel, c),
  ];
}

/// The keys of the legend: the four ways the house is fed, "Rede fora" when
/// the grid goes away, and the two lines of the battery when there are two.
List<String> whatIfLegendLabels(WhatIfAnswer answer) => [
  for (final kind in WhatIfKind.values) kind.label,
  if (whatIfOutageRuns(answer.scenario!.series!).isNotEmpty) 'Rede fora',
  if (!answer.single) ...[
    'Bateria: ${whatIfFirstLower(whatIfNowLabel)}',
    'Bateria: ${whatIfFirstLower(whatIfSimLabel)}',
  ],
];

/// What a screen reader says of the chart.
String whatIfChartSemantics(WhatIfAnswer answer) {
  final span = answer.windowHours > 24 ? 'de 0 a 48 horas' : 'de 0 a 24 horas';
  return answer.single
      ? 'Gráfico do dia, $span. Casa alimentada por: ${whatIfDescribeTrack(answer, answer.scenario!)}. A linha mostra o nível da bateria.'
      : 'Gráfico do dia, $span. $whatIfNowLabel, casa alimentada por: ${whatIfDescribeTrack(answer, answer.baseline!)}. $whatIfSimLabel: ${whatIfDescribeTrack(answer, answer.scenario!)}. A linha mostra o nível da bateria.';
}

/// One round label of the reading of a moment.
class WhatIfChipData {
  const WhatIfChipData(this.text, {this.value, this.tint});

  final String text;

  /// The bold part: "51%" of "Bateria 51%".
  final String? value;

  /// The colour of the label: how the house is fed, the sun, or the grid that
  /// is away (`WhatIfKind.none` is also the colour of "Sem rede").
  final WhatIfKind? tint;

  String get said => value == null ? text : '$text $value';
}

/// What one run says for a moment of the day.
class WhatIfInstantRow {
  const WhatIfInstantRow(this.name, this.kind, this.chips);

  /// Null when both runs are the same day.
  final String? name;
  final WhatIfKind kind;

  /// "Casa na bateria", "Bateria 51%", "Consumo 580 W", "Sol 1.200 W" and
  /// "Sem rede".
  final List<WhatIfChipData> chips;
}

class WhatIfInstantData {
  const WhatIfInstantData(this.clock, this.nextDay, this.rows);

  final String clock;
  final bool nextDay;
  final List<WhatIfInstantRow> rows;
}

WhatIfInstantData whatIfInstant(WhatIfAnswer answer, int index) {
  WhatIfInstantRow row(String? name, WhatIfVariant variant) {
    final s = variant.series!;
    final kind = variant.kinds[index];
    return WhatIfInstantRow(name, kind, [
      WhatIfChipData(kind.chip, tint: kind),
      WhatIfChipData('Bateria', value: whatIfPercent(s.batteryPercent[index])),
      WhatIfChipData('Consumo', value: whatIfWatts(s.loadW[index])),
      if (jsNumber(s.solarW[index]) > 0)
        WhatIfChipData(
          'Sol',
          value: whatIfWatts(s.solarW[index]),
          tint: WhatIfKind.sun,
        ),
      if (jsNumber(s.gridPresent[index]) == 0)
        const WhatIfChipData('Sem rede', tint: WhatIfKind.none),
    ]);
  }

  final t = answer.scenario!.series!.t[index];
  return WhatIfInstantData(answer.clock(t), answer.isNextDay(t), [
    if (answer.sameReading)
      row(null, answer.scenario!)
    else ...[
      row(whatIfNowLabel, answer.baseline!),
      row(whatIfSimLabel, answer.scenario!),
    ],
  ]);
}

/// "Menor nível da bateria": what it was and what it is.
class WhatIfNumberTile {
  const WhatIfNumberTile({
    required this.title,
    required this.before,
    required this.after,
    required this.hint,
    this.beforeSaid,
    this.bad = false,
  });

  final String title;
  final String before;

  /// What a screen reader says for [before] when it is another text ("10,0
  /// kWh" for "10,0").
  final String? beforeSaid;
  final String after;
  final String hint;

  /// What it is now got worse.
  final bool bad;

  /// A number that did not change shows once, with no arrow.
  bool get changed => (beforeSaid ?? before) != after;
}

List<WhatIfNumberTile> whatIfNumberTiles(WhatIfAnswer answer) {
  final b = answer.baseline;
  final c = answer.scenario;
  if (b == null || c == null) {
    return const [];
  }
  final worse =
      jsNumber(c.hoursWithoutPower) > jsNumber(b.hoursWithoutPower) + 0.01;
  final anyHours =
      jsNumber(c.hoursWithoutPower) > 0 || jsNumber(b.hoursWithoutPower) > 0;
  return [
    WhatIfNumberTile(
      title: 'Menor nível da bateria',
      before: whatIfPercent(b.batteryMinPercent),
      after: whatIfPercent(c.batteryMinPercent),
      hint: 'no ponto mais baixo do dia',
    ),
    WhatIfNumberTile(
      title: 'Horas sem energia',
      before: whatIfHours(b.hoursWithoutPower),
      after: whatIfHours(c.hoursWithoutPower),
      hint: anyHours
          ? 'horas em que a casa ficaria no escuro'
          : 'a casa não fica sem energia',
      bad: worse,
    ),
    WhatIfNumberTile(
      title: 'Energia vinda da rede',
      before: whatIfKwhNumber(b.gridKwh),
      beforeSaid: whatIfKwh(b.gridKwh),
      after: whatIfKwh(c.gridKwh),
      hint: 'no período simulado',
    ),
  ];
}

/// "Os números do dia" when nothing changed, "O que muda, antes e depois"
/// when something did.
String whatIfNumbersLabel(List<WhatIfNumberTile> tiles) =>
    tiles.any((t) => t.changed)
    ? 'O que muda, antes e depois'
    : 'Os números do dia';

/// With more panels while the panels already owned were off out of habit, the
/// sentence of the button that turns them on; otherwise null.
String? whatIfPanelsOffer(WhatIfAnswer answer) {
  final options = answer.options;
  final offer =
      answer.warnings.isNotEmpty &&
      options != null &&
      options.panelsAlternativeValue == true &&
      answer.extraPanels > 0 &&
      answer.panelsConnected == false &&
      answer.panelsConnectedSource != 'request';
  if (!offer) {
    return null;
  }
  return options.panelsAlternativeLabel.isEmpty
      ? 'Ver com as placas ligadas neste inversor'
      : options.panelsAlternativeLabel;
}

/// The line of the battery level of a run: where it starts (0 of the window,
/// the level it started the day with) and, for each step, the level at the end
/// of the step. Fractions of the window and levels clamped to 0..100; steps
/// without a level are left out.
List<(double, double)> whatIfLinePoints(
  WhatIfAnswer answer,
  WhatIfVariant variant,
) {
  final series = variant.series!;
  double level(Object? value) => jsNumber(value).clamp(0, 100).toDouble();
  return [
    if (jsIsNum(variant.batteryStartPercent))
      (0.0, level(variant.batteryStartPercent)),
    for (var i = 0; i < series.length; i++)
      if (jsIsNum(series.batteryPercent[i]))
        (
          (series.t[i] + series.step - answer.windowStart!) /
              answer.windowSeconds,
          level(series.batteryPercent[i]),
        ),
  ];
}
