import 'dart:math' as math;

import '../../../shared/formatters.dart';
import '../planning/planning_models.dart' show wholePanelCount;

/// The accounts of the Simulações tab, ported from `calcSolar`, `calcInverter`
/// and `calcPlant` of the website (`public/js/simulation-view.js`), with the
/// same formulas, the same roundings and the same fallbacks. Nothing here is
/// new: `test/simulation_vectors_test.dart` runs the website's own code (the
/// vectors in `test/fixtures/simulation_vectors.json`) and asks for the same
/// answer.
///
/// JavaScript decides some things by how a value is written (`Number(null)`
/// is 0, `Number(undefined)` is NaN, `a || b` takes `b` for 0 and for ""), and
/// those decisions are kept: [jsNumber], [jsTruthy] and [numAt] do the same.

// ---------------------------------------------------------- JavaScript rules

/// `Number(value)`.
double jsNumber(Object? value) {
  if (value == null) {
    return 0;
  }
  if (value is bool) {
    return value ? 1 : 0;
  }
  if (value is num) {
    return value.toDouble();
  }
  if (value is String) {
    final text = value.trim();
    if (text.isEmpty) {
      return 0;
    }
    return double.tryParse(text) ?? double.nan;
  }
  return double.nan;
}

/// The truthiness of a value (`if (value)`).
bool jsTruthy(Object? value) {
  if (value == null || value == false) {
    return false;
  }
  if (value is num) {
    return value != 0 && !value.isNaN;
  }
  if (value is String) {
    return value.isNotEmpty;
  }
  return true;
}

/// `Number(root?.a?.b)`: NaN when the path breaks or the key is missing, 0 when
/// the last value is null.
double numAt(Object? root, List<String> path) {
  Object? node = root;
  for (var i = 0; i < path.length; i++) {
    if (node is! Map || !node.containsKey(path[i])) {
      return double.nan;
    }
    node = node[path[i]];
    if (node == null && i < path.length - 1) {
      return double.nan;
    }
  }
  return jsNumber(node);
}

/// The website's `num(value)`: a value that is a finite number.
bool jsIsNum(Object? value) =>
    value != null && value != '' && jsNumber(value).isFinite;

/// `a ?? b` over the keys of a map.
Object? _get(Object? map, String key) => map is Map ? map[key] : null;

double _clamp(double value, double low, double high) =>
    math.max(low, math.min(high, value));

double? _finiteOrNull(double value) => value.isFinite ? value : null;

// ------------------------------------------------------------- the battery

/// What the sums need of one battery bank, after the website's first steps
/// (nominal energy, the limit of charge).
///
/// The website reads the raw registration of the bank ([SimBank.fromSiteConfig]);
/// the app is given the bank the server already validated in the planning
/// summary ([SimBank.fromPlanning]). Both end in the same few numbers.
class SimBank {
  const SimBank({
    this.registered = true,
    required this.nominalKwh,
    this.effectiveCapacityKwh = double.nan,
    this.stateOfHealthPercent,
    this.minimumSocPercent,
    this.usableFraction,
    this.chargeEfficiency = double.nan,
    this.maxChargeCurrentA,
    this.maxChargePowerKw,
  });

