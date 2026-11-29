import 'package:dio/dio.dart';
import 'package:intl/intl.dart';

import '../../shared/formatters.dart';
import 'system_format.dart';

/// What the three registration forms of "Equipamentos" (the groups of panels,
/// the battery, the name and model of an inverter) read, check and send. No
/// widget here: the fields hold the text as it is typed (the Brazilian way,
/// "4,5" and "1.000") and these functions turn it into the body of the
/// request, with the same limits the server has.
///
/// The server sends its 422 messages in English; none of them is ever shown.
/// A refused field is marked by its name and the sentence is the one here.

// ------------------------------------------------------------------ numbers

/// A number field and its limits, the server's own.
class NumberRule {
  const NumberRule(this.min, this.max, {this.integer = false});

  final double min;
  final double max;
  final bool integer;

  /// "de 1 a 20".
  String get range => 'de ${plainNumberText(min)} a ${plainNumberText(max)}';

  /// The sentence for a number the server refused or that is out of range.
  String get rangeMessage => integer
      ? 'Informe um número inteiro $range.'
      : 'Informe um número $range.';

  /// The sentence under the field, or null when it is fine (or empty and the
  /// field is optional).
  String? check(String text, {bool required = true}) {
    if (text.trim().isEmpty) {
      return required ? 'Preencha este campo.' : null;
    }
    final value = parseLocalizedNumber(text);
    if (value == null) {
      return 'Digite só números.';
    }
    if (integer && value != value.roundToDouble()) {
      return 'Use um número inteiro, sem vírgula.';
    }
    if (value < min || value > max) {
      return rangeMessage;
    }
    return null;
  }

  double? read(String text) => parseLocalizedNumber(text);
}

/// "Use no máximo 80 letras." for a text that is too long; "Preencha..." for a
/// required one that is empty.
String? checkText(
  String text, {
  required int max,
  bool required = false,
  String requiredMessage = 'Preencha este campo.',
}) {
  final value = text.trim();
  if (value.isEmpty) {
    return required ? requiredMessage : null;
  }
  return value.runes.length > max ? 'Use no máximo $max letras.' : null;
}

/// 550.0 is sent as 550, 4.5 as 4.5.
num cleanNumber(double value) =>
    value == value.roundToDouble() ? value.round() : value;

/// "90" (a percent on the screen) as the fraction the server keeps, 0.9, with
/// no floating point crumbs.
double fractionOf(double percent) =>
    double.parse((percent / 100).toStringAsFixed(6));

/// 0.93 (the server's fraction) as the text of a percent field: "93".
String percentText(Object? fraction) {
  final value = parseNumber(fraction);
  return value == null
      ? ''
      : plainNumberText(double.parse((value * 100).toStringAsFixed(4)));
}

/// A number as the field holds it, or '' when the server has none.
String fieldNumber(Object? value) {
  final number = parseNumber(value);
  return number == null ? '' : plainNumberText(number);
}

final _shortNumber = NumberFormat('#,##0.##', 'pt_BR');

/// "4,4", "10", "9,73": at most two decimals and no trailing zeros.
String shortNumber(num value) => _shortNumber.format(value);

// ------------------------------------------------------------- the panels

/// Where a group of panels points, in words and in degrees (north is 0, east
/// 90, south 180, west 270, as on the site).
const compassPoints = <({String label, int degrees})>[
  (label: 'Norte', degrees: 0),
  (label: 'Nordeste', degrees: 45),
  (label: 'Leste', degrees: 90),
  (label: 'Sudeste', degrees: 135),
  (label: 'Sul', degrees: 180),
  (label: 'Sudoeste', degrees: 225),
  (label: 'Oeste', degrees: 270),
  (label: 'Noroeste', degrees: 315),
];

/// "Norte (0°)", or the nearest point for a number between two of them.
String directionText(int degrees) {
  final near = compassPoints[(((degrees + 22.5) ~/ 45) % 8)];
  return '${near.label} ($degrees°)';
}

enum PvField {
  name('name', 'Nome do grupo', null),
  strings('strings', 'Quantas fileiras', NumberRule(1, 20, integer: true)),
  modules(
    'modules_per_string',
    'Placas por fileira',
    NumberRule(1, 40, integer: true),
  ),
  watts('module_wp', 'Potência de cada placa', NumberRule(50, 1000)),
  azimuth(
    'azimuth',
    'Direção para onde as placas apontam',
    NumberRule(0, 359, integer: true),
  ),
  tilt('tilt', 'Inclinação', NumberRule(0, 90, integer: true)),
  sun('peak_sun_hours', 'Horas de sol por dia', NumberRule(0.1, 10));

