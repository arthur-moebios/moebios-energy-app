import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/features/reports/planning/planning_models.dart'
    show wholePanelCount;
import 'package:moebios_mobile/features/reports/simulations/simulation_calc.dart';

/// The accounts of the Simulações tab against the website's own: every vector
/// of `test/fixtures/simulation_vectors.json` was made by running
/// `public/js/simulation-view.js` in node (see the generator named in the
/// file). The Dart port has to give the same answer: equal integers, equal
/// text, decimals within 1e-9.

Map<String, dynamic> _asMap(Object? value) =>
    (value as Map).map((key, item) => MapEntry('$key', item));

/// The same rule as the website for the bank: the raw registration of the
/// inverter in the vectors.
SimBank? _bankOf(Map<String, dynamic> inverter) {
  final config = inverter['battery_config'];
  final catalog = inverter['inverter_catalog'];
  return SimBank.fromSiteConfig(
    config == null ? null : _asMap(config),
    catalog == null ? null : _asMap(catalog),
  );
}

String _stateName(SolarState state) => switch (state) {
  SolarState.pick => 'pick',
  SolarState.loading => 'loading',
  SolarState.count => 'count',
  SolarState.watts => 'watts',
  SolarState.noDay => 'no-day',
  SolarState.noSun => 'no-sun',
  SolarState.noTrust => 'no-trust',
  SolarState.ok => 'ok',
};

Map<String, dynamic> _solarMap(SolarSim s) {
  if (s.state == SolarState.noDay) {
    return {'state': 'no-day', 'dayStart': s.dayStart, 'dayEnd': s.dayEnd};
  }
  if (s.state != SolarState.ok) {
    return {'state': _stateName(s.state)};
  }
  return {
    'state': 'ok',
    'inverterName': s.inverterName,
    'dayStart': s.dayStart,
    'dayEnd': s.dayEnd,
    'dayKwh': s.dayKwh,
    'yieldPerKwp': s.yieldPerKwp,
    'moduleKwh': s.moduleKwh,
    'panelWatts': s.panelWatts,
    'panelCount': s.panelCount,
    'panelCountInput': s.panelCountInput,
    'defaultModules': s.defaultModules,
    'generatedKwh': s.generatedKwh,
    'daytimeUse': s.daytimeUse,
    'includeRecharge': s.includeRecharge,
    'batteryNominalKwh': s.batteryNominalKwh,
    'effectiveBatteryKwh': s.effectiveBatteryKwh,
    'minimumSocPercent': s.minimumSocPercent,
    'rechargeStoredKwh': s.rechargeStoredKwh,
    'rechargeSolarKwh': s.rechargeSolarKwh,
    'batteryChargeEfficiency': s.batteryChargeEfficiency,
    'maximumChargeCurrent': s.maximumChargeCurrent,
    'maximumChargePower': s.maximumChargePower,
    'stages': [
      for (final stage in s.stages)
        {
          'kind': stage.kind,
          'targetKwh': stage.targetKwh,
          'number': stage.number,
          'modules': stage.modules,
          'kwp': stage.kwp,
          'generation': stage.generation,
          'reached': stage.reached,
          'remaining': stage.remaining,
        },
    ],
    'basisDays': s.basisDays,
    'today': {
      'count': s.today.count,
      'wp': s.today.wp,
      'kwh': s.today.kwh,
      'kwp': s.today.kwp,
    },
    'sun': {'source': s.sunSource, 'period': s.sunPeriod},
  };
}

Map<String, dynamic> _inverterMap(InverterSim c) => {
  'id': c.id,
  'name': c.name,
  'includeRecharge': c.includeRecharge,
  'moduleWp': c.moduleWp,
  'targetHours': c.targetHours,
  'requiredKwp': c.requiredKwp,
  'requiredModules': c.requiredModules,
  'dayOnlyKwp': c.dayOnlyKwp,
  'dayOnlyModules': c.dayOnlyModules,
  'hasNightAverage': c.hasNightAverage,
  'autonomyHours': c.autonomyHours,
  'requiredBankKwh': c.requiredBankKwh,
  'extraBankKwh': c.extraBankKwh,
  'extraBatteryCount': c.extraBatteryCount,
  'totalSolarEnergy': c.totalSolarEnergy,
  'averageNightW': c.averageNightW,
};

Map<String, dynamic> _plantMap(PlantSim p) => {
  'kwp': p.kwp,
  'modules': p.modules,
  'includeRecharge': p.includeRecharge,
  'moduleWp': p.moduleWp,
  'banks': [
    for (final bank in p.banks) {'name': bank.name, 'battery': bank.battery},
  ],
};