  /// The bank as the website reads it from the registration: `battery_config`
  /// of the inverter (null when none is registered) and the catalog of the
  /// inverter, whose limits of charge count even without a bank.
  factory SimBank.fromSiteConfig(
    Map<String, dynamic>? config,
    Map<String, dynamic>? inverterCatalog,
  ) {
    final recommended = numAt(config, [
      'catalog',
      'technical_specs',
      'recommended_charge_current_a',
      'value',
    ]);
    final parallel = numAt(config, ['installation', 'parallel_units']);
    final limits = <double>[
      numAt(config, ['max_charge_current_bms']),
      if (recommended > 0 && parallel > 0)
        recommended * parallel
      else
        double.nan,
      numAt(inverterCatalog, [
        'technical_specs',
        'pv_charge_current_max_a',
        'value',
      ]),
      numAt(inverterCatalog, [
        'technical_specs',
        'combined_charge_current_max_a',
        'value',
      ]),
    ].where((limit) => limit.isFinite && limit > 0).toList();
    final current = limits.isEmpty ? null : limits.reduce(math.min);
    return SimBank(
      registered: config != null,
      nominalKwh:
          numAt(config, ['nominal_voltage']) *
          numAt(config, ['capacity_ah']) *
          numAt(config, ['quantity']) /
          1000,
      effectiveCapacityKwh: numAt(config, ['effective_capacity_kwh']),
      stateOfHealthPercent: _get(config, 'state_of_health_percent'),
      minimumSocPercent: _get(config, 'minimum_soc_percent'),
      usableFraction: _get(config, 'usable_fraction'),
      chargeEfficiency: numAt(config, ['estimated_battery_charge_efficiency']),
      maxChargeCurrentA: current,
      maxChargePowerKw: current == null
          ? null
          : current *
                jsNumber(
                  jsTruthy(_get(config, 'nominal_voltage'))
                      ? _get(config, 'nominal_voltage')
                      : 0,
                ) /
                1000,
    );
  }

  /// The bank as the server validated it (`battery` of an inverter in the
  /// planning summary).
  factory SimBank.fromPlanning(Map<String, dynamic> battery) {
    final current = numAt(battery, ['charge_current_limit_a']);
    return SimBank(
      nominalKwh: numAt(battery, ['nominal_kwh']),
      effectiveCapacityKwh: numAt(battery, ['effective_capacity_kwh']),
      stateOfHealthPercent: _get(battery, 'state_of_health_percent'),
      minimumSocPercent: _get(battery, 'minimum_soc_percent'),
      usableFraction: _get(battery, 'usable_fraction'),
      chargeEfficiency: numAt(battery, ['battery_charge_efficiency']),
      maxChargeCurrentA: current.isFinite && current > 0 ? current : null,
      maxChargePowerKw: _finiteOrNull(
        numAt(battery, ['charge_power_limit_kw']),
      ),
    );
  }

  /// A bank is registered for the inverter.
  final bool registered;

  /// Nominal energy of the whole bank, in kWh.
  final double nominalKwh;

  /// `Number(effective_capacity_kwh)`: used when it is above zero.
  final double effectiveCapacityKwh;
  final Object? stateOfHealthPercent;
  final Object? minimumSocPercent;
  final Object? usableFraction;

  /// `Number(estimated_battery_charge_efficiency)`: used when above zero.
  final double chargeEfficiency;

  /// The lowest limit of charge current known, in amperes.
  final double? maxChargeCurrentA;
  final double? maxChargePowerKw;
}

// ------------------------------------------------------- E se eu mudar as placas?

enum SolarState { pick, loading, count, watts, noDay, noSun, noTrust, ok }

/// What the user typed and chose for the card.
class SolarInputs {
  const SolarInputs({
    required this.selected,
    required this.countRaw,
    required this.watts,
    required this.recharge,
  });

  /// The id of the inverter, or "" when none is chosen.
  final String selected;

  /// The text of "Quantas placas ao todo" ("" means the recommended number).
  final String countRaw;

  /// The text of "Potência de cada placa".
  final String watts;
  final bool recharge;
}

class SolarStage {
  const SolarStage({
    required this.kind,
    required this.targetKwh,
    required this.number,
    required this.modules,
    required this.kwp,
    required this.generation,
    required this.reached,
    required this.remaining,
  });

  /// `day` (the consumption of the sun hours) or `recharge` (and the battery).
  final String kind;
  final double targetKwh;
  final int number;
  final int modules;
  final double kwp;
  final double generation;
  final bool reached;
  final int remaining;
}

class SolarToday {
  const SolarToday({this.count, this.wp, this.kwh, this.kwp});