  const PvField(this.key, this.label, this.rule);

  /// The name the server uses for the field.
  final String key;
  final String label;
  final NumberRule? rule;

  /// The sentence for a field the server refused.
  String get refusedMessage =>
      rule?.rangeMessage ?? 'Dê um nome de até 80 letras ao grupo.';

  static PvField? byKey(String key) {
    for (final field in values) {
      if (field.key == key) {
        return field;
      }
    }
    return null;
  }
}

const maxPvGroups = 12;

/// One group of panels as it is typed.
class PvGroupText {
  const PvGroupText({
    this.name = '',
    this.strings = '',
    this.modules = '',
    this.watts = '',
    this.azimuth = '0',
    this.tilt = '20',
    this.sun = '',
  });

  /// A group as the dashboard sends it.
  factory PvGroupText.fromJson(Map<String, dynamic> json) => PvGroupText(
    name: json['name']?.toString().trim() ?? '',
    strings: fieldNumber(json['strings']),
    modules: fieldNumber(json['modules_per_string']),
    watts: fieldNumber(json['module_wp']),
    azimuth: fieldNumber(json['azimuth']),
    tilt: fieldNumber(json['tilt']),
    sun: fieldNumber(json['peak_sun_hours']),
  );

  final String name;
  final String strings;
  final String modules;
  final String watts;
  final String azimuth;
  final String tilt;
  final String sun;

  String of(PvField field) => switch (field) {
    PvField.name => name,
    PvField.strings => strings,
    PvField.modules => modules,
    PvField.watts => watts,
    PvField.azimuth => azimuth,
    PvField.tilt => tilt,
    PvField.sun => sun,
  };

  /// What is wrong, field by field, in the order of the form.
  Map<PvField, String> errors() => {
    for (final field in PvField.values) field: ?_check(field),
  };

  String? _check(PvField field) => field == PvField.name
      ? checkText(
          name,
          max: 80,
          required: true,
          requiredMessage: 'Dê um nome ao grupo, como Telhado principal.',
        )
      : field.rule!.check(of(field));

  bool get isValid => errors().isEmpty;

  /// A number of a field, only when it is inside the field's limits: the
  /// summary never counts what the form would refuse.
  double? _valid(PvField field) {
    final rule = field.rule!;
    final text = of(field);
    return rule.check(text) == null ? rule.read(text) : null;
  }

  int? get _stringsCount => _valid(PvField.strings)?.round();

  int? get _modulesCount => _valid(PvField.modules)?.round();

  /// How many panels the group has, when both numbers are readable.
  int? get panels {
    final fields = _stringsCount;
    final each = _modulesCount;
    return fields == null || each == null ? null : fields * each;
  }

  /// The power of the whole group in kW, when it can be worked out.
  double? get kilowatts {
    final count = panels;
    final power = _valid(PvField.watts);
    return count == null || power == null ? null : count * power / 1000;
  }

  /// What the server takes for the group.
  Map<String, Object?> toBody() => {
    'name': name.trim(),
    'strings': PvField.strings.rule!.read(strings)!.round(),
    'modules_per_string': PvField.modules.rule!.read(modules)!.round(),
    'module_wp': cleanNumber(PvField.watts.rule!.read(watts)!),
    'azimuth': PvField.azimuth.rule!.read(azimuth)!.round(),
    'tilt': PvField.tilt.rule!.read(tilt)!.round(),
    'peak_sun_hours': cleanNumber(PvField.sun.rule!.read(sun)!),
  };

  /// The same group with nothing but its text (for telling a change).
  String get signature => [
    name,
    strings,
    modules,
    watts,
    azimuth,
    tilt,
    sun,
  ].map((text) => text.trim()).join('|');
}

/// The whole set the server replaces: `{"arrays": [...]}`, `[]` to erase all.
Map<String, Object?> pvArraysBody(List<PvGroupText> groups) => {
  'arrays': [for (final group in groups) group.toBody()],
};