/// Same answer: integers equal, decimals within 1e-9, the rest equal.
void _same(Object? expected, Object? actual, String path) {
  if (expected == null) {
    expect(actual, isNull, reason: path);
  } else if (expected is Map) {
    expect(actual, isA<Map>(), reason: path);
    final got = actual as Map;
    expect(got.keys.toSet(), expected.keys.toSet(), reason: '$path (keys)');
    for (final key in expected.keys) {
      _same(expected[key], got[key], '$path.$key');
    }
  } else if (expected is List) {
    expect(actual, isA<List>(), reason: path);
    final got = actual as List;
    expect(got.length, expected.length, reason: '$path (length)');
    for (var i = 0; i < expected.length; i++) {
      _same(expected[i], got[i], '$path[$i]');
    }
  } else if (expected is String && actual is num) {
    // The vectors write NaN and the infinities as words.
    final value = actual.toDouble();
    final want = switch (expected) {
      'NaN' => double.nan,
      'Infinity' => double.infinity,
      '-Infinity' => double.negativeInfinity,
      _ => throw StateError('$path: $expected'),
    };
    expect(
      want.isNaN ? value.isNaN : value == want,
      isTrue,
      reason: '$path: $expected, got $actual',
    );
  } else if (expected is int) {
    expect(actual, isA<num>(), reason: path);
    expect(actual, expected, reason: '$path (integer)');
  } else if (expected is double) {
    expect(actual, isA<num>(), reason: path);
    final diff = ((actual as num).toDouble() - expected).abs();
    expect(
      diff <= 1e-9 * math.max(1, expected.abs()),
      isTrue,
      reason: '$path: expected $expected, got $actual',
    );
  } else {
    expect(actual, expected, reason: path);
  }
}

void main() {
  final file = File('test/fixtures/simulation_vectors.json');
  final json = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
  final source = json['source'] as Map<String, dynamic>;
  final vectors = (json['vectors'] as List).cast<Map<String, dynamic>>();

  test('the vectors say which code of the website they came from', () {
    expect(source['file'], 'public/js/simulation-view.js');
    expect(
      source['commit_that_last_changed_the_file'],
      matches(r'^[0-9a-f]{40}$'),
    );
    expect(source['file_sha256'], matches(r'^[0-9a-f]{64}$'));
    expect(source['file_has_uncommitted_changes'], isFalse);
  });

  test('there are enough combinations, of every kind', () {
    final by = <String, int>{};
    for (final vector in vectors) {
      by.update(vector['fn'] as String, (n) => n + 1, ifAbsent: () => 1);
    }
    expect(by['calcSolar'], greaterThanOrEqualTo(25));
    expect(by['calcInverter'], greaterThanOrEqualTo(10));
    expect(by['calcPlant'], greaterThanOrEqualTo(5));
    expect(vectors.length, greaterThanOrEqualTo(100));
    final names = vectors.map((v) => v['name'] as String).toSet();
    for (final wanted in [
      '0 placas (fora do limite)',
      'sem bateria cadastrada, recarga ligada',
      'sem estimativa de sol (sem kW instalado)',
      'recuo: sol por kW = estimada ÷ instalada',
      'divisão exata: 1,38 kW ÷ 460 W',
      'recarga ligada',
      'recarga desligada',
      'planta inteira com recarga',
    ]) {
      expect(names, contains(wanted));
    }
  });

  for (final (index, vector) in vectors.indexed) {
    final fn = vector['fn'] as String;
    final name = vector['name'] as String;
    test('$fn #$index: $name', () {
      final input = vector['input'];
      final output = vector['output'];
      switch (fn) {
        case 'calcSolar':
          final map = _asMap(input);
          final inp = _asMap(map['inp']);
          final result = calcSolar(
            map['data'] == null ? null : _asMap(map['data']),
            [for (final item in map['inverters'] as List) _asMap(item)],
            SolarInputs(
              selected: inp['selected'] as String,
              countRaw: inp['countRaw'] as String,
              watts: inp['watts'] as String,
              recharge: inp['recharge'] as bool,
            ),
            bankOf: _bankOf,
          );
          _same(output, _solarMap(result), name);
        case 'calcInverter':
        case 'sizingNote':
        case 'expansionText':
        case 'batteryStatusText':
          final map = _asMap(input);
          final inp = _asMap(map['inp']);
          final result = calcInverter(
            _asMap(map['inverter']),
            moduleWp: (inp['moduleWp'] as num).toDouble(),
            targetHours: (inp['targetHours'] as num).toDouble(),
            includeRecharge: inp['includeRecharge'] as bool,
          );
          switch (fn) {
            case 'calcInverter':
              _same(output, _inverterMap(result), name);
            case 'sizingNote':
              expect(sizingNote(result), output);
            case 'expansionText':
              expect(expansionText(result), output);
            default:
              final (title, text) = batteryStatusText(result);
              expect([title, text], output);
          }
        case 'calcPlant':
          final map = _asMap(input);
          final inp = _asMap(map['inp']);
          final result = calcPlant(
            _asMap(map['summary']),
            moduleWp: (inp['moduleWp'] as num).toDouble(),
            includeRecharge: inp['includeRecharge'] as bool,
          );
          _same(output, _plantMap(result), name);
        case 'wholePanelCount':
          final raw = (input as List).first;
          final value = raw is String
              ? double.parse(raw)
              : (raw as num).toDouble();
          expect(wholePanelCount(value), output);
        case 'duration':
          final raw = (input as List).first as num?;
          expect(hoursDurationText(raw?.toDouble()), output);
        case 'qualityText':
          expect(qualityText(_asMap((input as List).first)), output);
        default:
          fail('unknown function $fn');
      }
    });
  }
}