  final double? count;
  final double? wp;
  final double? kwh;
  final double? kwp;
}

class SolarSim {
  const SolarSim({
    required this.state,
    this.dayStart = 10,
    this.dayEnd = 16,
    this.inverterName = '',
    this.dayKwh = 0,
    this.yieldPerKwp = 0,
    this.moduleKwh = 0,
    this.panelWatts = 0,
    this.panelCount = 0,
    this.panelCountInput,
    this.defaultModules = 0,
    this.generatedKwh = 0,
    this.daytimeUse = 0,
    this.includeRecharge = false,
    this.batteryNominalKwh,
    this.effectiveBatteryKwh,
    this.minimumSocPercent,
    this.rechargeStoredKwh,
    this.rechargeSolarKwh,
    this.batteryChargeEfficiency = 1,
    this.maximumChargeCurrent,
    this.maximumChargePower,
    this.stages = const [],
    this.basisDays,
    this.today = const SolarToday(),
    this.sunSource = '',
    this.sunPeriod = '',
  });

  final SolarState state;

  /// The sun hours (said with `noDay`).
  final double dayStart;
  final double dayEnd;
  final String inverterName;
  final double dayKwh;
  final double yieldPerKwp;
  final double moduleKwh;
  final double panelWatts;

  /// Panels in the simulation: the typed number or the recommended one.
  final int panelCount;
  final int? panelCountInput;
  final int defaultModules;
  final double generatedKwh;
  final double daytimeUse;
  final bool includeRecharge;
  final double? batteryNominalKwh;
  final double? effectiveBatteryKwh;
  final double? minimumSocPercent;
  final double? rechargeStoredKwh;
  final double? rechargeSolarKwh;
  final double batteryChargeEfficiency;
  final double? maximumChargeCurrent;
  final double? maximumChargePower;
  final List<SolarStage> stages;
  final num? basisDays;
  final SolarToday today;
  final String sunSource;
  final String sunPeriod;
}