/// "8 placas · 4,4 kW de placas" for the groups that can be worked out.
String? pvSummary(List<PvGroupText> groups) {
  var panels = 0;
  var kilowatts = 0.0;
  var counted = 0;
  for (final group in groups) {
    final count = group.panels;
    final power = group.kilowatts;
    if (count != null && power != null) {
      panels += count;
      kilowatts += power;
      counted++;
    }
  }
  if (counted == 0) {
    return null;
  }
  return '${pluralText(panels, 'placa', 'placas')} · '
      '${shortNumber(kilowatts)} kW de placas';
}

// ------------------------------------------------------------- the battery

enum BatteryField {
  catalog('equipment_catalog_id', 'Modelo da bateria', null),
  model('model', 'Nome do modelo', null),
  quantity('quantity', 'Quantas baterias', NumberRule(1, 32, integer: true)),
  voltage('nominal_voltage', 'Tensão de cada bateria', NumberRule(1, 1000)),
  capacity('capacity_ah', 'Capacidade de cada bateria', NumberRule(1, 10000)),
  usable('usable_fraction', 'Quanto dá para usar', NumberRule(10, 100)),
  series('series_units', 'Baterias em série', NumberRule(1, 16, integer: true)),
  parallel(
    'parallel_units',
    'Grupos em paralelo',
    NumberRule(1, 32, integer: true),
  ),
  bus('bus_code', 'Identificação da ligação', null),
  operatorCharge(
    'operator_soc_percent',
    'Carga atual da bateria',
    NumberRule(0, 100),
  ),
  minimumCharge('minimum_soc_percent', 'Reserva mínima', NumberRule(0, 100)),
  health('state_of_health_percent', 'Saúde da bateria', NumberRule(0, 100)),
  effectiveKwh(
    'effective_capacity_kwh',
    'Capacidade real estimada',
    NumberRule(0.01, 10000),
  ),
  dischargeEfficiency(
    'estimated_battery_discharge_efficiency',
    'Rendimento ao descarregar',
    NumberRule(10, 100),
  ),
  chargeEfficiency(
    'estimated_battery_charge_efficiency',
    'Rendimento ao carregar',
    NumberRule(10, 100),
  ),
  inverterToHouse(
    'estimated_dc_ac_efficiency',
    'Rendimento do inversor para a casa',
    NumberRule(10, 100),
  ),
  houseToBattery(
    'estimated_ac_dc_efficiency',
    'Rendimento do inversor ao carregar',
    NumberRule(10, 100),
  );

  const BatteryField(this.key, this.label, this.rule);

  final String key;
  final String label;
  final NumberRule? rule;

  /// The fields kept in "Para o instalador".
  bool get forInstaller => switch (this) {
    BatteryField.catalog ||
    BatteryField.model ||
    BatteryField.quantity ||
    BatteryField.voltage ||
    BatteryField.capacity ||
    BatteryField.usable => false,
    _ => true,
  };

  /// A field that is a percent on the screen and a fraction on the server.
  bool get isFraction => switch (this) {
    BatteryField.usable ||
    BatteryField.dischargeEfficiency ||
    BatteryField.chargeEfficiency ||
    BatteryField.inverterToHouse ||
    BatteryField.houseToBattery => true,
    _ => false,
  };

  /// Whether the field may be empty. The three of the wiring (series,
  /// parallel, bus) and the two efficiencies of the inverter may not: the site
  /// asks for them, and without the wiring the server cannot tell that the
  /// batteries are fit, so it suspends the autonomy calculations.
  bool get optional => switch (this) {
    BatteryField.operatorCharge ||
    BatteryField.minimumCharge ||
    BatteryField.health ||
    BatteryField.effectiveKwh ||
    BatteryField.dischargeEfficiency ||
    BatteryField.chargeEfficiency => true,
    _ => false,
  };

  String get refusedMessage => switch (this) {
    BatteryField.catalog =>
      'Escolha um modelo da lista ou marque "Outro modelo".',
    BatteryField.model => 'Dê um nome de até 80 letras ao modelo.',
    BatteryField.bus => 'Use até 80 letras.',
    _ => rule!.rangeMessage,
  };

  static BatteryField? byKey(String key) {
    for (final field in values) {
      if (field.key == key) {
        return field;
      }
    }
    return null;
  }
}

/// What the battery form holds, as typed. Percents are percents here.
class BatteryText {
  const BatteryText({
    this.catalogId,
    this.model = '',
    this.quantity = '',
    this.voltage = '',
    this.capacity = '',
    this.usable = '95',
    this.series = '',
    this.parallel = '',
    this.bus = '',
    this.operatorCharge = '',
    this.minimumCharge = '',
    this.health = '',
    this.effectiveKwh = '',
    this.dischargeEfficiency = '',
    this.chargeEfficiency = '',
    this.inverterToHouse = '90',
    this.houseToBattery = '90',
  });

  /// A form for a battery not registered yet: what is a guess starts as the
  /// site's own value (use 95%, efficiencies 90%), the wiring as the common
  /// case (batteries side by side: 1 in series; the parallel follows how many)
  /// and a name for the connection that is this inverter's own; nothing for
  /// what is a fact (how many, how big).
  factory BatteryText.starting(int inverterId) =>
      BatteryText(series: '1', bus: defaultBusCode(inverterId));

  /// The form as the dashboard registered it (`battery_config`). With
  /// [defaults] (what the form opens with) what the server has no value for
  /// is filled the common way: 1 in series, as many in parallel as batteries,
  /// the connection named for the inverter, efficiencies 90%. Without it the
  /// form is what is stored, and an empty field is empty.
  factory BatteryText.fromConfig(
    Map<String, dynamic> config, {
    required int inverterId,
    bool defaults = true,
  }) {
    final installation = asJsonMap(config['installation']);
    final catalogId = int.tryParse('${asJsonMap(config['catalog'])['id']}');
    final quantity = fieldNumber(config['quantity']);
    String orElse(String text, String fallback) =>
        defaults && text.isEmpty ? fallback : text;
    return BatteryText(
      catalogId: catalogId,
      model: config['model']?.toString().trim() ?? '',
      quantity: quantity,
      voltage: fieldNumber(config['nominal_voltage']),
      capacity: fieldNumber(config['capacity_ah']),
      usable: percentText(config['usable_fraction']),
      series: orElse(fieldNumber(installation['series_units']), '1'),
      parallel: orElse(fieldNumber(installation['parallel_units']), quantity),
      bus: orElse(
        installation['bus_code']?.toString().trim() ?? '',
        defaultBusCode(inverterId),
      ),
      operatorCharge: fieldNumber(config['operator_soc_percent']),
      minimumCharge: fieldNumber(config['minimum_soc_percent']),
      health: fieldNumber(config['state_of_health_percent']),
      effectiveKwh: fieldNumber(config['effective_capacity_kwh']),
      dischargeEfficiency: percentText(
        config['estimated_battery_discharge_efficiency'],
      ),
      chargeEfficiency: percentText(
        config['estimated_battery_charge_efficiency'],
      ),
      inverterToHouse: orElse(
        percentText(config['estimated_dc_ac_efficiency']),
        '90',
      ),
      houseToBattery: orElse(
        percentText(config['estimated_ac_dc_efficiency']),
        '90',
      ),
    );
  }

  final int? catalogId;
  final String model;
  final String quantity;
  final String voltage;
  final String capacity;
  final String usable;
  final String series;
  final String parallel;
  final String bus;
  final String operatorCharge;
  final String minimumCharge;
  final String health;
  final String effectiveKwh;
  final String dischargeEfficiency;
  final String chargeEfficiency;
  final String inverterToHouse;
  final String houseToBattery;

  String of(BatteryField field) => switch (field) {
    BatteryField.catalog => catalogId?.toString() ?? '',
    BatteryField.model => model,
    BatteryField.quantity => quantity,
    BatteryField.voltage => voltage,
    BatteryField.capacity => capacity,
    BatteryField.usable => usable,
    BatteryField.series => series,
    BatteryField.parallel => parallel,
    BatteryField.bus => bus,
    BatteryField.operatorCharge => operatorCharge,
    BatteryField.minimumCharge => minimumCharge,
    BatteryField.health => health,
    BatteryField.effectiveKwh => effectiveKwh,
    BatteryField.dischargeEfficiency => dischargeEfficiency,
    BatteryField.chargeEfficiency => chargeEfficiency,
    BatteryField.inverterToHouse => inverterToHouse,
    BatteryField.houseToBattery => houseToBattery,
  };