/// `calcSolar`: the panels by the sun of the month, the consumption measured in
/// the sun hours and the bank of the chosen inverter.
///
/// [inverters] are the inverters of the plant (`id`, `name`, `nickname`) and
/// [bankOf] gives the bank of one of them (null when it has none registered).
SolarSim calcSolar(
  Map<String, dynamic>? data,
  List<Map<String, dynamic>> inverters,
  SolarInputs inp, {
  required SimBank? Function(Map<String, dynamic> inverter) bankOf,
}) {
  final basis = _get(data, 'solar_simulation_basis');
  final advice = _get(data, 'solar_recommendation');
  final potential = _get(data, 'solar_potential') is Map
      ? _get(data, 'solar_potential')
      : const <String, dynamic>{};
  final selected = inp.selected;
  if (selected.isEmpty) {
    return const SolarSim(state: SolarState.pick);
  }
  final ids = _get(data, 'inverter_ids');
  if (data == null ||
      ids is! List ||
      ids.length != 1 ||
      '${ids.first}' != selected) {
    return const SolarSim(state: SolarState.loading);
  }
  final countRaw = inp.countRaw.trim();
  final int? countInput;
  if (countRaw.isEmpty) {
    countInput = null;
  } else {
    final typed = jsNumber(countRaw);
    if (!typed.isFinite ||
        typed != typed.truncateToDouble() ||
        typed < 1 ||
        typed > 200) {
      return const SolarSim(state: SolarState.count);
    }
    countInput = typed.toInt();
  }
  final watts = jsNumber(inp.watts);
  if (!watts.isFinite || watts < 50 || watts > 1000) {
    return const SolarSim(state: SolarState.watts);
  }
  final dayRaw =
      _get(advice, 'day_consumption_kwh') ??
      _get(basis, 'average_day_consumption_kwh');
  final double? yieldValue;
  final cm = _get(potential, 'current_month_generation_kwh_per_kwp_day');
  if (cm != null) {
    yieldValue = jsNumber(cm);
  } else if (numAt(potential, ['installed_kwp']) > 0) {
    yieldValue =
        numAt(potential, ['estimated_generation_kwh_per_day']) /
        numAt(potential, ['installed_kwp']);
  } else {
    yieldValue = null;
  }
  final dayStart = jsNumber(_get(data, 'day_start_hour') ?? 10);
  final dayEnd = jsNumber(_get(data, 'day_end_hour') ?? 16);
  if (dayRaw == null) {
    return SolarSim(
      state: SolarState.noDay,
      dayStart: dayStart,
      dayEnd: dayEnd,
    );
  }
  if (yieldValue == null) {
    return const SolarSim(state: SolarState.noSun);
  }
  final dayKwh = jsNumber(dayRaw);
  if (dayKwh <= 0 || yieldValue <= 0 || !(dayKwh + yieldValue).isFinite) {
    return const SolarSim(state: SolarState.noTrust);
  }

  final inverter = inverters
      .where((item) => jsNumber(item['id']) == jsNumber(selected))
      .firstOrNull;
  final moduleKwh = watts / 1000 * yieldValue;
  final bank = inverter == null ? null : bankOf(inverter);
  final includeRecharge = inp.recharge;
  final registered = bank != null && bank.registered;
  final nominal = registered ? bank.nominalKwh : null;
  final soh = registered ? bank.stateOfHealthPercent : null;
  final healthFactor = soh == null ? 1.0 : _clamp(jsNumber(soh), 0, 100) / 100;
  final double? effective;
  if (nominal == null) {
    effective = null;
  } else if (bank!.effectiveCapacityKwh > 0) {
    effective = math.min(nominal, bank.effectiveCapacityKwh);
  } else {
    effective = nominal * healthFactor;
  }
  final double? minimumSoc = !registered
      ? null
      : math.max(
          _orZero(jsNumber(bank.minimumSocPercent)),
          100 -
              100 *
                  jsNumber(
                    jsTruthy(bank.usableFraction) ? bank.usableFraction : 0.9,
                  ),
        );
  final stored = effective == null ? null : effective * (1 - minimumSoc! / 100);
  final chargeEfficiency = registered && bank.chargeEfficiency > 0
      ? bank.chargeEfficiency
      : 1.0;
  final rechargeSolar = stored == null ? null : stored / chargeEfficiency;
  final targets = <(String, double)>[('day', dayKwh)];
  if (includeRecharge && rechargeSolar != null) {
    targets.add(('recharge', dayKwh + rechargeSolar));
  }
  final calculated = <(String, double, int, int, double, double)>[];
  for (final (index, target) in targets.indexed) {
    final modules = math.max(1, wholePanelCount(target.$2 / moduleKwh));
    calculated.add((
      target.$1,
      target.$2,
      index + 1,
      modules,
      modules * watts / 1000,
      modules * moduleKwh,
    ));
  }
  final defaultStage = includeRecharge && calculated.length > 1
      ? calculated.last
      : calculated.first;
  final panelCount = countInput ?? defaultStage.$4;
  final generated = panelCount * moduleKwh;
  final daytimeUse = math.min(generated, dayKwh);
  final stages = [
    for (final stage in calculated)
      SolarStage(
        kind: stage.$1,
        targetKwh: stage.$2,
        number: stage.$3,
        modules: stage.$4,
        kwp: stage.$5,
        generation: stage.$6,
        reached: panelCount >= stage.$4,
        remaining: math.max(0, stage.$4 - panelCount),
      ),
  ];
  final installed = numAt(potential, ['registered_module_count']);
  final referenceWp = numAt(potential, ['reference_module_wp']);
  final todayKwh = _get(potential, 'estimated_generation_kwh_per_day');
  final todayKwp = _get(potential, 'installed_kwp');
  final source = _get(potential, 'resource_source');
  final period = _get(potential, 'resource_period');
  return SolarSim(
    state: SolarState.ok,
    inverterName: inverter == null
        ? 'Inversor $selected'
        : '${jsTruthy(inverter['nickname']) ? inverter['nickname'] : inverter['name']}',
    dayStart: dayStart,
    dayEnd: dayEnd,
    dayKwh: dayKwh,
    yieldPerKwp: yieldValue,
    moduleKwh: moduleKwh,
    panelWatts: watts,
    panelCount: panelCount,
    panelCountInput: countInput,
    defaultModules: defaultStage.$4,
    generatedKwh: generated,
    daytimeUse: daytimeUse,
    includeRecharge: includeRecharge,
    batteryNominalKwh: nominal,
    effectiveBatteryKwh: effective,
    minimumSocPercent: minimumSoc,
    rechargeStoredKwh: stored,
    rechargeSolarKwh: rechargeSolar,
    batteryChargeEfficiency: chargeEfficiency,
    maximumChargeCurrent: bank?.maxChargeCurrentA,
    maximumChargePower: bank?.maxChargePowerKw,
    stages: stages,
    basisDays:
        (_get(advice, 'basis_day_periods') ??
                _get(basis, 'qualified_day_periods'))
            as num?,
    today: SolarToday(
      count: installed.isFinite && installed > 0 ? installed : null,
      wp: referenceWp.isFinite && referenceWp > 0 ? referenceWp : null,
      kwh: jsIsNum(todayKwh) ? jsNumber(todayKwh) : null,
      kwp: jsIsNum(todayKwp) ? jsNumber(todayKwp) : null,
    ),
    sunSource: jsTruthy(source) ? '$source' : '',
    sunPeriod: jsTruthy(period) ? '$period' : '',
  );
}

/// `Number(x) || 0`.
double _orZero(double value) => value.isNaN || value == 0 ? 0 : value;

// ------------------------------------- Quantas placas dariam conta? / bateria

/// What one inverter of the planning summary says and what is worked out from
/// it ([calcInverter]).
class InverterSim {
  const InverterSim({
    required this.inverter,
    required this.id,
    required this.name,
    required this.includeRecharge,
    required this.moduleWp,
    required this.targetHours,
    required this.hasNightAverage,
    required this.averageNightW,
    this.requiredKwp,
    this.requiredModules,
    this.dayOnlyKwp,
    this.dayOnlyModules,
    this.autonomyHours,
    this.requiredBankKwh,
    this.extraBankKwh,
    this.extraBatteryCount,
    this.totalSolarEnergy,
  });

  final Map<String, dynamic> inverter;
  final Object? id;
  final Object? name;
  final bool includeRecharge;
  final double moduleWp;
  final double targetHours;
  final double? requiredKwp;
  final int? requiredModules;
  final double? dayOnlyKwp;
  final int? dayOnlyModules;
  final bool hasNightAverage;
  final double? autonomyHours;
  final double? requiredBankKwh;
  final double? extraBankKwh;
  final double? extraBatteryCount;
  final double? totalSolarEnergy;
  final double averageNightW;

  Map<String, dynamic> get day => _asMap(inverter['day']);
  Map<String, dynamic> get night => _asMap(inverter['night']);
  Map<String, dynamic>? get battery =>
      inverter['battery'] is Map ? _asMap(inverter['battery']) : null;
  Map<String, dynamic> get solar => _asMap(inverter['solar']);
}

Map<String, dynamic> _asMap(Object? value) => value is Map
    ? value.map((key, item) => MapEntry('$key', item))
    : <String, dynamic>{};