  String? _check(BatteryField field) {
    switch (field) {
      case BatteryField.catalog:
        return null;
      case BatteryField.model:
        return checkText(
          model,
          max: 80,
          required: true,
          requiredMessage: 'Informe o nome do modelo da bateria.',
        );
      case BatteryField.bus:
        return checkText(bus, max: 80, required: true);
      default:
        return field.rule!.check(of(field), required: !field.optional);
    }
  }

  /// What is wrong, field by field, in the order of the form.
  Map<BatteryField, String> errors() => {
    for (final field in BatteryField.values) field: ?_check(field),
  };

  bool get isValid => errors().isEmpty;

  /// A number of a field, only when it is inside the field's limits: the
  /// summary never counts what the form would refuse.
  double? _read(BatteryField field) {
    final rule = field.rule!;
    final text = of(field);
    return rule.check(text, required: !field.optional) == null
        ? rule.read(text)
        : null;
  }

  /// How many batteries, when it can be read.
  int? get units => _read(BatteryField.quantity)?.round();

  /// What all the batteries hold, in kWh (voltage × amp-hours × units).
  double? get totalKwh {
    final count = units;
    final volts = _read(BatteryField.voltage);
    final amps = _read(BatteryField.capacity);
    if (count == null || volts == null || amps == null) {
      return null;
    }
    return count * volts * amps / 1000;
  }

  /// The part of it that can be used.
  double? get usableKwh {
    final total = totalKwh;
    final percent = _read(BatteryField.usable);
    return total == null || percent == null ? null : total * percent / 100;
  }

  /// The body of the request. Only for a form with no error.
  ///
  /// The wiring (series, parallel, bus) and the efficiencies of the inverter
  /// are required, so they always go: the server saves what is left out as
  /// empty, never keeps the old value. A field that may be empty (carga,
  /// reserva, saúde, energia real, rendimentos da bateria) is left out when it
  /// is empty and was empty before, and goes as null when it is empty and
  /// [before] (what is stored) had a value: that clears it. The fields the
  /// site does not offer are never sent.
  Map<String, Object?> toBody([BatteryText? before]) {
    final body = <String, Object?>{
      'equipment_catalog_id': catalogId,
      'model': model.trim(),
    };
    for (final field in BatteryField.values) {
      if (field == BatteryField.catalog || field == BatteryField.model) {
        continue;
      }
      final text = of(field).trim();
      if (text.isEmpty) {
        if (before != null && before.of(field).trim().isNotEmpty) {
          body[field.key] = null;
        }
        continue;
      }
      if (field == BatteryField.bus) {
        body[field.key] = text;
        continue;
      }
      final value = _read(field)!;
      body[field.key] = switch (field) {
        _ when field.isFraction => fractionOf(value),
        BatteryField.quantity ||
        BatteryField.series ||
        BatteryField.parallel => value.round(),
        _ => cleanNumber(value),
      };
    }
    return body;
  }

  /// The text of the form, for telling whether it changed.
  String get signature =>
      [for (final field in BatteryField.values) of(field).trim()].join('|');

  /// Said in plain words when the wiring does not add up to the batteries
  /// ("Você informou 3 baterias, mas a ligação soma 2 (1 em série × 2 em
  /// paralelo)."); null when it does, or while a number cannot be read. The
  /// server would take it and then call the whole wiring wrong.
  String? get wiringMismatch {
    final count = units;
    final inSeries = _read(BatteryField.series)?.round();
    final inParallel = _read(BatteryField.parallel)?.round();
    if (count == null || inSeries == null || inParallel == null) {
      return null;
    }
    final sum = inSeries * inParallel;
    if (sum == count) {
      return null;
    }
    return 'Você informou ${pluralText(count, 'bateria', 'baterias')}, mas a '
        'ligação soma $sum ($inSeries em série × $inParallel em paralelo).';
  }

  /// Whether series × parallel is the number of batteries: true or false, and
  /// null while one of the three cannot be read (half typed), when nothing can
  /// be said yet.
  bool? get wiringAddsUp {
    final count = units;
    final inSeries = _read(BatteryField.series)?.round();
    final inParallel = _read(BatteryField.parallel)?.round();
    if (count == null || inSeries == null || inParallel == null) {
      return null;
    }
    return inSeries * inParallel == count;
  }
}

/// The name a new connection of batteries gets, the inverter's own: every
/// inverter of a plant needs a different one, and an inverter id is.
String defaultBusCode(int inverterId) => 'banco-$inverterId';