/// `calcInverter`: the panels for the consumption (and the recharge) by the
/// sun hour by hour of the server, and how long the bank lasts.
InverterSim calcInverter(
  Map<String, dynamic> inverter, {
  required double moduleWp,
  required double targetHours,
  required bool includeRecharge,
}) {
  final day = _get(inverter, 'day') is Map
      ? _asMap(inverter['day'])
      : const <String, dynamic>{};
  final night = _get(inverter, 'night') is Map
      ? _asMap(inverter['night'])
      : const <String, dynamic>{};
  final battery = _get(inverter, 'battery') is Map
      ? _asMap(inverter['battery'])
      : null;
  final solar = _get(inverter, 'solar') is Map
      ? _asMap(inverter['solar'])
      : const <String, dynamic>{};
  final requiredRaw = includeRecharge
      ? solar['minimum_kwp_with_battery_recharge']
      : solar['minimum_kwp_for_day_consumption'];
  final hasWp = moduleWp.isFinite && moduleWp > 0;
  final int? requiredModules =
      hasWp && requiredRaw != null && jsNumber(requiredRaw).isFinite
      ? wholePanelCount(jsNumber(requiredRaw) * 1000 / moduleWp)
      : null;
  final dayOnlyRaw = solar['minimum_kwp_for_day_consumption'];
  final int? dayOnlyModules = hasWp && jsIsNum(dayOnlyRaw)
      ? wholePanelCount(jsNumber(dayOnlyRaw) * 1000 / moduleWp)
      : null;
  final nightKwh = night['consumption_kwh'];
  final hasNightAverage = nightKwh != null && jsNumber(nightKwh).isFinite;
  double? autonomyHours;
  double? requiredBankKwh;
  double? extraBankKwh;
  double? extraBatteryCount;
  if (battery != null &&
      jsTruthy(battery['topology_operational']) &&
      hasNightAverage &&
      numAt(battery, ['usable_kwh']) > 0) {
    final averageWatts = numAt(inverter, ['average_night_load_w']);
    final dischargeEfficiency = math.max(
      0.1,
      jsNumber(
            jsTruthy(battery['dc_ac_efficiency'])
                ? battery['dc_ac_efficiency']
                : 0.9,
          ) *
          jsNumber(
            jsTruthy(battery['battery_discharge_efficiency'])
                ? battery['battery_discharge_efficiency']
                : 1,
          ),
    );
    final usableFraction = math.max(
      0.01,
      math.min(
        1,
        jsNumber(
          jsTruthy(battery['usable_fraction'])
              ? battery['usable_fraction']
              : 0.9,
        ),
      ),
    );
    final sohFraction = battery['state_of_health_percent'] == null
        ? 1.0
        : _clamp(jsNumber(battery['state_of_health_percent']), 0, 100) / 100;
    if (averageWatts > 0) {
      autonomyHours =
          numAt(battery, ['usable_kwh']) *
          dischargeEfficiency *
          1000 /
          averageWatts;
      requiredBankKwh =
          averageWatts *
          targetHours /
          (1000 * dischargeEfficiency * usableFraction * sohFraction);
      extraBankKwh = math.max(
        0,
        requiredBankKwh - numAt(battery, ['nominal_kwh']),
      );
      extraBatteryCount = numAt(battery, ['unit_nominal_kwh']) > 0
          ? (extraBankKwh / numAt(battery, ['unit_nominal_kwh'])).ceilToDouble()
          : null;
    }
  }
  final dayConsumptionKnown =
      day['consumption_kwh'] != null &&
      jsNumber(day['consumption_kwh']).isFinite;
  final daylight = solar['daylight_consumption_kwh'];
  final double? totalSolarEnergy;
  if (includeRecharge) {
    totalSolarEnergy =
        battery != null &&
            jsTruthy(battery['topology_operational']) &&
            jsTruthy(solar['hourly_load_coverage_complete']) &&
            daylight != null &&
            solar['recharge_energy_pv_kwh'] != null
        ? jsNumber(daylight) + jsNumber(solar['recharge_energy_pv_kwh'])
        : null;
  } else {
    totalSolarEnergy = dayConsumptionKnown
        ? jsNumber(day['consumption_kwh'])
        : null;
  }
  return InverterSim(
    inverter: inverter,
    id: inverter['inverter_id'],
    name: inverter['name'],
    includeRecharge: includeRecharge,
    moduleWp: moduleWp,
    targetHours: targetHours,
    requiredKwp: jsIsNum(requiredRaw) ? jsNumber(requiredRaw) : null,
    requiredModules: requiredModules,
    dayOnlyKwp: jsIsNum(dayOnlyRaw) ? jsNumber(dayOnlyRaw) : null,
    dayOnlyModules: dayOnlyModules,
    hasNightAverage: hasNightAverage,
    autonomyHours: autonomyHours,
    requiredBankKwh: requiredBankKwh,
    extraBankKwh: extraBankKwh,
    extraBatteryCount: extraBatteryCount,
    totalSolarEnergy: totalSolarEnergy,
    averageNightW: numAt(inverter, ['average_night_load_w']),
  );
}

/// The whole plant: the sum of the accounts of each inverter (each bank stays
/// on its own).
class PlantSim {
  const PlantSim({
    required this.day,
    required this.night,
    required this.includeRecharge,
    required this.moduleWp,
    required this.banks,
    this.kwp,
    this.modules,
  });

  final Map<String, dynamic> day;
  final Map<String, dynamic> night;
  final double? kwp;
  final int? modules;
  final bool includeRecharge;
  final double moduleWp;
  final List<({Object? name, Map<String, dynamic>? battery})> banks;
}

/// `calcPlant`.
PlantSim calcPlant(
  Map<String, dynamic> summary, {
  required double moduleWp,
  required bool includeRecharge,
}) {
  final list = _get(summary, 'inverters') is List
      ? (summary['inverters'] as List).map(_asMap).toList()
      : <Map<String, dynamic>>[];
  final field = includeRecharge
      ? 'minimum_kwp_with_battery_recharge'
      : 'minimum_kwp_for_day_consumption';
  final values = [for (final item in list) _get(item['solar'], field)];
  final allKnown =
      values.isNotEmpty &&
      values.every((value) => value != null && jsNumber(value).isFinite);
  final consolidated = _get(summary, 'consolidated');
  return PlantSim(
    day: _get(consolidated, 'day') is Map
        ? _asMap(_get(consolidated, 'day'))
        : {},
    night: _get(consolidated, 'night') is Map
        ? _asMap(_get(consolidated, 'night'))
        : {},
    kwp: allKnown
        ? values.fold<double>(0, (total, value) => total + jsNumber(value))
        : null,
    modules: moduleWp.isFinite && moduleWp > 0 && allKnown
        ? values.fold<int>(
            0,
            (total, value) =>
                total + wholePanelCount(jsNumber(value) * 1000 / moduleWp),
          )
        : null,
    includeRecharge: includeRecharge,
    moduleWp: moduleWp,
    banks: [
      for (final item in list)
        (
          name: item['name'],
          battery: item['battery'] is Map ? _asMap(item['battery']) : null,
        ),
    ],
  );
}

// ------------------------------------------------------------------- words

/// `duration`: "14 h 5 min".
String hoursDurationText(double? hours) {
  if (hours == null) {
    return 'Ainda sem histórico';
  }
  final raw = hours * 60;
  if (raw.isNaN) {
    return 'NaN h';
  }
  final minutes = (raw + 0.5).floorToDouble();
  if (minutes < 1) {
    return 'Menos de 1 min';
  }
  if (minutes < 60) {
    return '${minutes.toInt()} min';
  }
  final rest = minutes % 60;
  return '${(minutes / 60).floor()} h${rest == 0 ? '' : ' ${rest.toInt()} min'}';
}

/// `qualityText`: "média de 7 dias completos · 100% das leituras".
String qualityText(Map<String, dynamic> part) {
  final n = jsNumber(part['complete_periods']);
  final days = n.isNaN || n == 0 ? 0.0 : n;
  return 'média de ${_whole(days)} ${days == 1 ? 'dia completo' : 'dias completos'} · ${formatValue(part['coverage_percent'], decimals: 0)}% das leituras';
}