/// A battery model of the list, as the dashboard sends it (`equipment_catalog`
/// with `category == "battery"`).
class BatteryModelOption {
  const BatteryModelOption({
    required this.id,
    required this.manufacturer,
    required this.model,
    this.voltage,
    this.capacity,
    this.maxUsablePercent,
  });

  factory BatteryModelOption.fromJson(Map<String, dynamic> json) {
    final specs = asJsonMap(json['technical_specs']);
    final constraints = asJsonMap(json['electrical_constraints']);
    // The site's own order: the maker's limit, else the recommended one.
    final dod =
        parseNumber(constraints['manufacturer_max_dod']) ??
        (parseNumber(asJsonMap(specs['recommended_dod_percent'])['value']) ==
                null
            ? null
            : parseNumber(
                    asJsonMap(specs['recommended_dod_percent'])['value'],
                  )! /
                  100);
    return BatteryModelOption(
      id: int.tryParse('${json['id']}') ?? 0,
      manufacturer: json['manufacturer']?.toString().trim() ?? '',
      model: json['model']?.toString().trim() ?? '',
      voltage: parseNumber(asJsonMap(specs['nominal_voltage_v'])['value']),
      capacity: parseNumber(asJsonMap(specs['nominal_capacity_ah'])['value']),
      maxUsablePercent: dod != null && dod > 0
          ? double.parse((dod * 100).toStringAsFixed(4))
          : null,
    );
  }

  final int id;
  final String manufacturer;
  final String model;

  /// Volts and amp-hours of each battery, when the list knows them (the
  /// server then uses them instead of what was typed).
  final double? voltage;
  final double? capacity;

  /// The most the maker lets be used, in percent.
  final double? maxUsablePercent;

  String get title =>
      [manufacturer, model].where((text) => text.isNotEmpty).join(' · ');
}