/// What is said where there is no complete day to average (instead of "média
/// de 0 dias completos · —% das leituras" and a "— kWh").
const noCompleteDaysText = 'Ainda sem dias completos para a média.';

/// No complete day behind an average: `complete_periods` is 0 or missing.
bool noCompleteDays(Map<String, dynamic> part) {
  final n = jsNumber(part['complete_periods']);
  return n.isNaN || n == 0;
}

/// "dos últimos 30 dias" -> "Dos últimos 30 dias".
String sentenceCase(String text) =>
    text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);

String _whole(double value) =>
    value == value.truncateToDouble() ? '${value.toInt()}' : '$value';

/// `sizingNote`: why the panels could not be worked out (empty when they were).
String sizingNote(InverterSim c) {
  if (c.requiredKwp != null) {
    return '';
  }
  final solar = c.solar;
  if (c.includeRecharge && solar['minimum_kwp_for_day_consumption'] != null) {
    if (!jsTruthy(c.battery?['topology_operational'])) {
      return 'Confirme a ligação das baterias deste inversor para incluir a recarga.';
    }
    return jsTruthy(solar['hourly_profile_available'])
        ? 'Faltam leituras completas, hora a hora, nas horas de sol para calcular o consumo e a recarga em sequência.'
        : 'Não há o perfil do sol hora a hora para calcular a recarga depois do consumo.';
  }
  return 'Faltam dados de consumo ou de sol para estimar as placas.';
}

/// `expansionText`: what to say about adding batteries.
String expansionText(InverterSim c) {
  final b = c.battery ?? const <String, dynamic>{};
  // `null <= 0` is true in JavaScript.
  if ((c.extraBankKwh ?? 0) <= 0) {
    return '';
  }
  if (c.extraBatteryCount == null) {
    return 'Não dá para estimar quantas baterias faltam com os dados cadastrados.';
  }
  if (b['parallel_connection_allowed'] != true) {
    return 'Não foi confirmado que as baterias podem ser ligadas em paralelo; não estimamos quantas adicionar.';
  }
  // `=== null`: a key that is missing is not null, it is NaN further down.
  if (b.containsKey('maximum_parallel_units') &&
      b['maximum_parallel_units'] == null) {
    return 'O limite de baterias em paralelo não está documentado.';
  }
  final quantity = jsNumber(b['quantity']);
  final extra = c.extraBatteryCount!;
  final limit = jsNumber(b['maximum_parallel_units']);
  if (quantity + extra > limit) {
    return 'A meta pediria ${_whole(quantity + extra)} baterias, acima do limite cadastrado de ${_whole(limit)}.';
  }
  return 'Aproximadamente ${_whole(extra)} ${extra == 1 ? 'bateria a mais' : 'baterias a mais'}, ${_whole(quantity + extra)} no total, de até ${_whole(limit)} possíveis.';
}

/// `batteryStatusText`: title and line when the autonomy is not available.
(String, String) batteryStatusText(InverterSim c) {
  final battery = c.battery;
  if (battery == null) {
    return (
      'Este inversor ainda não tem baterias cadastradas',
      'Cadastre o banco de baterias em Sistema para ver a autonomia.',
    );
  }
  if (!jsTruthy(battery['topology_operational'])) {
    return (
      'O banco deste inversor ainda não foi confirmado',
      'Cálculo suspenso até a ligação das baterias ser confirmada e validada.',
    );
  }
  if (!c.hasNightAverage) {
    return (
      'Ainda sem média do resto do dia',
      'A autonomia precisa de uma média do resto do dia com leituras suficientes.',
    );
  }
  return (
    'Autonomia indisponível',
    'Faltam leituras completas para calcular quanto tempo o banco aguenta.',
  );
}