/// The battery models of the dashboard's catalog, by maker and name.
List<BatteryModelOption> batteryModelsOf(Object? catalog) {
  final options = [
    for (final item in asJsonMaps(catalog))
      if (item['category'] == 'battery') BatteryModelOption.fromJson(item),
  ].where((option) => option.id > 0).toList();
  options.sort(
    (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
  );
  return options;
}

/// "2 baterias · cerca de 10 kWh" (null while it cannot be worked out).
String? batterySummary(BatteryText text) {
  final units = text.units;
  final total = text.totalKwh;
  if (units == null || total == null) {
    return null;
  }
  return '${pluralText(units, 'bateria', 'baterias')} · '
      'cerca de ${_approx(total)} kWh';
}

/// "Dá para usar cerca de 9,7 kWh".
String? batteryUsableLine(BatteryText text) {
  final usable = text.usableKwh;
  return usable == null
      ? null
      : 'Dá para usar cerca de ${_approx(usable)} kWh.';
}

String _approx(double kwh) => kwh >= 10
    ? shortNumber(kwh.round())
    : NumberFormat('0.#', 'pt_BR').format(kwh);

// -------------------------------------------------------- name and model

enum IdentityField {
  nickname('nickname', 'Nome do inversor', 80),
  model('model', 'Modelo do inversor', 100);

  const IdentityField(this.key, this.label, this.maxLength);

  final String key;
  final String label;
  final int maxLength;

  String get refusedMessage => 'Use no máximo $maxLength letras.';

  static IdentityField? byKey(String key) {
    for (final field in values) {
      if (field.key == key) {
        return field;
      }
    }
    return null;
  }
}

class IdentityText {
  const IdentityText({this.nickname = '', this.model = ''});

  /// From the dashboard: the nickname as the person gave it ('' if none),
  /// never the name the equipment came with.
  factory IdentityText.fromInverter(Map<String, dynamic> inverter) =>
      IdentityText(
        nickname: inverter['nickname']?.toString().trim() ?? '',
        model: inverter['model']?.toString().trim() ?? '',
      );

  final String nickname;
  final String model;

  String of(IdentityField field) =>
      field == IdentityField.nickname ? nickname : model;

  Map<IdentityField, String> errors() => {
    for (final field in IdentityField.values)
      field: ?checkText(of(field), max: field.maxLength),
  };

  bool get isValid => errors().isEmpty;

  /// Always both: the server saves what is missing as empty.
  Map<String, Object?> toBody() => {
    'nickname': nickname.trim(),
    'model': model.trim(),
  };

  String get signature => '${nickname.trim()}|${model.trim()}';
}

// ------------------------------------------------------------- the answers

enum FailureKind {
  unauthorized,
  forbidden,
  notFound,
  passwordChange,
  rateLimited,
  invalid,
  offline,
  server,
  other,
}

/// Why a save did not go through, in the words of the app.
class SaveFailure {
  const SaveFailure(this.kind, this.message, {this.keys = const []});

  final FailureKind kind;

  /// The sentence for the banner above the Save button.
  final String message;

  /// The fields the server refused, by the server's name (422 only). A key of
  /// a group of panels is "arrays.2.strings".
  final List<String> keys;

  /// Offered again as "Tentar de novo": what was typed is kept and the same
  /// request can go once more.
  bool get canRetry => switch (kind) {
    FailureKind.offline || FailureKind.server || FailureKind.other => true,
    _ => false,
  };
}

/// Reads a failed save. A 422 with a message and no list of fields (a model
/// that is not a battery) is blamed on [messageOnlyKey].
SaveFailure saveFailure(Object error, {String? messageOnlyKey}) {
  if (error is! DioException) {
    return const SaveFailure(
      FailureKind.other,
      'Não foi possível salvar agora. O que você digitou foi mantido.',
    );
  }
  final status = error.response?.statusCode;
  if (status == null) {
    return const SaveFailure(
      FailureKind.offline,
      'Sem conexão com o servidor agora. O que você digitou foi mantido.',
    );
  }
  switch (status) {
    case 401:
      return const SaveFailure(
        FailureKind.unauthorized,
        'Sua sessão terminou. Saia e entre de novo no app.',
      );
    case 403:
      return const SaveFailure(
        FailureKind.forbidden,
        'Saia e entre de novo no app para liberar a edição.',
      );
    case 404:
      return const SaveFailure(
        FailureKind.notFound,
        'Este equipamento não está mais nesta planta.',
      );
    case 423:
      return const SaveFailure(
        FailureKind.passwordChange,
        'Troque sua senha no painel do site antes de alterar o cadastro.',
      );
    case 429:
      return const SaveFailure(
        FailureKind.rateLimited,
        'Muitas alterações seguidas. Espere um minuto.',
      );
    case 422:
      final data = error.response?.data;
      final errors = data is Map ? data['errors'] : null;
      final keys = errors is Map
          ? [for (final key in errors.keys) key.toString()]
          : <String>[];
      if (keys.isEmpty && messageOnlyKey != null) {
        keys.add(messageOnlyKey);
      }
      return SaveFailure(
        FailureKind.invalid,
        keys.isEmpty
            ? 'Os dados não foram aceitos. Confira o que foi digitado.'
            : 'Alguns dados não foram aceitos. Confira os campos marcados.',
        keys: keys,
      );
  }
  if (status >= 500) {
    return const SaveFailure(
      FailureKind.server,
      'O servidor não conseguiu salvar agora. O que você digitou foi mantido.',
    );
  }
  return const SaveFailure(
    FailureKind.other,
    'Não foi possível salvar agora. O que você digitou foi mantido.',
  );
}

// ------------------------------------------------------ the wiring, said

/// What each code of the server's check of the wiring (the
/// ElectricalTopologyValidator) means to a person, with none of its own words
/// ("barramento", "banco", "ficha técnica"). The server's text never reaches
/// the screen.
const wiringReasons = <String, String>{
  'topology_incomplete': 'Faltam dados da ligação das baterias.',
  'topology_installation_incomplete':
      'Falta terminar o cadastro da bateria deste inversor.',
  'topology_schema_unavailable':
      'Não foi possível conferir a ligação das baterias agora.',
  'battery_count_topology_mismatch':
      'A quantidade de baterias não bate com a forma como elas estão ligadas.',
  'dc_bus_shared':
      'O nome da ligação das baterias já é de outro inversor. '
      'Cada inversor precisa do seu.',
  'dc_bus_unidentified':
      'Falta dar um nome à ligação das baterias deste inversor.',
  'series_connection_prohibited':
      'O fabricante não aceita este modelo de bateria ligado uma depois da '
      'outra.',
  'parallel_connection_prohibited':
      'O fabricante não aceita grupos deste modelo ligados lado a lado.',
  'maximum_series_units_exceeded':
      'Há mais baterias ligadas uma depois da outra do que este modelo aceita.',
  'maximum_parallel_units_exceeded':
      'Há mais grupos ligados lado a lado do que este modelo aceita.',
  'dc_voltage_range_incompatible':
      'A tensão das baterias não combina com a que o inversor aceita.',
  'battery_model_mismatch':
      'O nome do modelo não é o do modelo escolhido na lista.',
  'mixed_battery_models_not_documented':
      'Há modelos de bateria diferentes juntos, e o fabricante não confirma '
      'que isso funciona.',
  'battery_recommendation_below_inverter_rating':
      'As baterias podem limitar a potência que o inversor entrega.',
  'series_connection_unknown': _unconfirmed,
  'parallel_connection_unknown': _unconfirmed,
  'connection_limits_unknown': _unconfirmed,
  'dc_voltage_range_unknown': _unconfirmed,
  'power_limits_incomplete': _unconfirmed,
  'battery_documentation_missing': _unconfirmed,
  'inverter_documentation_missing': _unconfirmed,
  'topology_catalog_missing': _unconfirmed,
};

const _unconfirmed =
    'Ainda não há dados confirmados do fabricante para conferir esta ligação.';

/// For a code this app does not know.
const wiringGenericReason = 'Confira a ligação das baterias com o instalador.';

/// What it means for the person while the wiring is not confirmed.
const wiringConsequence =
    'Enquanto isso, o app não calcula quanto tempo a bateria aguenta.';

/// What a box after saving the battery says when the app will not calculate
/// how long the battery lasts: a [title], an optional [intro], the [reasons]
/// (a list) and what it costs, [consequence].
class WiringNotice {
  const WiringNotice({
    this.title = 'Bateria salva, mas falta conferir a ligação',
    this.intro,
    this.reasons = const [],
    this.consequence = wiringConsequence,
  });

  final String title;
  final String? intro;
  final List<String> reasons;
  final String? consequence;
}

/// A model that is not in the list: the server only checks the wiring of a
/// model of the list (it needs the technical record of the battery and of the
/// inverter), so the calculations of "quanto tempo aguenta" stay suspended.
const otherModelNotice = WiringNotice(
  title: 'Bateria salva',
  intro:
      'Para um modelo que não está na lista, o app ainda não calcula quanto '
      'tempo a bateria aguenta. Se a sua bateria aparecer na lista, escolha o '
      'modelo dela.',
  consequence: null,
);

/// A model of the list, but the inverter has no technical record to check it
/// against: the same suspension, and the list will not help.
const inverterRecordNotice = WiringNotice(
  title: 'Bateria salva',
  intro:
      'O cadastro técnico deste inversor ainda não está completo, e por isso '
      'o app ainda não calcula quanto tempo a bateria aguenta. Fale com o '
      'instalador.',
  consequence: null,
);

/// What to say after the battery was saved, from the server's answer. A check
/// that says "valid" is nothing to say. An answer with no check at all
/// (`topology_validation` null) means the server could not tell: it has no
/// technical record for the model (a model that is not in the list) or for the
/// inverter, and the calculations stay suspended, so it is said, in a box that
/// stays. [fromList]: the model was chosen from the list.
WiringNotice? savedBatteryNotice(Object? validation, {required bool fromList}) {
  if (validation is! Map) {
    return fromList ? inverterRecordNotice : otherModelNotice;
  }
  return wiringNotice(validation);
}

/// Reads the `topology_validation` of a battery save. Null when the wiring is
/// confirmed ("valid"). Otherwise the reasons: errors first, then warnings,
/// each code in plain words, none twice, three at most.
WiringNotice? wiringNotice(Object? validation) {
  final data = asJsonMap(validation);
  if (data.isEmpty || data['status'] == 'valid') {
    return null;
  }
  final reasons = <String>[];
  for (final list in [data['errors'], data['warnings']]) {
    for (final issue in asJsonMaps(list)) {
      final reason =
          wiringReasons[issue['code']?.toString()] ?? wiringGenericReason;
      if (!reasons.contains(reason)) {
        reasons.add(reason);
      }
    }
  }
  if (reasons.isEmpty) {
    reasons.add(wiringGenericReason);
  }
  return WiringNotice(reasons: reasons.take(3).toList());
}
