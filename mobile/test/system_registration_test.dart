import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/core/auth/auth_repository.dart';
import 'package:moebios_mobile/core/network/api_client.dart';
import 'package:moebios_mobile/core/theme/app_theme.dart';
import 'package:moebios_mobile/features/system/equipment_tab.dart';
import 'package:moebios_mobile/features/system/registration_form.dart';
import 'package:moebios_mobile/features/system/registration_widgets.dart';
import 'package:moebios_mobile/features/system/system_screen.dart';

import 'support.dart';
import 'system_support.dart';

/// Registering the panels, the battery and the name and model of an inverter
/// from "Equipamentos": what the forms accept (the server's limits, the
/// Brazilian way of typing numbers), the exact body of each save, and what
/// the person sees when it goes well or not. Every value here is made up.

// ---------------------------------------------------------------- the data

/// Two models of the list (one knows its voltage and capacity, one only its
/// voltage) and one that is not a battery.
List<Map<String, dynamic>> _catalog() => [
  {
    'id': 7,
    'manufacturer': 'Marca Exemplo',
    'category': 'battery',
    'model': 'Bateria Lítio 48',
    'technical_specs': {
      'nominal_voltage_v': {'value': 51.2},
      'nominal_capacity_ah': {'value': 100},
    },
    'electrical_constraints': {'manufacturer_max_dod': 0.9},
  },
  {
    'id': 8,
    'manufacturer': 'Marca Teste',
    'category': 'battery',
    'model': 'Bateria Gel 24',
    'technical_specs': {
      'nominal_voltage_v': {'value': 25.6},
    },
    'electrical_constraints': <String, dynamic>{},
  },
  {
    'id': 3,
    'manufacturer': 'Marca Exemplo',
    'category': 'inverter',
    'model': 'Inversor X',
    'technical_specs': <String, dynamic>{},
    'electrical_constraints': <String, dynamic>{},
  },
];

Map<String, dynamic> _dash(List<Map<String, dynamic>> inverters) => {
  ...systemDashboard(inverters),
  'equipment_catalog': _catalog(),
};

/// Inverter 1 has everything registered; inverter 2 has nothing.
Map<String, dynamic> _pair() => _dash([
  systemInverter(),
  systemInverter(
    id: 2,
    name: 'Inversor 2',
    nickname: null,
    model: null,
    panels: false,
    battery: false,
  ),
]);

Map<String, dynamic> _group(int number) => {
  'id': number,
  'name': 'Grupo $number',
  'strings': 1,
  'modules_per_string': 2,
  'module_wp': 400.0,
  'azimuth': 0,
  'tilt': 20,
  'peak_sun_hours': 4.5,
};

// -------------------------------------------------------------- the screen

Future<FakeSystemApi> _open(
  WidgetTester tester,
  Map<String, dynamic> dashboard, {
  double width = 390,
  double height = 6000,
  bool dark = false,
}) async {
  useSystemPhone(tester, width: width, height: height);
  final api = FakeSystemApi(
    dashboardData: dashboard,
    diagramData: systemDiagram(),
  );
  await tester.pumpWidget(
    systemApp(
      api,
      theme: dark ? AppTheme.dark() : AppTheme.light(),
      child: const SystemScreen(),
    ),
  );
  await settleSystem(tester);
  return api;
}

Finder _card(int id) => find.byKey(ValueKey('equipment-$id'));

Finder _register(int id, String kind) => find.descendant(
  of: _card(id),
  matching: find.byKey(ValueKey('register-$kind')),
);

Future<void> _slide(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

Future<void> _openSheet(WidgetTester tester, int id, String kind) async {
  await tester.tap(_register(id, kind));
  await _slide(tester);
}

Finder _input(String key) => find.descendant(
  of: find.byKey(ValueKey(key)),
  matching: find.byType(TextField),
);

String _typed(WidgetTester tester, String key) =>
    tester.widget<TextField>(_input(key)).controller!.text;

Future<void> _type(WidgetTester tester, String key, String text) async {
  await tester.enterText(_input(key), text);
  await tester.pump();
}

final _saveButton = find.byKey(const ValueKey('registration-save'));

bool _canSave(WidgetTester tester) =>
    tester.widget<FilledButton>(_saveButton).onPressed != null;

/// Taps Save and lets the request, the reload and the closing sheet finish.
Future<void> _save(WidgetTester tester) async {
  await tester.tap(_saveButton);
  await settleSystem(tester);
  await tester.pump(const Duration(milliseconds: 500));
}

String _summary(WidgetTester tester) => tester
    .widgetList<Text>(
      find.descendant(
        of: find.byKey(const ValueKey('registration-summary')),
        matching: find.byType(Text),
      ),
    )
    .map((text) => text.data)
    .join(' | ');

bool _hasText(WidgetTester tester, String part) =>
    allTexts(tester).any((text) => text.contains(part));

/// What a lay person should never meet in these forms.
final _jargon = RegExp(
  r'\b(SoC|SOC|BMS|bypass|DC|AC|PV|FV|kWp|Wp|MPPT|strings?|arranjos?|'
  r'topologia|DoD|CC|CA)\b',
  caseSensitive: false,
);

// ---------------------------------------------------------- the api, bare

class _Auth extends AuthRepository {
  @override
  Future<String?> validAccessToken() async => 'token';
}

class _Sent {
  _Sent(this.method, this.path, this.body);

  final String method;
  final String path;
  final Object? body;
}

class _Adapter implements HttpClientAdapter {
  final sent = <_Sent>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    Object? body;
    if (requestStream != null) {
      final bytes = <int>[];
      await for (final chunk in requestStream) {
        bytes.addAll(chunk);
      }
      body = jsonDecode(utf8.decode(bytes));
    }
    sent.add(_Sent(options.method, options.path, body));
    return ResponseBody.fromString(
      '{"saved": true}',
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  setUpAll(initPtBr);

  group('a number typed in Brazil, with the limits of the server', () {
    // [ok] is accepted and [bad] is not, for each field.
    final cases = <String, (NumberRule, List<String>, List<String>)>{
      'fileiras': (
        PvField.strings.rule!,
        ['1', '2', '20'],
        ['0', '21', '2,5', '', 'abc'],
      ),
      'placas por fileira': (
        PvField.modules.rule!,
        ['1', '40'],
        ['0', '41', '1,5'],
      ),
      'potência da placa': (
        PvField.watts.rule!,
        ['50', '550', '460,5', '1.000', '1000'],
        ['49,9', '1.001', '0'],
      ),
      'direção': (
        PvField.azimuth.rule!,
        ['0', '90', '359'],
        ['-1', '360', '90,5'],
      ),
      'inclinação': (PvField.tilt.rule!, ['0', '20', '90'], ['91', '-1']),
      'horas de sol': (
        PvField.sun.rule!,
        ['0,1', '4,5', '4.5', '10'],
        ['0,09', '10,1', '0'],
      ),
      'baterias': (BatteryField.quantity.rule!, ['1', '32'], ['0', '33']),
      'tensão': (
        BatteryField.voltage.rule!,
        ['1', '51,2', '1.000'],
        ['0,9', '1.001'],
      ),
      'capacidade': (
        BatteryField.capacity.rule!,
        ['1', '100', '10.000'],
        ['0,5', '10.001'],
      ),
      'uso': (BatteryField.usable.rule!, ['10', '90', '100'], ['9,9', '100,1']),
      'em série': (BatteryField.series.rule!, ['1', '16'], ['0', '17']),
      'em paralelo': (BatteryField.parallel.rule!, ['1', '32'], ['0', '33']),
      'carga, reserva e saúde': (
        BatteryField.operatorCharge.rule!,
        ['0', '80', '97,5', '100'],
        ['-1', '100,5'],
      ),
      'energia real': (
        BatteryField.effectiveKwh.rule!,
        ['0,01', '9,5', '10.000'],
        ['0,009', '10.001'],
      ),
      'rendimento': (
        BatteryField.dischargeEfficiency.rule!,
        ['10', '95', '100'],
        ['9,9', '101'],
      ),
    };
    cases.forEach((name, spec) {
      final (rule, ok, bad) = spec;
      test('$name: both limits are taken, the next number is not', () {
        for (final text in ok) {
          expect(rule.check(text), isNull, reason: '"$text"');
        }
        for (final text in bad) {
          expect(rule.check(text), isNotNull, reason: '"$text"');
        }
      });
    });

    test('the sentences are in Portuguese and name the range', () {
      expect(
        PvField.strings.rule!.rangeMessage,
        'Informe um número inteiro de 1 a 20.',
      );
      expect(
        PvField.watts.rule!.rangeMessage,
        'Informe um número de 50 a 1000.',
      );
      expect(PvField.sun.rule!.rangeMessage, 'Informe um número de 0,1 a 10.');
      expect(PvField.strings.rule!.check(''), 'Preencha este campo.');
      expect(PvField.strings.rule!.check('', required: false), isNull);
      expect(PvField.strings.rule!.check('abc'), 'Digite só números.');
      expect(
        PvField.strings.rule!.check('2,5'),
        'Use um número inteiro, sem vírgula.',
      );
    });

    test('a text has its length too, counted in letters', () {
      expect(checkText('a' * 80, max: 80), isNull);
      expect(checkText('a' * 81, max: 80), 'Use no máximo 80 letras.');
      // 80 letters with accents are 80 letters.
      expect(checkText('ã' * 80, max: 80), isNull);
      expect(checkText('  ', max: 80, required: true), 'Preencha este campo.');
    });
  });

  group('the panels', () {
    const roof = PvGroupText(
      name: ' Telhado principal ',
      strings: '2',
      modules: '4',
      watts: '550',
      azimuth: '0',
      tilt: '20',
      sun: '4,5',
    );

    test('a group goes as the server wants it, numbers and all', () {
      expect(roof.errors(), isEmpty);
      expect(roof.toBody(), {
        'name': 'Telhado principal',
        'strings': 2,
        'modules_per_string': 4,
        'module_wp': 550,
        'azimuth': 0,
        'tilt': 20,
        'peak_sun_hours': 4.5,
      });
      expect(
        jsonEncode(pvArraysBody([roof])),
        '{"arrays":[{"name":"Telhado principal","strings":2,'
        '"modules_per_string":4,"module_wp":550,"azimuth":0,"tilt":20,'
        '"peak_sun_hours":4.5}]}',
      );
    });

    test('the whole set goes, and an empty set is an empty list', () {
      const garage = PvGroupText(
        name: 'Garagem',
        strings: '1',
        modules: '6',
        watts: '460,5',
        azimuth: '270',
        tilt: '15',
        sun: '4.2',
      );
      final body = pvArraysBody([roof, garage]);
      expect((body['arrays']! as List).length, 2);
      expect((body['arrays']! as List)[1], {
        'name': 'Garagem',
        'strings': 1,
        'modules_per_string': 6,
        'module_wp': 460.5,
        'azimuth': 270,
        'tilt': 15,
        'peak_sun_hours': 4.2,
      });
      expect(jsonEncode(pvArraysBody(const [])), '{"arrays":[]}');
    });

    test('each field says what is wrong, in Portuguese', () {
      const empty = PvGroupText(azimuth: '', tilt: '');
      expect(empty.errors().keys, PvField.values);
      expect(
        empty.errors()[PvField.name],
        'Dê um nome ao grupo, como Telhado principal.',
      );
      final wrong = PvGroupText(
        name: 'a' * 81,
        strings: '21',
        modules: '0',
        watts: '49',
        azimuth: '360',
        tilt: '91',
        sun: '10,1',
      );
      expect(wrong.errors(), {
        PvField.name: 'Use no máximo 80 letras.',
        PvField.strings: 'Informe um número inteiro de 1 a 20.',
        PvField.modules: 'Informe um número inteiro de 1 a 40.',
        PvField.watts: 'Informe um número de 50 a 1000.',
        PvField.azimuth: 'Informe um número inteiro de 0 a 359.',
        PvField.tilt: 'Informe um número inteiro de 0 a 90.',
        PvField.sun: 'Informe um número de 0,1 a 10.',
      });
    });

    test('the summary counts panels and power of the groups it can read', () {
      expect(pvSummary([roof]), '8 placas · 4,4 kW de placas');
      expect(
        pvSummary([
          roof,
          const PvGroupText(
            name: 'Garagem',
            strings: '1',
            modules: '1',
            watts: '460',
          ),
        ]),
        '9 placas · 4,86 kW de placas',
      );
      expect(
        pvSummary([
          const PvGroupText(
            name: 'Um',
            strings: '1',
            modules: '1',
            watts: '1.000',
          ),
        ]),
        '1 placa · 1 kW de placas',
      );
      expect(pvSummary([const PvGroupText()]), isNull);
      expect(pvSummary(const []), isNull);
    });

    test('a group read from the dashboard is typed back the Brazilian way', () {
      final group = PvGroupText.fromJson({
        'id': 4,
        'name': 'Telhado',
        'strings': 2,
        'modules_per_string': 4,
        'module_wp': '460.00',
        'azimuth': 0,
        'tilt': 20,
        'peak_sun_hours': 4.5,
      });
      expect(group.watts, '460');
      expect(group.sun, '4,5');
      expect(group.toBody()['module_wp'], 460);
      expect(group.toBody()['peak_sun_hours'], 4.5);
    });

    test('the points of the compass, in words and degrees', () {
      expect(compassPoints.map((p) => p.degrees), [
        0,
        45,
        90,
        135,
        180,
        225,
        270,
        315,
      ]);
      expect(directionText(0), 'Norte (0°)');
      expect(directionText(90), 'Leste (90°)');
      expect(directionText(180), 'Sul (180°)');
      expect(directionText(270), 'Oeste (270°)');
      expect(directionText(359), 'Norte (359°)');
      expect(directionText(100), 'Leste (100°)');
    });
  });

  group('the battery', () {
    const manual = BatteryText(
      model: 'Lítio 48 V',
      quantity: '4',
      voltage: '51,2',
      capacity: '100',
      usable: '90',
      series: '1',
      parallel: '4',
      bus: 'banco-7',
    );

    test('the essentials: percent becomes fraction, the wiring always goes, '
        'the rest is left out', () {
      expect(manual.errors(), isEmpty);
      final body = manual.toBody();
      expect(body, {
        'equipment_catalog_id': null,
        'model': 'Lítio 48 V',
        'quantity': 4,
        'nominal_voltage': 51.2,
        'capacity_ah': 100,
        'usable_fraction': 0.9,
        'series_units': 1,
        'parallel_units': 4,
        'bus_code': 'banco-7',
        'estimated_dc_ac_efficiency': 0.9,
        'estimated_ac_dc_efficiency': 0.9,
      });
      // What the site does not offer is never sent, and what may be empty
      // and was empty stays out.
      for (final key in [
        'bank_code',
        'max_charge_current_bms',
        'max_discharge_current_bms',
        'minimum_soc_percent',
        'operator_soc_percent',
        'state_of_health_percent',
        'effective_capacity_kwh',
        'estimated_battery_charge_efficiency',
        'estimated_battery_discharge_efficiency',
      ]) {
        expect(body.containsKey(key), isFalse, reason: key);
      }
    });

    test('every field of "Para o instalador" goes with its own unit', () {
      const full = BatteryText(
        catalogId: 7,
        model: 'Bateria Lítio 48',
        quantity: '2',
        voltage: '51,2',
        capacity: '100',
        usable: '90',
        series: '1',
        parallel: '2',
        bus: ' banco A ',
        operatorCharge: '80',
        minimumCharge: '20',
        health: '97,5',
        effectiveKwh: '9,5',
        dischargeEfficiency: '95',
        chargeEfficiency: '96,5',
        inverterToHouse: '93',
        houseToBattery: '91',
      );
      expect(full.errors(), isEmpty);
      expect(full.toBody(), {
        'equipment_catalog_id': 7,
        'model': 'Bateria Lítio 48',
        'quantity': 2,
        'nominal_voltage': 51.2,
        'capacity_ah': 100,
        'usable_fraction': 0.9,
        'series_units': 1,
        'parallel_units': 2,
        'bus_code': 'banco A',
        'operator_soc_percent': 80,
        'minimum_soc_percent': 20,
        'state_of_health_percent': 97.5,
        'effective_capacity_kwh': 9.5,
        'estimated_battery_discharge_efficiency': 0.95,
        'estimated_battery_charge_efficiency': 0.965,
        'estimated_dc_ac_efficiency': 0.93,
        'estimated_ac_dc_efficiency': 0.91,
      });
    });

    test('a field that may be empty is cleared with null; the required ones '
        'cannot be emptied', () {
      final stored = BatteryText.fromConfig(
        {
          'model': 'Lítio 48 V',
          'quantity': 2,
          'nominal_voltage': 51.2,
          'capacity_ah': 100,
          'usable_fraction': 0.9,
          'minimum_soc_percent': '20.00',
          'state_of_health_percent': 97.5,
          'installation': {
            'series_units': 1,
            'parallel_units': 2,
            'bus_code': 'A',
          },
        },
        inverterId: 5,
        defaults: false,
      );
      expect(stored.minimumCharge, '20');
      expect(stored.health, '97,5');
      // Untouched: the same numbers come back.
      expect(stored.toBody(stored), containsPair('minimum_soc_percent', 20));
      expect(
        stored.toBody(stored),
        containsPair('state_of_health_percent', 97.5),
      );
      expect(stored.toBody(stored), containsPair('series_units', 1));
      // Emptied: null for what accepts it; what was empty is not sent.
      final emptied = BatteryText(
        model: stored.model,
        quantity: stored.quantity,
        voltage: stored.voltage,
        capacity: stored.capacity,
        usable: stored.usable,
        minimumCharge: '',
        health: stored.health,
        series: stored.series,
        parallel: stored.parallel,
        bus: stored.bus,
        inverterToHouse: '90',
        houseToBattery: '90',
      );
      final body = emptied.toBody(stored);
      expect(body, containsPair('minimum_soc_percent', null));
      expect(body, containsPair('state_of_health_percent', 97.5));
      expect(body.containsKey('operator_soc_percent'), isFalse);
      // The wiring and the efficiencies of the inverter are never left out:
      // the server saves what is missing as empty, it does not keep the old
      // value.
      expect(body, containsPair('series_units', 1));
      expect(body, containsPair('parallel_units', 2));
      expect(body, containsPair('bus_code', 'A'));
      expect(body, containsPair('estimated_dc_ac_efficiency', 0.9));
      expect(body, containsPair('estimated_ac_dc_efficiency', 0.9));
      // And they cannot be emptied: the form refuses, in words.
      for (final field in [
        BatteryField.series,
        BatteryField.parallel,
        BatteryField.bus,
        BatteryField.inverterToHouse,
        BatteryField.houseToBattery,
      ]) {
        final blank = BatteryText(
          model: 'm',
          quantity: '2',
          voltage: '51,2',
          capacity: '100',
          series: field == BatteryField.series ? '' : '1',
          parallel: field == BatteryField.parallel ? '' : '2',
          bus: field == BatteryField.bus ? '' : 'A',
          inverterToHouse: field == BatteryField.inverterToHouse ? '' : '90',
          houseToBattery: field == BatteryField.houseToBattery ? '' : '90',
        );
        expect(blank.errors(), {
          field: 'Preencha este campo.',
        }, reason: field.name);
      }
    });

    test('a saved battery comes back to the form and goes out the same', () {
      final text = BatteryText.fromConfig(inverterId: 1, {
        'model': 'FLA48100',
        'quantity': '2',
        'nominal_voltage': '51.20',
        'capacity_ah': '100.00',
        'usable_fraction': '0.9500',
        'operator_soc_percent': 80,
        'minimum_soc_percent': 10,
        'state_of_health_percent': 97.5,
        'estimated_dc_ac_efficiency': 0.93,
        'estimated_ac_dc_efficiency': 0.9,
        'estimated_battery_charge_efficiency': 0.965,
        'catalog': {'id': 7},
        'installation': {
          'bank_code': 'A',
          'series_units': 1,
          'parallel_units': 2,
          'bus_code': 'banco-a',
        },
      });
      expect(text.usable, '95');
      expect(text.inverterToHouse, '93');
      expect(text.chargeEfficiency, '96,5');
      expect(text.catalogId, 7);
      expect(text.errors(), isEmpty);
      expect(text.toBody(text), {
        'equipment_catalog_id': 7,
        'model': 'FLA48100',
        'quantity': 2,
        'nominal_voltage': 51.2,
        'capacity_ah': 100,
        'usable_fraction': 0.95,
        'series_units': 1,
        'parallel_units': 2,
        'bus_code': 'banco-a',
        'operator_soc_percent': 80,
        'minimum_soc_percent': 10,
        'state_of_health_percent': 97.5,
        'estimated_battery_charge_efficiency': 0.965,
        'estimated_dc_ac_efficiency': 0.93,
        'estimated_ac_dc_efficiency': 0.9,
      });
    });

    test('a battery never registered starts with what is a guess, not a fact, '
        'and with the common wiring', () {
      final start = BatteryText.starting(3);
      expect(start.usable, '95');
      expect(start.inverterToHouse, '90');
      expect(start.houseToBattery, '90');
      expect(start.quantity, '');
      expect(start.voltage, '');
      expect(start.capacity, '');
      // Side by side: 1 in series; the parallel follows the quantity, so it
      // is empty until there is one. The connection is named for the
      // inverter, which no other inverter of the plant shares.
      expect(start.series, '1');
      expect(start.parallel, '');
      expect(start.bus, 'banco-3');
      expect(defaultBusCode(3), 'banco-3');
      expect(defaultBusCode(4), isNot(defaultBusCode(3)));
    });

    test(
      'a battery registered without its wiring is filled the common way',
      () {
        final config = {
          'model': 'Lítio',
          'quantity': 3,
          'nominal_voltage': 51.2,
          'capacity_ah': 100,
          'usable_fraction': 0.9,
          'installation': {
            'bank_code': 'A',
            'series_units': null,
            'parallel_units': null,
            'bus_code': null,
          },
        };
        final opened = BatteryText.fromConfig(config, inverterId: 5);
        expect(opened.series, '1');
        expect(opened.parallel, '3');
        expect(opened.bus, 'banco-5');
        expect(opened.inverterToHouse, '90');
        expect(opened.errors(), isEmpty);
        // The stored form (nothing filled in) is not the same: Save is on.
        final stored = BatteryText.fromConfig(
          config,
          inverterId: 5,
          defaults: false,
        );
        expect(stored.series, '');
        expect(stored.parallel, '');
        expect(stored.bus, '');
        expect(stored.inverterToHouse, '');
        expect(stored.signature, isNot(opened.signature));
        // What is registered is kept as it is.
        final set = BatteryText.fromConfig({
          ...config,
          'installation': {
            'series_units': 2,
            'parallel_units': 1,
            'bus_code': 'X',
          },
        }, inverterId: 5);
        expect((set.series, set.parallel, set.bus), ('2', '1', 'X'));
      },
    );

    test('a wiring that does not add up is said in plain words', () {
      BatteryText wired(String quantity, String series, String parallel) =>
          BatteryText(
            quantity: quantity,
            voltage: '51,2',
            capacity: '100',
            series: series,
            parallel: parallel,
            bus: 'A',
          );
      expect(
        wired('3', '1', '2').wiringMismatch,
        'Você informou 3 baterias, mas a ligação soma 2 '
        '(1 em série × 2 em paralelo).',
      );
      expect(
        wired('1', '2', '2').wiringMismatch,
        'Você informou 1 bateria, mas a ligação soma 4 '
        '(2 em série × 2 em paralelo).',
      );
      expect(wired('4', '2', '2').wiringMismatch, isNull);
      expect(wired('3', '1', '3').wiringMismatch, isNull);
      // While a number cannot be read there is nothing to compare.
      expect(wired('', '1', '2').wiringMismatch, isNull);
      expect(wired('3', '', '2').wiringMismatch, isNull);
      expect(wired('3', '1', '40').wiringMismatch, isNull);
    });

    test('each field says what is wrong, in Portuguese', () {
      const empty = BatteryText(usable: '');
      expect(empty.errors().keys, [
        BatteryField.model,
        BatteryField.quantity,
        BatteryField.voltage,
        BatteryField.capacity,
        BatteryField.usable,
        BatteryField.series,
        BatteryField.parallel,
        BatteryField.bus,
      ]);
      final wrong = BatteryText(
        model: 'm' * 81,
        quantity: '33',
        voltage: '0',
        capacity: '10001',
        usable: '101',
        series: '17',
        parallel: '0',
        bus: 'b' * 81,
        operatorCharge: '101',
        minimumCharge: '-5',
        health: '101',
        effectiveKwh: '0',
        dischargeEfficiency: '9',
        chargeEfficiency: '101',
        inverterToHouse: '5',
        houseToBattery: '',
      );
      final errors = wrong.errors();
      expect(
        errors.keys,
        containsAll(
          BatteryField.values.where((field) => field != BatteryField.catalog),
        ),
      );
      expect(
        errors[BatteryField.quantity],
        'Informe um número inteiro de 1 a 32.',
      );
      expect(errors[BatteryField.usable], 'Informe um número de 10 a 100.');
      expect(
        errors[BatteryField.series],
        'Informe um número inteiro de 1 a 16.',
      );
      expect(errors[BatteryField.model], 'Use no máximo 80 letras.');
      expect(errors[BatteryField.bus], 'Use no máximo 80 letras.');
      // The efficiencies of the inverter are required too.
      expect(errors[BatteryField.houseToBattery], 'Preencha este campo.');
    });

    test('the summary: how many, about how much, how much can be used', () {
      expect(batterySummary(manual), '4 baterias · cerca de 20 kWh');
      expect(batteryUsableLine(manual), 'Dá para usar cerca de 18 kWh.');
      const two = BatteryText(
        quantity: '2',
        voltage: '51,2',
        capacity: '100',
        usable: '95',
      );
      expect(batterySummary(two), '2 baterias · cerca de 10 kWh');
      const one = BatteryText(
        quantity: '1',
        voltage: '12,8',
        capacity: '100',
        usable: '80',
      );
      expect(batterySummary(one), '1 bateria · cerca de 1,3 kWh');
      expect(batterySummary(const BatteryText()), isNull);
    });

    test('the list holds only batteries, by maker and name', () {
      final models = batteryModelsOf(_catalog());
      expect(models.map((m) => m.title), [
        'Marca Exemplo · Bateria Lítio 48',
        'Marca Teste · Bateria Gel 24',
      ]);
      expect(models[0].voltage, 51.2);
      expect(models[0].capacity, 100);
      expect(models[0].maxUsablePercent, 90);
      expect(models[1].voltage, 25.6);
      expect(models[1].capacity, isNull);
      expect(models[1].maxUsablePercent, isNull);
      expect(batteryModelsOf(null), isEmpty);
    });

    test('the recommended use stands in when the maker gives no limit', () {
      final option = BatteryModelOption.fromJson({
        'id': 9,
        'manufacturer': 'Marca',
        'model': 'Modelo',
        'technical_specs': {
          'recommended_dod_percent': {'value': 80},
        },
        'electrical_constraints': {'manufacturer_max_dod': null},
      });
      expect(option.maxUsablePercent, 80);
    });
  });

  group('name and model', () {
    test('both keys always go, trimmed, and empty goes as empty', () {
      expect(
        const IdentityText(
          nickname: ' Casa da praia ',
          model: ' IVEM ',
        ).toBody(),
        {'nickname': 'Casa da praia', 'model': 'IVEM'},
      );
      expect(const IdentityText().toBody(), {'nickname': '', 'model': ''});
      expect(const IdentityText(nickname: 'Casa').toBody(), {
        'nickname': 'Casa',
        'model': '',
      });
    });

    test('the limits are 80 and 100 letters', () {
      expect(
        IdentityText(nickname: 'a' * 80, model: 'b' * 100).errors(),
        isEmpty,
      );
      expect(IdentityText(nickname: 'a' * 81, model: 'b' * 101).errors(), {
        IdentityField.nickname: 'Use no máximo 80 letras.',
        IdentityField.model: 'Use no máximo 100 letras.',
      });
    });

    test('the nickname starts empty when the inverter has only its name', () {
      final text = IdentityText.fromInverter({
        'name': 'Inversor 1',
        'nickname': '',
        'model': 'IVEM5048',
      });
      expect(text.nickname, '');
      expect(text.model, 'IVEM5048');
    });
  });

  group('what the server answers', () {
    SaveFailure failure(int status, {Object? body, String? blame}) =>
        saveFailure(httpError(status, body: body), messageOnlyKey: blame);

    test('each refusal has its own sentence', () {
      expect(
        failure(403, body: {'code': 'insufficient_scope'}).message,
        'Saia e entre de novo no app para liberar a edição.',
      );
      expect(
        failure(403).message,
        'Saia e entre de novo no app para liberar a edição.',
      );
      expect(
        failure(404).message,
        'Este equipamento não está mais nesta planta.',
      );
      expect(
        failure(429).message,
        'Muitas alterações seguidas. Espere um minuto.',
      );
      expect(
        failure(423, body: {'code': 'password_change_required'}).kind,
        FailureKind.passwordChange,
      );
      expect(failure(401).kind, FailureKind.unauthorized);
      for (final status in [401, 403, 404, 423, 429]) {
        expect(failure(status).canRetry, isFalse, reason: '$status');
      }
    });

    test(
      'a server error and a lost connection keep the text and can retry',
      () {
        for (final status in [500, 502, 503]) {
          final found = failure(status);
          expect(found.kind, FailureKind.server, reason: '$status');
          expect(found.canRetry, isTrue);
          expect(found.message, contains('O que você digitou foi mantido'));
        }
        final offline = saveFailure(
          DioException(
            requestOptions: RequestOptions(path: '/x'),
            type: DioExceptionType.connectionError,
          ),
        );
        expect(offline.kind, FailureKind.offline);
        expect(offline.canRetry, isTrue);
        expect(saveFailure(StateError('x')).canRetry, isTrue);
      },
    );

    test('a 422 names the fields and never carries the English text', () {
      final found = failure(
        422,
        body: {
          'message': 'The arrays.0.strings field must be at least 1. (and 1 more error)',
          'errors': {
            'arrays.0.strings': [
              'The arrays.0.strings field must be at least 1.',
            ],
            'arrays.1.tilt': [
              'The arrays.1.tilt field must not be greater than 90.',
            ],
          },
        },
      );
      expect(found.kind, FailureKind.invalid);
      expect(found.keys, ['arrays.0.strings', 'arrays.1.tilt']);
      expect(
        found.message,
        'Alguns dados não foram aceitos. Confira os campos marcados.',
      );
      expect(found.canRetry, isFalse);
    });

    test('a 422 with only a message is blamed on the field asked', () {
      final found = failure(
        422,
        body: {
          'message': 'Selecione um modelo cadastrado na categoria de baterias.',
        },
        blame: 'equipment_catalog_id',
      );
      expect(found.keys, ['equipment_catalog_id']);
      expect(found.message, isNot(contains('Selecione')));
      expect(failure(422, body: {'message': 'x'}).keys, isEmpty);
    });

    test('the fields of the server are found by their names', () {
      expect(PvField.byKey('module_wp'), PvField.watts);
      expect(PvField.byKey('peak_sun_hours'), PvField.sun);
      expect(BatteryField.byKey('usable_fraction'), BatteryField.usable);
      expect(BatteryField.byKey('equipment_catalog_id'), BatteryField.catalog);
      expect(BatteryField.byKey('capacity_ah'), BatteryField.capacity);
      expect(IdentityField.byKey('nickname'), IdentityField.nickname);
      expect(PvField.byKey('nope'), isNull);
      for (final field in PvField.values) {
        expect(field.refusedMessage, isNot(contains('field')));
      }
      for (final field in BatteryField.values) {
        expect(field.refusedMessage, isNot(contains('field')));
        expect(PvField.byKey(field.key), isNull);
      }
    });

    test('the wiring is said in words of the house, errors first', () {
      expect(wiringNotice(null), isNull);
      expect(wiringNotice(<String, dynamic>{}), isNull);
      expect(
        wiringNotice({
          'status': 'valid',
          'warnings': [
            {'code': 'battery_recommendation_below_inverter_rating'},
          ],
        }),
        isNull,
      );
      final notice = wiringNotice({
        'status': 'invalid',
        'errors': [
          {
            'code': 'dc_bus_shared',
            'message': 'Este barramento DC está associado a mais de um banco.',
          },
        ],
        'warnings': [
          {
            'code': 'series_connection_unknown',
            'message': 'A permissão ... não está confirmada na ficha técnica.',
          },
          {'code': 'connection_limits_unknown', 'message': 'Os limites ...'},
          {'code': 'dc_voltage_range_unknown', 'message': 'A faixa ...'},
          {'code': 'dc_bus_unidentified', 'message': 'O barramento ...'},
        ],
      })!;
      // The same sentence is not said twice, and three at most.
      expect(notice.reasons, [
        'O nome da ligação das baterias já é de outro inversor. '
            'Cada inversor precisa do seu.',
        'Ainda não há dados confirmados do fabricante para conferir esta '
            'ligação.',
        'Falta dar um nome à ligação das baterias deste inversor.',
      ]);
      expect(
        notice.consequence,
        'Enquanto isso, o app não calcula quanto tempo a bateria aguenta.',
      );
    });

    test('a save with no check at all says why, by where the model came from', () {
      final other = savedBatteryNotice(null, fromList: false)!;
      expect(other.title, 'Bateria salva');
      expect(
        other.intro,
        'Para um modelo que não está na lista, o app ainda não calcula quanto '
        'tempo a bateria aguenta. Se a sua bateria aparecer na lista, '
        'escolha o modelo dela.',
      );
      expect(other.reasons, isEmpty);
      expect(other.consequence, isNull);
      final listed = savedBatteryNotice(null, fromList: true)!;
      expect(listed.intro, contains('inversor'));
      expect(listed.intro, isNot(contains('não está na lista')));
      // A check that says valid is nothing to say; one that does not is the
      // wiring notice.
      expect(savedBatteryNotice({'status': 'valid'}, fromList: false), isNull);
      expect(
        savedBatteryNotice({
          'status': 'inconclusive',
          'warnings': [
            {'code': 'dc_bus_unidentified'},
          ],
        }, fromList: false)!.title,
        'Bateria salva, mas falta conferir a ligação',
      );
      // Words of the house, none from the server's side of things.
      final words = RegExp(
        r'barramento|banco\b|ficha|topologia|catálogo|\bDC\b|\bBMS\b|SoC',
        caseSensitive: false,
      );
      for (final text in [other.intro!, listed.intro!, other.title]) {
        expect(words.hasMatch(text), isFalse, reason: text);
        expect(_jargon.hasMatch(text), isFalse, reason: text);
      }
    });

    test('a code the app does not know, and a check with nothing to say', () {
      expect(
        wiringNotice({
          'status': 'inconclusive',
          'warnings': [
            {'code': 'something_new', 'message': 'Mensagem em outra língua.'},
          ],
        })!.reasons,
        ['Confira a ligação das baterias com o instalador.'],
      );
      expect(
        wiringNotice({
          'status': 'invalid',
          'errors': <Object?>[],
          'warnings': <Object?>[],
        })!.reasons,
        [wiringGenericReason],
      );
    });

    test('every code of the server\'s check has a plain sentence', () {
      // The codes of ElectricalTopologyValidator and of the save itself.
      const codes = [
        'topology_incomplete',
        'topology_installation_incomplete',
        'topology_schema_unavailable',
        'topology_catalog_missing',
        'battery_model_mismatch',
        'battery_count_topology_mismatch',
        'mixed_battery_models_not_documented',
        'battery_documentation_missing',
        'inverter_documentation_missing',
        'series_connection_prohibited',
        'series_connection_unknown',
        'parallel_connection_prohibited',
        'parallel_connection_unknown',
        'connection_limits_unknown',
        'maximum_series_units_exceeded',
        'maximum_parallel_units_exceeded',
        'dc_voltage_range_unknown',
        'dc_voltage_range_incompatible',
        'power_limits_incomplete',
        'battery_recommendation_below_inverter_rating',
        'dc_bus_unidentified',
        'dc_bus_shared',
      ];
      for (final code in codes) {
        expect(wiringReasons, contains(code), reason: code);
      }
      // None of them carries a word the person would not know.
      final words = RegExp(
        r'barramento|banco\b|ficha|topologia|catálogo|\bDC\b|\bBMS\b|SoC',
        caseSensitive: false,
      );
      for (final text in [
        ...wiringReasons.values,
        wiringGenericReason,
        wiringConsequence,
      ]) {
        expect(words.hasMatch(text), isFalse, reason: text);
        expect(_jargon.hasMatch(text), isFalse, reason: text);
      }
    });
  });

  group('the requests of the app', () {
    late _Adapter adapter;
    late ApiClient api;

    setUp(() {
      adapter = _Adapter();
      api = ApiClient(
        _Auth(),
        dio: Dio(BaseOptions(baseUrl: 'https://example.test/api/v1'))
          ..httpClientAdapter = adapter,
      );
    });

    test('the panels go to their route as the whole set', () async {
      await api.savePvArrays(4, 9, [
        const PvGroupText(
          name: 'Telhado',
          strings: '2',
          modules: '4',
          watts: '550',
          sun: '4,5',
        ).toBody(),
      ]);
      await api.savePvArrays(4, 9, const []);
      expect(adapter.sent[0].method, 'POST');
      expect(adapter.sent[0].path, '/plants/4/inverters/9/pv-arrays');
      expect(adapter.sent[0].body, {
        'arrays': [
          {
            'name': 'Telhado',
            'strings': 2,
            'modules_per_string': 4,
            'module_wp': 550,
            'azimuth': 0,
            'tilt': 20,
            'peak_sun_hours': 4.5,
          },
        ],
      });
      expect(adapter.sent[1].body, {'arrays': <Object?>[]});
    });

    test('the battery goes to its route with the body as it is', () async {
      final body = const BatteryText(
        catalogId: 7,
        model: 'Bateria Lítio 48',
        quantity: '2',
        voltage: '51,2',
        capacity: '100',
        usable: '90',
        series: '1',
        parallel: '2',
        bus: 'banco-9',
      ).toBody();
      await api.saveBatteryConfig(4, 9, body);
      expect(adapter.sent.single.method, 'POST');
      expect(adapter.sent.single.path, '/plants/4/inverters/9/battery-config');
      expect(adapter.sent.single.body, {
        'equipment_catalog_id': 7,
        'model': 'Bateria Lítio 48',
        'quantity': 2,
        'nominal_voltage': 51.2,
        'capacity_ah': 100,
        'usable_fraction': 0.9,
        'series_units': 1,
        'parallel_units': 2,
        'bus_code': 'banco-9',
        'estimated_dc_ac_efficiency': 0.9,
        'estimated_ac_dc_efficiency': 0.9,
      });
    });

    test('the name and model go by PATCH, both of them', () async {
      await api.saveInverterIdentity(
        4,
        9,
        nickname: 'Casa da praia',
        model: '',
      );
      expect(adapter.sent.single.method, 'PATCH');
      expect(adapter.sent.single.path, '/plants/4/inverters/9/identity');
      expect(adapter.sent.single.body, {
        'nickname': 'Casa da praia',
        'model': '',
      });
    });
  });

  group('in Equipamentos', () {
    testWidgets('each inverter says to register or to change, no "site"', (
      tester,
    ) async {
      await _open(tester, _pair());
      for (final kind in ['panels', 'battery', 'identity']) {
        expect(_register(1, kind), findsOneWidget);
        expect(_register(2, kind), findsOneWidget);
      }
      expect(
        find.descendant(of: _card(1), matching: find.text('Alterar placas')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: _card(1), matching: find.text('Alterar bateria')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: _card(1),
          matching: find.text('Alterar nome e modelo'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: _card(2), matching: find.text('Cadastrar placas')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: _card(2), matching: find.text('Cadastrar bateria')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: _card(2),
          matching: find.text('Cadastrar nome e modelo'),
        ),
        findsOneWidget,
      );
      expect(_hasText(tester, 'pelo site'), isFalse);
      expect(_hasText(tester, 'use o site'), isFalse);
      expect(tester.takeException(), isNull);
      await disposeScreen(tester);
    });

    testWidgets('without a plant the card only shows', (tester) async {
      useSystemPhone(tester);
      await tester.pumpWidget(
        systemApp(
          FakeSystemApi(dashboardData: _pair()),
          child: SingleChildScrollView(
            child: EquipmentTab(
              inverters: [systemInverter()],
              gridDevices: const [],
              now: DateTime.now(),
              onOpenReports: () {},
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(const ValueKey('register-panels')), findsNothing);
      expect(find.text('Ver relatórios'), findsOneWidget);
      await disposeScreen(tester);
    });
  });

  group('the panels sheet', () {
    testWidgets('changes a group: summary live, save sends the whole set', (
      tester,
    ) async {
      final api = await _open(tester, _pair());
      api.onRegistrationSaved = () {
        final inverter = systemInverter();
        (inverter['pv_arrays'] as List).first['modules_per_string'] = 5;
        api.dashboardData = _dash([inverter, systemInverter(id: 2)]);
      };
      await _openSheet(tester, 1, 'panels');

      expect(_summary(tester), startsWith('8 placas · 3,68 kW de placas'));
      expect(_canSave(tester), isFalse);
      expect(find.byKey(const ValueKey('registration-reason')), findsOneWidget);
      // The group is shut: what it holds is one line.
      expect(find.text('Telhado principal'), findsWidgets);
      expect(
        find.text('8 placas de 460 W · Norte (0°) · inclinação 20°'),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('pv-edit-0')));
      await tester.pump();
      expect(_typed(tester, 'pv-field-0-strings'), '2');
      expect(_typed(tester, 'pv-field-0-modules_per_string'), '4');
      expect(_typed(tester, 'pv-field-0-module_wp'), '460');
      expect(_typed(tester, 'pv-field-0-peak_sun_hours'), '4,5');
      expect(_canSave(tester), isFalse);

      await _type(tester, 'pv-field-0-modules_per_string', '5');
      expect(_summary(tester), startsWith('10 placas · 4,6 kW de placas'));
      expect(_canSave(tester), isTrue);

      await _save(tester);
      expect(api.panelSaves, hasLength(1));
      final save = api.panelSaves.single;
      expect((save.plant, save.inverter), (1, 1));
      expect(save.arrays, [
        {
          'name': 'Telhado principal',
          'strings': 2,
          'modules_per_string': 5,
          'module_wp': 460,
          'azimuth': 0,
          'tilt': 20,
          'peak_sun_hours': 4.5,
        },
      ]);
      // The sheet is gone, the screen was read again and the sentence says so.
      expect(_saveButton, findsNothing);
      expect(api.count('dashboard'), 2);
      expect(find.text('Placas salvas.'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await disposeScreen(tester);
    });

    testWidgets('a first registration: one empty group, Save waits for it', (
      tester,
    ) async {
      final api = await _open(tester, _pair());
      await _openSheet(tester, 2, 'panels');

      expect(
        _summary(tester),
        startsWith('Preencha um grupo para ver o total'),
      );
      expect(_canSave(tester), isFalse);
      expect(
        find.text('Falta preencher ou corrigir: Nome do grupo (Grupo 1).'),
        findsOneWidget,
      );
      // The site's own starting values: north and 20 degrees.
      expect(_typed(tester, 'pv-field-0-azimuth'), '0');
      expect(_typed(tester, 'pv-field-0-tilt'), '20');
      expect(_typed(tester, 'pv-field-0-name'), '');

      await _type(tester, 'pv-field-0-name', 'Telhado principal');
      await _type(tester, 'pv-field-0-strings', '2');
      await _type(tester, 'pv-field-0-modules_per_string', '4');
      await _type(tester, 'pv-field-0-module_wp', '550');
      expect(_canSave(tester), isFalse);
      await _type(tester, 'pv-field-0-peak_sun_hours', '4,5');
      expect(_canSave(tester), isTrue);
      expect(_summary(tester), startsWith('8 placas · 4,4 kW de placas'));

      // A direction in words fills the degrees.
      await tester.tap(find.byKey(const ValueKey('pv-point-0-180')));
      await tester.pump();
      expect(_typed(tester, 'pv-field-0-azimuth'), '180');
      await tester.tap(find.byKey(const ValueKey('pv-point-0-0')));
      await tester.pump();
      expect(_typed(tester, 'pv-field-0-azimuth'), '0');

      await _save(tester);
      expect(api.panelSaves.single.arrays, [
        {
          'name': 'Telhado principal',
          'strings': 2,
          'modules_per_string': 4,
          'module_wp': 550,
          'azimuth': 0,
          'tilt': 20,
          'peak_sun_hours': 4.5,
        },
      ]);
      expect(api.panelSaves.single.inverter, 2);
      await disposeScreen(tester);
    });

    testWidgets('a group is added and the whole set goes in order', (
      tester,
    ) async {
      final api = await _open(tester, _pair());
      await _openSheet(tester, 1, 'panels');
      await tester.tap(find.byKey(const ValueKey('pv-add')));
      await tester.pump();
      expect(_canSave(tester), isFalse);
      await _type(tester, 'pv-field-1-name', 'Garagem');
      await _type(tester, 'pv-field-1-strings', '1');
      await _type(tester, 'pv-field-1-modules_per_string', '6');
      await _type(tester, 'pv-field-1-module_wp', '1.000');
      await _type(tester, 'pv-field-1-azimuth', '270');
      await _type(tester, 'pv-field-1-tilt', '15');
      await _type(tester, 'pv-field-1-peak_sun_hours', '4.2');
      expect(_summary(tester), startsWith('14 placas · 9,68 kW de placas'));
      await _save(tester);
      final arrays = api.panelSaves.single.arrays;
      expect(arrays.map((a) => a['name']), ['Telhado principal', 'Garagem']);
      expect(arrays[1], {
        'name': 'Garagem',
        'strings': 1,
        'modules_per_string': 6,
        'module_wp': 1000,
        'azimuth': 270,
        'tilt': 15,
        'peak_sun_hours': 4.2,
      });
      await disposeScreen(tester);
    });

    testWidgets('a group is removed after asking, and all removed save []', (
      tester,
    ) async {
      final api = await _open(tester, _pair());
      await _openSheet(tester, 1, 'panels');
      // "Cancelar" keeps it.
      await tester.tap(find.byKey(const ValueKey('pv-remove-0')));
      await _slide(tester);
      expect(find.text('Remover este grupo de placas?'), findsOneWidget);
      await tester.tap(find.text('Cancelar'));
      await _slide(tester);
      expect(find.byKey(const ValueKey('pv-group-0')), findsOneWidget);
      expect(_canSave(tester), isFalse);
      // "Remover" takes it out, and the sheet says what Save will do.
      await tester.tap(find.byKey(const ValueKey('pv-remove-0')));
      await _slide(tester);
      await tester.tap(find.byKey(const ValueKey('pv-confirm-remove')));
      await _slide(tester);
      expect(find.byKey(const ValueKey('pv-group-0')), findsNothing);
      expect(_summary(tester), startsWith('Nenhum grupo de placas'));
      expect(
        find.text(
          'Sem grupos. Ao salvar assim, as placas deste inversor serão apagadas.',
        ),
        findsOneWidget,
      );
      expect(_canSave(tester), isTrue);
      await _save(tester);
      expect(api.panelSaves.single.arrays, isEmpty);
      expect(find.text('Placas salvas.'), findsOneWidget);
      await disposeScreen(tester);
    });

    testWidgets('an inverter with no groups has nothing to save by emptying', (
      tester,
    ) async {
      final api = await _open(tester, _pair());
      await _openSheet(tester, 2, 'panels');
      await tester.tap(find.byKey(const ValueKey('pv-remove-0')));
      await _slide(tester);
      await tester.tap(find.byKey(const ValueKey('pv-confirm-remove')));
      await _slide(tester);
      expect(find.text('Nenhum grupo de placas ainda.'), findsOneWidget);
      expect(_canSave(tester), isFalse);
      expect(api.panelSaves, isEmpty);
      await disposeScreen(tester);
    });

    testWidgets('twelve groups are the most: the button goes away', (
      tester,
    ) async {
      final inverter = systemInverter();
      inverter['pv_arrays'] = [for (var i = 1; i <= 11; i++) _group(i)];
      await _open(tester, _dash([inverter]));
      await _openSheet(tester, 1, 'panels');
      expect(find.byKey(const ValueKey('pv-add')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('pv-add')));
      await tester.pump();
      expect(find.byKey(const ValueKey('pv-group-11')), findsOneWidget);
      expect(find.byKey(const ValueKey('pv-add')), findsNothing);
      expect(
        find.text('Você chegou ao limite de 12 grupos de placas.'),
        findsOneWidget,
      );
      await disposeScreen(tester);
    });

    testWidgets('each limit shows its sentence beside the field', (
      tester,
    ) async {
      await _open(tester, _pair());
      await _openSheet(tester, 2, 'panels');
      await _type(tester, 'pv-field-0-strings', '21');
      expect(find.text('Informe um número inteiro de 1 a 20.'), findsOneWidget);
      await _type(tester, 'pv-field-0-strings', '2');
      expect(find.text('Informe um número inteiro de 1 a 20.'), findsNothing);
      await _type(tester, 'pv-field-0-module_wp', '40');
      expect(find.text('Informe um número de 50 a 1000.'), findsOneWidget);
      await _type(tester, 'pv-field-0-peak_sun_hours', '11');
      expect(find.text('Informe um número de 0,1 a 10.'), findsOneWidget);
      await _type(tester, 'pv-field-0-azimuth', '360');
      expect(
        find.text('Informe um número inteiro de 0 a 359.'),
        findsOneWidget,
      );
      await _type(tester, 'pv-field-0-tilt', '2,5');
      expect(find.text('Use um número inteiro, sem vírgula.'), findsOneWidget);
      expect(_canSave(tester), isFalse);
      // Letters never get into a number field.
      await _type(tester, 'pv-field-0-strings', 'ab3');
      expect(_typed(tester, 'pv-field-0-strings'), '3');
      await disposeScreen(tester);
    });

    testWidgets('a refused field is marked in Portuguese, the text is kept', (
      tester,
    ) async {
      final api = await _open(tester, _pair());
      await _openSheet(tester, 1, 'panels');
      await tester.tap(find.byKey(const ValueKey('pv-edit-0')));
      await tester.pump();
      await _type(tester, 'pv-field-0-strings', '3');
      api.registrationError = httpError(
        422,
        body: {
          'message': 'The arrays.0.strings field must be an integer. (and 1 more error)',
          'errors': {
            'arrays.0.strings': [
              'The arrays.0.strings field must be an integer.',
            ],
            'arrays.0.peak_sun_hours': [
              'The arrays.0.peak sun hours field must not be greater than 10.',
            ],
          },
        },
      );
      await _save(tester);
      expect(
        find.text(
          'Alguns dados não foram aceitos. Confira os campos marcados.',
        ),
        findsOneWidget,
      );
      expect(find.text('Informe um número inteiro de 1 a 20.'), findsOneWidget);
      expect(find.text('Informe um número de 0,1 a 10.'), findsOneWidget);
      expect(_hasText(tester, 'must be'), isFalse);
      expect(_typed(tester, 'pv-field-0-strings'), '3');
      expect(_saveButton, findsOneWidget);
      // Typing in the field takes its mark away.
      await _type(tester, 'pv-field-0-strings', '4');
      expect(find.text('Informe um número inteiro de 1 a 20.'), findsNothing);
      expect(find.text('Informe um número de 0,1 a 10.'), findsOneWidget);
      await disposeScreen(tester);
    });

    testWidgets('a 422 about the number of groups says so', (tester) async {
      final api = await _open(tester, _pair());
      await _openSheet(tester, 1, 'panels');
      await tester.tap(find.byKey(const ValueKey('pv-add')));
      await tester.pump();
      await _type(tester, 'pv-field-1-name', 'Outro');
      await _type(tester, 'pv-field-1-strings', '1');
      await _type(tester, 'pv-field-1-modules_per_string', '1');
      await _type(tester, 'pv-field-1-module_wp', '400');
      await _type(tester, 'pv-field-1-peak_sun_hours', '4');
      api.registrationError = httpError(
        422,
        body: {
          'message': 'The arrays field must not have more than 12 items.',
          'errors': {
            'arrays': ['The arrays field must not have more than 12 items.'],
          },
        },
      );
      await _save(tester);
      expect(find.text('Use no máximo 12 grupos de placas.'), findsOneWidget);
      expect(_hasText(tester, 'must not'), isFalse);
      await disposeScreen(tester);
    });
  });

  group('the battery sheet', () {
    testWidgets(
      'the list of models, "Outro modelo", and the shut installer block',
      (tester) async {
        await _open(tester, _pair());
        await _openSheet(tester, 2, 'battery');
        expect(find.text('Cadastrar bateria'), findsWidgets);
        expect(find.text('Marca Exemplo · Bateria Lítio 48'), findsOneWidget);
        expect(find.text('Marca Teste · Bateria Gel 24'), findsOneWidget);
        expect(find.text('Outro modelo'), findsOneWidget);
        expect(find.textContaining('Inversor X'), findsNothing);
        // Another model is chosen at first: its own name is asked.
        expect(
          find.byKey(const ValueKey('battery-field-model')),
          findsOneWidget,
        );
        // The technical part starts shut and opens on a tap.
        expect(find.text('Para o instalador'), findsOneWidget);
        expect(find.text('Baterias ligadas em série'), findsNothing);
        await tester.tap(find.text('Para o instalador'));
        await tester.pump();
        expect(find.text('Baterias ligadas em série'), findsOneWidget);
        expect(
          find.text(
            'Identificação da ligação em corrente contínua (barramento)',
          ),
          findsOneWidget,
        );
        await tester.tap(find.text('Para o instalador'));
        await tester.pump();
        expect(find.text('Baterias ligadas em série'), findsNothing);
        await disposeScreen(tester);
      },
    );

    testWidgets('a model of the list fills and locks what it knows', (
      tester,
    ) async {
      final api = await _open(tester, _pair());
      await _openSheet(tester, 2, 'battery');
      await tester.tap(find.byKey(const ValueKey('battery-model-7')));
      await tester.pump();
      // The name field is gone, the voltage and capacity are the list's.
      expect(find.byKey(const ValueKey('battery-field-model')), findsNothing);
      expect(_typed(tester, 'battery-field-nominal_voltage'), '51,2');
      expect(_typed(tester, 'battery-field-capacity_ah'), '100');
      expect(
        tester
            .widget<TextField>(_input('battery-field-nominal_voltage'))
            .readOnly,
        isTrue,
      );
      expect(find.text('Vem do modelo escolhido.'), findsNWidgets(2));
      // The use is held to the maker's limit, as the site does.
      expect(_typed(tester, 'battery-field-usable_fraction'), '90');
      expect(
        find.text('Para este modelo, o fabricante indica até 90%.'),
        findsOneWidget,
      );
      await _type(tester, 'battery-field-quantity', '2');
      expect(_summary(tester), startsWith('2 baterias · cerca de 10 kWh'));
      expect(_summary(tester), contains('Dá para usar cerca de 9,2 kWh.'));
      expect(_canSave(tester), isTrue);

      await _type(tester, 'battery-field-usable_fraction', '95');
      expect(
        find.text('Este modelo aceita no máximo 90%. O sistema vai usar 90%.'),
        findsOneWidget,
      );
      await _type(tester, 'battery-field-usable_fraction', '90');

      await _save(tester);
      // The common wiring goes with it: 1 in series, the parallel as many as
      // the batteries, the connection named for this inverter.
      expect(api.batterySaves.single.body, {
        'equipment_catalog_id': 7,
        'model': 'Bateria Lítio 48',
        'quantity': 2,
        'nominal_voltage': 51.2,
        'capacity_ah': 100,
        'usable_fraction': 0.9,
        'series_units': 1,
        'parallel_units': 2,
        'bus_code': 'banco-2',
        'estimated_dc_ac_efficiency': 0.9,
        'estimated_ac_dc_efficiency': 0.9,
      });
      expect(
        (api.batterySaves.single.plant, api.batterySaves.single.inverter),
        (1, 2),
      );
      expect(find.text('Bateria salva.'), findsOneWidget);
      expect(find.textContaining('Atenção'), findsNothing);
      expect(api.count('dashboard'), 2);
      await disposeScreen(tester);
    });

    testWidgets(
      'a model that knows only the voltage leaves the capacity open',
      (tester) async {
        await _open(tester, _pair());
        await _openSheet(tester, 2, 'battery');
        await tester.tap(find.byKey(const ValueKey('battery-model-8')));
        await tester.pump();
        expect(_typed(tester, 'battery-field-nominal_voltage'), '25,6');
        expect(
          tester
              .widget<TextField>(_input('battery-field-nominal_voltage'))
              .readOnly,
          isTrue,
        );
        expect(
          tester
              .widget<TextField>(_input('battery-field-capacity_ah'))
              .readOnly,
          isFalse,
        );
        expect(find.text('Vem do modelo escolhido.'), findsOneWidget);
        // No limit from the maker: the use stays as it was (95).
        expect(_typed(tester, 'battery-field-usable_fraction'), '95');
        // Back to "Outro modelo": everything is open again.
        await tester.tap(find.byKey(const ValueKey('battery-model-other')));
        await tester.pump();
        expect(
          tester
              .widget<TextField>(_input('battery-field-nominal_voltage'))
              .readOnly,
          isFalse,
        );
        await disposeScreen(tester);
      },
    );

    testWidgets('another model, typed, with the installer block filled', (
      tester,
    ) async {
      final api = await _open(tester, _pair());
      await _openSheet(tester, 2, 'battery');
      await _type(tester, 'battery-field-model', 'Lítio 48 V');
      await _type(tester, 'battery-field-quantity', '4');
      await _type(tester, 'battery-field-nominal_voltage', '51,2');
      await _type(tester, 'battery-field-capacity_ah', '100');
      await _type(tester, 'battery-field-usable_fraction', '80');
      await tester.tap(find.text('Para o instalador'));
      await tester.pump();
      await _type(tester, 'battery-field-series_units', '2');
      await _type(tester, 'battery-field-parallel_units', '2');
      await _type(tester, 'battery-field-bus_code', 'banco A');
      await _type(tester, 'battery-field-minimum_soc_percent', '20');
      await _type(tester, 'battery-field-state_of_health_percent', '97,5');
      await _type(
        tester,
        'battery-field-estimated_battery_discharge_efficiency',
        '95',
      );
      expect(_summary(tester), startsWith('4 baterias · cerca de 20 kWh'));
      await _save(tester);
      expect(api.batterySaves.single.body, {
        'equipment_catalog_id': null,
        'model': 'Lítio 48 V',
        'quantity': 4,
        'nominal_voltage': 51.2,
        'capacity_ah': 100,
        'usable_fraction': 0.8,
        'series_units': 2,
        'parallel_units': 2,
        'bus_code': 'banco A',
        'minimum_soc_percent': 20,
        'state_of_health_percent': 97.5,
        'estimated_battery_discharge_efficiency': 0.95,
        'estimated_dc_ac_efficiency': 0.9,
        'estimated_ac_dc_efficiency': 0.9,
      });
      await disposeScreen(tester);
    });

    testWidgets(
      'a battery registered comes back, and clearing a field clears it',
      (tester) async {
        final inverter = systemInverter();
        final config = inverter['battery_config'] as Map<String, dynamic>;
        config['minimum_soc_percent'] = '20.00';
        config['estimated_dc_ac_efficiency'] = 0.93;
        config['estimated_ac_dc_efficiency'] = 0.9;
        config['installation'] = {
          'bank_code': 'A',
          'series_units': 1,
          'parallel_units': 2,
          'bus_code': 'A-DC',
        };
        final api = await _open(tester, _dash([inverter]));
        await _openSheet(tester, 1, 'battery');
        expect(find.text('Alterar bateria'), findsWidgets);
        expect(_typed(tester, 'battery-field-model'), 'FLA48100');
        expect(_typed(tester, 'battery-field-quantity'), '2');
        expect(_typed(tester, 'battery-field-nominal_voltage'), '51,2');
        expect(_typed(tester, 'battery-field-capacity_ah'), '100');
        expect(_typed(tester, 'battery-field-usable_fraction'), '95');
        expect(_summary(tester), startsWith('2 baterias · cerca de 10 kWh'));
        expect(_canSave(tester), isFalse);
        // The installer block opens by itself only when it has a problem: now it
        // is shut, and what it holds is there to see once opened.
        await tester.tap(find.text('Para o instalador'));
        await tester.pump();
        expect(_typed(tester, 'battery-field-series_units'), '1');
        expect(_typed(tester, 'battery-field-bus_code'), 'A-DC');
        expect(_typed(tester, 'battery-field-minimum_soc_percent'), '20');
        expect(
          _typed(tester, 'battery-field-estimated_dc_ac_efficiency'),
          '93',
        );
        await _type(tester, 'battery-field-minimum_soc_percent', '');
        // 1 in series and 2 side by side for 2 batteries is the common
        // wiring: with a third battery the parallel follows.
        await _type(tester, 'battery-field-quantity', '3');
        expect(_typed(tester, 'battery-field-parallel_units'), '3');
        await _save(tester);
        expect(api.batterySaves.single.body, {
          'equipment_catalog_id': null,
          'model': 'FLA48100',
          'quantity': 3,
          'nominal_voltage': 51.2,
          'capacity_ah': 100,
          'usable_fraction': 0.95,
          'series_units': 1,
          'parallel_units': 3,
          'bus_code': 'A-DC',
          'minimum_soc_percent': null,
          'estimated_dc_ac_efficiency': 0.93,
          'estimated_ac_dc_efficiency': 0.9,
        });
        await disposeScreen(tester);
      },
    );

    testWidgets('each limit shows its sentence, and Save waits', (
      tester,
    ) async {
      await _open(tester, _pair());
      await _openSheet(tester, 2, 'battery');
      await _type(tester, 'battery-field-quantity', '33');
      expect(find.text('Informe um número inteiro de 1 a 32.'), findsOneWidget);
      await _type(tester, 'battery-field-nominal_voltage', '0');
      expect(find.text('Informe um número de 1 a 1000.'), findsOneWidget);
      await _type(tester, 'battery-field-capacity_ah', '10001');
      expect(find.text('Informe um número de 1 a 10000.'), findsOneWidget);
      await _type(tester, 'battery-field-usable_fraction', '101');
      expect(find.text('Informe um número de 10 a 100.'), findsOneWidget);
      expect(_summary(tester), startsWith('Preencha os dados'));
      expect(_canSave(tester), isFalse);
      await _type(tester, 'battery-field-quantity', '2');
      await _type(tester, 'battery-field-nominal_voltage', '51,2');
      await _type(tester, 'battery-field-capacity_ah', '100');
      await _type(tester, 'battery-field-usable_fraction', '90');
      // A name is still missing.
      expect(_canSave(tester), isFalse);
      expect(
        find.text('Falta preencher ou corrigir: Nome do modelo.'),
        findsOneWidget,
      );
      await _type(tester, 'battery-field-model', 'Lítio');
      expect(_canSave(tester), isTrue);
      await disposeScreen(tester);
    });

    Future<FakeSystemApi> newBattery(
      WidgetTester tester, {
      Map<String, dynamic>? answer,
    }) async {
      final api = await _open(tester, _pair());
      if (answer != null) {
        api.topologyAnswer = answer;
      }
      await _openSheet(tester, 2, 'battery');
      await _type(tester, 'battery-field-model', 'Lítio');
      await _type(tester, 'battery-field-quantity', '2');
      await _type(tester, 'battery-field-nominal_voltage', '51,2');
      await _type(tester, 'battery-field-capacity_ah', '100');
      return api;
    }

    testWidgets('a wiring not confirmed is said in a box that stays', (
      tester,
    ) async {
      final api = await newBattery(
        tester,
        answer: {
          'status': 'inconclusive',
          'errors': [],
          'warnings': [
            {
              'code': 'dc_bus_unidentified',
              'message': 'O barramento independente deste banco não está identificado.',
            },
            {
              'code': 'connection_limits_unknown',
              'message': 'Os limites não estão documentados na ficha técnica.',
            },
            {
              'code': 'series_connection_unknown',
              'message': 'A permissão não está confirmada na ficha técnica.',
            },
          ],
        },
      );
      await _save(tester);
      // Saved all the same.
      expect(api.batterySaves, hasLength(1));
      expect(_saveButton, findsNothing);
      expect(find.byKey(const ValueKey('wiring-dialog')), findsOneWidget);
      expect(
        find.text('Bateria salva, mas falta conferir a ligação'),
        findsOneWidget,
      );
      expect(
        find.text('Falta dar um nome à ligação das baterias deste inversor.'),
        findsOneWidget,
      );
      // Two codes that mean the same say it once.
      expect(
        find.text(
          'Ainda não há dados confirmados do fabricante para conferir esta '
          'ligação.',
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          'Enquanto isso, o app não calcula quanto tempo a bateria aguenta.',
        ),
        findsOneWidget,
      );
      // The server's own words never reach the screen.
      expect(_hasText(tester, 'barramento'), isFalse);
      expect(_hasText(tester, 'ficha técnica'), isFalse);
      expect(_hasText(tester, 'banco'), isFalse);
      // A tap outside does not close it, and neither does waiting.
      await tester.tapAt(const Offset(5, 5));
      await tester.pump(const Duration(seconds: 30));
      expect(find.byKey(const ValueKey('wiring-dialog')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('wiring-ok')));
      await _slide(tester);
      expect(find.byKey(const ValueKey('wiring-dialog')), findsNothing);
      expect(tester.takeException(), isNull);
      await disposeScreen(tester);
    });

    testWidgets('an error of the wiring comes before the warnings', (
      tester,
    ) async {
      await newBattery(
        tester,
        answer: {
          'status': 'invalid',
          'errors': [
            {
              'code': 'dc_bus_shared',
              'message': 'Este barramento DC está associado a outro banco.',
            },
          ],
          'warnings': [
            {'code': 'dc_bus_unidentified', 'message': 'Aviso menor.'},
          ],
        },
      );
      await _save(tester);
      final reasons = tester
          .widgetList<Text>(
            find.descendant(
              of: find.byKey(const ValueKey('wiring-dialog')),
              matching: find.byType(Text),
            ),
          )
          .map((text) => text.data)
          .whereType<String>()
          .toList();
      expect(
        reasons.indexOf(
          'O nome da ligação das baterias já é de outro inversor. '
          'Cada inversor precisa do seu.',
        ),
        lessThan(
          reasons.indexOf(
            'Falta dar um nome à ligação das baterias deste inversor.',
          ),
        ),
      );
      expect(_hasText(tester, 'Aviso menor'), isFalse);
      await disposeScreen(tester);
    });

    testWidgets('a code the app does not know gets the general sentence', (
      tester,
    ) async {
      await newBattery(
        tester,
        answer: {
          'status': 'inconclusive',
          'warnings': [
            {'code': 'brand_new_code', 'message': 'Something in English.'},
          ],
        },
      );
      await _save(tester);
      expect(
        find.text('Confira a ligação das baterias com o instalador.'),
        findsOneWidget,
      );
      expect(_hasText(tester, 'English'), isFalse);
      await disposeScreen(tester);
    });

    testWidgets('a wiring confirmed is a quiet line', (tester) async {
      await newBattery(
        tester,
        answer: {'status': 'valid', 'errors': [], 'warnings': []},
      );
      await _save(tester);
      expect(find.byKey(const ValueKey('wiring-dialog')), findsNothing);
      expect(find.text('Bateria salva.'), findsOneWidget);
      await disposeScreen(tester);
    });

    testWidgets('a model of the list, confirmed, stays a quiet line', (
      tester,
    ) async {
      final api = await _open(tester, _pair());
      await _openSheet(tester, 2, 'battery');
      await tester.tap(find.byKey(const ValueKey('battery-model-7')));
      await tester.pump();
      await _type(tester, 'battery-field-quantity', '2');
      expect(api.topologyAnswer, containsPair('status', 'valid'));
      await _save(tester);
      expect(api.batterySaves.single.body['equipment_catalog_id'], 7);
      expect(find.byKey(const ValueKey('wiring-dialog')), findsNothing);
      expect(find.text('Bateria salva.'), findsOneWidget);
      await disposeScreen(tester);
    });

    testWidgets('another model: saved, and the box says why nothing is '
        'calculated', (tester) async {
      // The server has no technical record of a model that is not in the list:
      // no check, so `topology_validation` is null and the calculations stay
      // suspended.
      final api = await newBattery(tester);
      api.topologyAnswer = null;
      await _save(tester);
      expect(api.batterySaves, hasLength(1));
      expect(api.batterySaves.single.body['equipment_catalog_id'], isNull);
      expect(find.byKey(const ValueKey('wiring-dialog')), findsOneWidget);
      expect(find.text('Bateria salva'), findsOneWidget);
      expect(find.text('Bateria salva.'), findsNothing);
      expect(
        find.text(
          'Para um modelo que não está na lista, o app ainda não calcula '
          'quanto tempo a bateria aguenta. Se a sua bateria aparecer na '
          'lista, escolha o modelo dela.',
        ),
        findsOneWidget,
      );
      // No list of reasons, no second sentence: just that one.
      expect(find.byIcon(Icons.info_outline_rounded), findsNothing);
      expect(_hasText(tester, 'Enquanto isso'), isFalse);
      final found = [
        for (final text in allTexts(tester))
          if (_jargon.hasMatch(text)) text,
      ];
      expect(found, isEmpty, reason: 'jargon in: $found');
      // It stays until "Entendi".
      await tester.tapAt(const Offset(5, 5));
      await tester.pump(const Duration(seconds: 30));
      expect(find.byKey(const ValueKey('wiring-dialog')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('wiring-ok')));
      await _slide(tester);
      expect(find.byKey(const ValueKey('wiring-dialog')), findsNothing);
      expect(tester.takeException(), isNull);
      await disposeScreen(tester);
    });

    testWidgets('another model that the server checks anyway says nothing '
        'extra', (tester) async {
      // A name with the code of a model the server knows is linked by it to
      // its technical record (PanelController::saveBatteryConfig): the answer
      // has a check, and the calculations go on when it is valid.
      final api = await newBattery(tester);
      await _type(tester, 'battery-field-model', 'FLA48100-A');
      api.topologyAnswer = {'status': 'valid', 'errors': [], 'warnings': []};
      await _save(tester);
      expect(api.batterySaves.single.body['equipment_catalog_id'], isNull);
      expect(find.byKey(const ValueKey('wiring-dialog')), findsNothing);
      expect(find.text('Bateria salva.'), findsOneWidget);
      await disposeScreen(tester);
    });

    testWidgets('a model of the list the server could not check says so', (
      tester,
    ) async {
      // The inverter has no technical record to check the battery against.
      final api = await _open(tester, _pair());
      api.topologyAnswer = null;
      await _openSheet(tester, 2, 'battery');
      await tester.tap(find.byKey(const ValueKey('battery-model-7')));
      await tester.pump();
      await _type(tester, 'battery-field-quantity', '2');
      await _save(tester);
      expect(find.byKey(const ValueKey('wiring-dialog')), findsOneWidget);
      expect(find.text('Bateria salva'), findsOneWidget);
      expect(
        find.text(
          'O cadastro técnico deste inversor ainda não está completo, e por '
          'isso o app ainda não calcula quanto tempo a bateria aguenta. Fale '
          'com o instalador.',
        ),
        findsOneWidget,
      );
      expect(_hasText(tester, 'não está na lista'), isFalse);
      final found = [
        for (final text in allTexts(tester))
          if (_jargon.hasMatch(text)) text,
      ];
      expect(found, isEmpty, reason: 'jargon in: $found');
      await disposeScreen(tester);
    });

    testWidgets('the wiring starts the common way and the parallel follows', (
      tester,
    ) async {
      final api = await _open(tester, _pair());
      await _openSheet(tester, 2, 'battery');
      await tester.tap(find.text('Para o instalador'));
      await tester.pump();
      // Nothing registered: 1 in series, the connection named for the
      // inverter, the parallel waits for how many batteries there are.
      expect(_typed(tester, 'battery-field-series_units'), '1');
      expect(_typed(tester, 'battery-field-parallel_units'), '');
      expect(_typed(tester, 'battery-field-bus_code'), 'banco-2');
      expect(
        find.text(
          'Já vem preenchido para baterias ligadas lado a lado. '
          'Mude só se o instalador pedir.',
        ),
        findsOneWidget,
      );
      await _type(tester, 'battery-field-quantity', '3');
      expect(_typed(tester, 'battery-field-parallel_units'), '3');
      await _type(tester, 'battery-field-quantity', '4');
      expect(_typed(tester, 'battery-field-parallel_units'), '4');
      // Set by hand, it is the person's: it no longer follows.
      await _type(tester, 'battery-field-series_units', '2');
      await _type(tester, 'battery-field-parallel_units', '2');
      await _type(tester, 'battery-field-quantity', '6');
      expect(_typed(tester, 'battery-field-parallel_units'), '2');
      expect(api.batterySaves, isEmpty);
      await disposeScreen(tester);
    });

    testWidgets('a wiring that does not add up is not sent', (tester) async {
      final api = await newBattery(tester);
      await _type(tester, 'battery-field-quantity', '3');
      await tester.tap(find.text('Para o instalador'));
      await tester.pump();
      await _type(tester, 'battery-field-series_units', '1');
      await _type(tester, 'battery-field-parallel_units', '2');
      expect(_canSave(tester), isTrue);
      await _save(tester);
      // Nothing left, the block is open, and it says why in plain words.
      expect(api.batterySaves, isEmpty);
      expect(api.count('battery'), 0);
      expect(_saveButton, findsOneWidget);
      expect(
        find.text(
          'Você informou 3 baterias, mas a ligação soma 2 '
          '(1 em série × 2 em paralelo).',
        ),
        findsOneWidget,
      );
      expect(
        find.text('Confira com a quantidade de baterias.'),
        findsNWidgets(2),
      );
      // Mending it takes the marks away and the save goes.
      await _type(tester, 'battery-field-parallel_units', '3');
      expect(find.text('Confira com a quantidade de baterias.'), findsNothing);
      expect(find.byKey(const ValueKey('registration-banner')), findsNothing);
      await _save(tester);
      expect(api.batterySaves.single.body['series_units'], 1);
      expect(api.batterySaves.single.body['parallel_units'], 3);
      await disposeScreen(tester);
    });

    testWidgets('the marks of a wiring that did not add up go when it does', (
      tester,
    ) async {
      // 2 in series and 2 side by side for 4 batteries.
      final inverter = systemInverter();
      final config = inverter['battery_config'] as Map<String, dynamic>;
      config['quantity'] = 4;
      config['installation'] = {
        'bank_code': 'A',
        'series_units': 2,
        'parallel_units': 2,
        'bus_code': 'A-DC',
      };
      final api = await _open(tester, _dash([inverter]));
      await _openSheet(tester, 1, 'battery');
      await _type(tester, 'battery-field-quantity', '6');
      await _save(tester);
      const mark = 'Confira com a quantidade de baterias.';
      expect(api.batterySaves, isEmpty);
      expect(find.text(mark), findsNWidgets(2));
      expect(
        find.text(
          'Você informou 6 baterias, mas a ligação soma 4 '
          '(2 em série × 2 em paralelo).',
        ),
        findsOneWidget,
      );
      // Half typed: nothing can be said yet, what is shown stays.
      await _type(tester, 'battery-field-quantity', '');
      expect(find.text(mark), findsNWidgets(2));
      expect(find.byKey(const ValueKey('registration-banner')), findsOneWidget);
      // Another number that does not add up: the sentence follows it.
      await _type(tester, 'battery-field-quantity', '5');
      expect(find.text(mark), findsNWidgets(2));
      expect(
        find.text(
          'Você informou 5 baterias, mas a ligação soma 4 '
          '(2 em série × 2 em paralelo).',
        ),
        findsOneWidget,
      );
      // It adds up again by the quantity: both marks and the sentence go.
      await _type(tester, 'battery-field-quantity', '4');
      expect(find.text(mark), findsNothing);
      expect(find.byKey(const ValueKey('registration-banner')), findsNothing);
      await _save(tester);
      expect(api.batterySaves.single.body['quantity'], 4);
      expect(api.batterySaves.single.body['series_units'], 2);
      expect(api.batterySaves.single.body['parallel_units'], 2);
      await disposeScreen(tester);
    });

    testWidgets('the marks go too when the series or the parallel mends it', (
      tester,
    ) async {
      final api = await newBattery(tester);
      await _type(tester, 'battery-field-quantity', '4');
      await tester.tap(find.text('Para o instalador'));
      await tester.pump();
      await _type(tester, 'battery-field-series_units', '3');
      await _type(tester, 'battery-field-parallel_units', '1');
      await _save(tester);
      const mark = 'Confira com a quantidade de baterias.';
      expect(find.text(mark), findsNWidgets(2));
      // Still wrong: the marks stay.
      await _type(tester, 'battery-field-series_units', '2');
      expect(find.text(mark), findsNWidgets(2));
      // Right: they go, with the sentence.
      await _type(tester, 'battery-field-parallel_units', '2');
      expect(find.text(mark), findsNothing);
      expect(find.byKey(const ValueKey('registration-banner')), findsNothing);
      await _save(tester);
      expect(api.batterySaves, hasLength(1));
      await disposeScreen(tester);
    });

    testWidgets('a wiring set by hand is not changed by the quantity', (
      tester,
    ) async {
      // 2 in series and 2 side by side for 4 batteries.
      final inverter = systemInverter();
      final config = inverter['battery_config'] as Map<String, dynamic>;
      config['quantity'] = 4;
      config['installation'] = {
        'bank_code': 'A',
        'series_units': 2,
        'parallel_units': 2,
        'bus_code': 'A-DC',
      };
      final api = await _open(tester, _dash([inverter]));
      await _openSheet(tester, 1, 'battery');
      await tester.tap(find.text('Para o instalador'));
      await tester.pump();
      expect(
        find.text(
          'Já vem preenchido com a ligação cadastrada. '
          'Mude só se o instalador pedir.',
        ),
        findsOneWidget,
      );
      await _type(tester, 'battery-field-quantity', '6');
      expect(_typed(tester, 'battery-field-series_units'), '2');
      expect(_typed(tester, 'battery-field-parallel_units'), '2');
      await _save(tester);
      expect(api.batterySaves, isEmpty);
      expect(
        find.text(
          'Você informou 6 baterias, mas a ligação soma 4 '
          '(2 em série × 2 em paralelo).',
        ),
        findsOneWidget,
      );
      await disposeScreen(tester);
    });

    testWidgets('registered with no wiring: filled in, and Save is on', (
      tester,
    ) async {
      // The state the server proved: a battery saved with no series, no
      // parallel and no bus, which suspends the autonomy calculations.
      final inverter = systemInverter();
      final config = inverter['battery_config'] as Map<String, dynamic>;
      config['installation'] = {
        'bank_code': 'A',
        'series_units': null,
        'parallel_units': null,
        'bus_code': null,
      };
      final api = await _open(tester, _dash([inverter]));
      await _openSheet(tester, 1, 'battery');
      await tester.tap(find.text('Para o instalador'));
      await tester.pump();
      expect(_typed(tester, 'battery-field-series_units'), '1');
      expect(_typed(tester, 'battery-field-parallel_units'), '2');
      expect(_typed(tester, 'battery-field-bus_code'), 'banco-1');
      // Nothing was typed, and yet there is something to save: what is
      // filled in is not what the server has.
      expect(_canSave(tester), isTrue);
      await _save(tester);
      expect(api.batterySaves.single.body, containsPair('series_units', 1));
      expect(api.batterySaves.single.body, containsPair('parallel_units', 2));
      expect(api.batterySaves.single.body, containsPair('bus_code', 'banco-1'));
      expect(
        api.batterySaves.single.body,
        containsPair('estimated_dc_ac_efficiency', 0.9),
      );
      await disposeScreen(tester);
    });

    testWidgets(
      'series, parallel, the name and the efficiencies are required',
      (tester) async {
        final api = await newBattery(tester);
        await tester.tap(find.text('Para o instalador'));
        await tester.pump();
        expect(_canSave(tester), isTrue);
        for (final key in [
          'battery-field-series_units',
          'battery-field-parallel_units',
          'battery-field-bus_code',
          'battery-field-estimated_dc_ac_efficiency',
          'battery-field-estimated_ac_dc_efficiency',
        ]) {
          final before = _typed(tester, key);
          await _type(tester, key, '');
          expect(
            find.text('Preencha este campo.'),
            findsOneWidget,
            reason: key,
          );
          expect(_canSave(tester), isFalse, reason: key);
          await _type(tester, key, before);
          expect(find.text('Preencha este campo.'), findsNothing, reason: key);
          expect(_canSave(tester), isTrue, reason: key);
        }
        // Shut, the block says there is something to look at.
        await _type(tester, 'battery-field-estimated_dc_ac_efficiency', '');
        await tester.tap(find.text('Para o instalador'));
        await tester.pump();
        expect(
          find.text('Há campos para preencher ou corrigir aqui.'),
          findsOneWidget,
        );
        expect(api.batterySaves, isEmpty);
        await disposeScreen(tester);
      },
    );

    testWidgets('a model that is not a battery marks the list, in Portuguese', (
      tester,
    ) async {
      final api = await _open(tester, _pair());
      await _openSheet(tester, 2, 'battery');
      await tester.tap(find.byKey(const ValueKey('battery-model-7')));
      await _type(tester, 'battery-field-quantity', '2');
      api.registrationError = httpError(
        422,
        body: {
          'message': 'Selecione um modelo cadastrado na categoria de baterias.',
        },
      );
      await _save(tester);
      expect(
        find.text('Escolha um modelo da lista ou marque "Outro modelo".'),
        findsOneWidget,
      );
      expect(_hasText(tester, 'Selecione um modelo'), isFalse);
      // Choosing again takes the mark away.
      await tester.tap(find.byKey(const ValueKey('battery-model-other')));
      await tester.pump();
      expect(find.byKey(const ValueKey('battery-catalog-error')), findsNothing);
      await disposeScreen(tester);
    });

    testWidgets('a refused field of the installer block opens the block', (
      tester,
    ) async {
      final api = await _open(tester, _pair());
      await _openSheet(tester, 2, 'battery');
      await _type(tester, 'battery-field-model', 'Lítio');
      await _type(tester, 'battery-field-quantity', '2');
      await _type(tester, 'battery-field-nominal_voltage', '51,2');
      await _type(tester, 'battery-field-capacity_ah', '100');
      expect(find.text('Baterias ligadas em série'), findsNothing);
      api.registrationError = httpError(
        422,
        body: {
          'message': 'The series units field must not be greater than 16.',
          'errors': {
            'series_units': [
              'The series units field must not be greater than 16.',
            ],
          },
        },
      );
      await _save(tester);
      expect(find.text('Baterias ligadas em série'), findsOneWidget);
      expect(find.text('Informe um número inteiro de 1 a 16.'), findsOneWidget);
      await disposeScreen(tester);
    });
  });

  group('the name and model sheet', () {
    testWidgets('starts from what is there, and saves both', (tester) async {
      final api = await _open(tester, _pair());
      api.onRegistrationSaved = () {
        final inverter = systemInverter(nickname: 'Casa da praia');
        api.dashboardData = _dash([inverter, systemInverter(id: 2)]);
      };
      await _openSheet(tester, 1, 'identity');
      expect(_typed(tester, 'identity-nickname'), 'Casa 127 V');
      expect(_typed(tester, 'identity-model'), 'FELICITY IVEM5048-LV');
      expect(
        _summary(tester),
        'Vai aparecer como: Casa 127 V | FELICITY IVEM5048-LV',
      );
      expect(_canSave(tester), isFalse);
      await _type(tester, 'identity-nickname', 'Casa da praia');
      expect(_summary(tester), startsWith('Vai aparecer como: Casa da praia'));
      await _save(tester);
      expect(api.identitySaves.single, (
        plant: 1,
        inverter: 1,
        nickname: 'Casa da praia',
        model: 'FELICITY IVEM5048-LV',
      ));
      expect(find.text('Nome e modelo salvos.'), findsOneWidget);
      // The card was read again: the new name is in it.
      expect(api.count('dashboard'), 2);
      expect(find.text('Casa da praia'), findsOneWidget);
      await disposeScreen(tester);
    });

    testWidgets('an empty field goes as empty, never left out', (tester) async {
      final api = await _open(tester, _pair());
      await _openSheet(tester, 1, 'identity');
      await _type(tester, 'identity-nickname', '');
      expect(_summary(tester), startsWith('Vai aparecer como: Inversor 1'));
      await _save(tester);
      expect(api.identitySaves.single.nickname, '');
      expect(api.identitySaves.single.model, 'FELICITY IVEM5048-LV');
      await disposeScreen(tester);
    });

    testWidgets('an inverter with no model: both are asked for', (
      tester,
    ) async {
      final api = await _open(tester, _pair());
      await _openSheet(tester, 2, 'identity');
      expect(_typed(tester, 'identity-nickname'), '');
      expect(_typed(tester, 'identity-model'), '');
      expect(find.text('Modelo não informado.'), findsOneWidget);
      await _type(tester, 'identity-model', ' Felicity IVEM5048-LV ');
      await _save(tester);
      expect(api.identitySaves.single, (
        plant: 1,
        inverter: 2,
        nickname: '',
        model: 'Felicity IVEM5048-LV',
      ));
      await disposeScreen(tester);
    });

    testWidgets('the limits are 80 and 100 letters', (tester) async {
      await _open(tester, _pair());
      await _openSheet(tester, 1, 'identity');
      await _type(tester, 'identity-nickname', 'a' * 81);
      expect(find.text('Use no máximo 80 letras.'), findsOneWidget);
      expect(_canSave(tester), isFalse);
      await _type(tester, 'identity-nickname', 'a' * 80);
      await _type(tester, 'identity-model', 'b' * 101);
      expect(find.text('Use no máximo 100 letras.'), findsOneWidget);
      expect(_canSave(tester), isFalse);
      await _type(tester, 'identity-model', 'b' * 100);
      expect(_canSave(tester), isTrue);
      await disposeScreen(tester);
    });

    testWidgets('a long name is never cut', (tester) async {
      final inverter = systemInverter(
        nickname: 'Casa da praia de cima, ao lado do portão, bloco B',
      );
      await _open(tester, _dash([inverter]), width: 360);
      await _openSheet(tester, 1, 'identity');
      final shown = tester
          .widgetList<Text>(find.byType(Text))
          .where(
            (text) =>
                text.data ==
                'Casa da praia de cima, ao lado do portão, bloco B',
          );
      // The name in the card and in the head of the sheet.
      expect(shown.length, greaterThanOrEqualTo(2));
      for (final name in shown) {
        expect(name.maxLines, isNull);
        expect(name.overflow, isNull);
      }
      expect(tester.takeException(), isNull);
      await disposeScreen(tester);
    });
  });

  group('when the save does not go through', () {
    Future<FakeSystemApi> openIdentity(WidgetTester tester) async {
      final api = await _open(tester, _pair());
      await _openSheet(tester, 1, 'identity');
      await _type(tester, 'identity-nickname', 'Casa da praia');
      return api;
    }

    final cases = <String, (Object, String)>{
      '403': (
        httpError(403, body: {'code': 'insufficient_scope'}),
        'Saia e entre de novo no app para liberar a edição.',
      ),
      '404': (httpError(404), 'Este equipamento não está mais nesta planta.'),
      '429': (httpError(429), 'Muitas alterações seguidas. Espere um minuto.'),
      '423': (
        httpError(423, body: {'code': 'password_change_required'}),
        'Troque sua senha no painel do site antes de alterar o cadastro.',
      ),
      '401': (
        httpError(401),
        'Sua sessão terminou. Saia e entre de novo no app.',
      ),
    };
    cases.forEach((status, spec) {
      final (error, sentence) = spec;
      testWidgets('$status says so and keeps the sheet and the text', (
        tester,
      ) async {
        final api = await openIdentity(tester);
        api.registrationError = error;
        await _save(tester);
        expect(find.text(sentence), findsOneWidget);
        expect(find.byKey(const ValueKey('registration-retry')), findsNothing);
        expect(_saveButton, findsOneWidget);
        expect(_typed(tester, 'identity-nickname'), 'Casa da praia');
        expect(api.identitySaves, isEmpty);
        expect(api.count('dashboard'), 1);
        expect(find.text('Nome e modelo salvos.'), findsNothing);
        await disposeScreen(tester);
      });
    });

    testWidgets('no connection: the text stays and "Tentar de novo" sends it', (
      tester,
    ) async {
      final api = await openIdentity(tester);
      api.registrationError = DioException(
        requestOptions: RequestOptions(path: '/x'),
        type: DioExceptionType.connectionError,
      );
      await _save(tester);
      expect(
        find.text(
          'Sem conexão com o servidor agora. O que você digitou foi mantido.',
        ),
        findsOneWidget,
      );
      expect(_typed(tester, 'identity-nickname'), 'Casa da praia');
      expect(api.identitySaves, isEmpty);
      expect(find.text('Tentar de novo'), findsOneWidget);

      api.registrationError = null;
      await tester.tap(find.byKey(const ValueKey('registration-retry')));
      await settleSystem(tester);
      await tester.pump(const Duration(milliseconds: 500));
      expect(api.identitySaves.single.nickname, 'Casa da praia');
      expect(_saveButton, findsNothing);
      expect(find.text('Nome e modelo salvos.'), findsOneWidget);
      await disposeScreen(tester);
    });

    testWidgets('a server error offers the same retry', (tester) async {
      final api = await openIdentity(tester);
      api.registrationError = httpError(503);
      await _save(tester);
      expect(
        find.text(
          'O servidor não conseguiu salvar agora. O que você digitou foi mantido.',
        ),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('registration-retry')), findsOneWidget);
      // Saving again from the button works too.
      api.registrationError = null;
      await _save(tester);
      expect(api.identitySaves, hasLength(1));
      await disposeScreen(tester);
    });

    testWidgets(
      'while it is sent the button says so and cannot be pressed twice',
      (tester) async {
        final api = await openIdentity(tester);
        api.registrationGate = later<void>();
        await tester.tap(_saveButton);
        await tester.pump();
        expect(find.text('Salvando…'), findsOneWidget);
        expect(_canSave(tester), isFalse);
        await tester.tap(_saveButton, warnIfMissed: false);
        await tester.pump();
        api.registrationGate!.complete();
        await settleSystem(tester);
        await tester.pump(const Duration(milliseconds: 500));
        expect(api.identitySaves, hasLength(1));
        expect(_saveButton, findsNothing);
        await disposeScreen(tester);
      },
    );

    testWidgets('a panels save that fails keeps every group as typed', (
      tester,
    ) async {
      final api = await _open(tester, _pair());
      await _openSheet(tester, 2, 'panels');
      await _type(tester, 'pv-field-0-name', 'Telhado');
      await _type(tester, 'pv-field-0-strings', '2');
      await _type(tester, 'pv-field-0-modules_per_string', '4');
      await _type(tester, 'pv-field-0-module_wp', '550');
      await _type(tester, 'pv-field-0-peak_sun_hours', '4,5');
      api.registrationError = httpError(500);
      await _save(tester);
      expect(find.byKey(const ValueKey('registration-retry')), findsOneWidget);
      expect(_typed(tester, 'pv-field-0-name'), 'Telhado');
      expect(_typed(tester, 'pv-field-0-module_wp'), '550');
      expect(api.panelSaves, isEmpty);
      await disposeScreen(tester);
    });
  });

  group('the look of the sheets', () {
    testWidgets('the words of a lay person, in every form', (tester) async {
      await _open(tester, _pair());
      await _openSheet(tester, 1, 'panels');
      await tester.tap(find.byKey(const ValueKey('pv-edit-0')));
      await tester.pump();
      var found = [
        for (final text in allTexts(tester))
          if (_jargon.hasMatch(text)) text,
      ];
      expect(found, isEmpty, reason: 'jargon in: $found');
      expect(find.text('Direção para onde as placas apontam'), findsOneWidget);
      expect(find.text('Placas por fileira'), findsOneWidget);
      expect(find.text('Potência de cada placa (W)'), findsOneWidget);
      expect(find.text('Horas de sol por dia'), findsOneWidget);
      Navigator.of(tester.element(_saveButton)).pop();
      await _slide(tester);

      await _openSheet(tester, 1, 'battery');
      await tester.tap(find.text('Para o instalador'));
      await tester.pump();
      found = [
        for (final text in allTexts(tester))
          if (_jargon.hasMatch(text)) text,
      ];
      expect(found, isEmpty, reason: 'jargon in: $found');
      Navigator.of(tester.element(_saveButton)).pop();
      await _slide(tester);

      await _openSheet(tester, 1, 'identity');
      found = [
        for (final text in allTexts(tester))
          if (_jargon.hasMatch(text)) text,
      ];
      expect(found, isEmpty, reason: 'jargon in: $found');
      await disposeScreen(tester);
    });

    for (final dark in [false, true]) {
      for (final width in [360.0, 390.0]) {
        testWidgets('no overflow: ${dark ? 'dark' : 'light'}, $width px', (
          tester,
        ) async {
          await _open(tester, _pair(), width: width, dark: dark);
          for (final (id, kind) in [
            (1, 'panels'),
            (2, 'panels'),
            (1, 'battery'),
            (2, 'battery'),
            (1, 'identity'),
          ]) {
            await _openSheet(tester, id, kind);
            if (kind == 'panels' && id == 1) {
              await tester.tap(find.byKey(const ValueKey('pv-edit-0')));
              await tester.pump();
            }
            if (kind == 'battery') {
              await tester.tap(find.text('Para o instalador'));
              await tester.pump();
            }
            expect(tester.takeException(), isNull, reason: '$kind of $id');
            Navigator.of(tester.element(_saveButton)).pop();
            await _slide(tester);
          }
          await disposeScreen(tester);
        });
      }
    }

    testWidgets('the keyboard lifts the Save button, it never covers it', (
      tester,
    ) async {
      await _open(tester, _pair());
      await _openSheet(tester, 1, 'identity');
      tester.view.physicalSize = const Size(390 * 2, 800 * 2);
      await tester.pump();
      final before = tester.getBottomLeft(_saveButton).dy;
      tester.view.viewInsets = const FakeViewPadding(bottom: 600);
      addTearDown(tester.view.resetViewInsets);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final after = tester.getBottomLeft(_saveButton).dy;
      expect(after, lessThan(before));
      // 300 logical pixels of keyboard (600 physical).
      expect(after, lessThanOrEqualTo(800 - 300));
      // What scrolls ends above Save, so no field is under the button or
      // under the keyboard: it scrolls inside the room that is left.
      final list = find.descendant(
        of: find.byType(RegistrationFrame),
        matching: find.byType(ListView),
      );
      expect(
        tester.getBottomLeft(list).dy,
        lessThanOrEqualTo(tester.getTopLeft(_saveButton).dy),
      );
      expect(tester.takeException(), isNull);
      await disposeScreen(tester);
    });

    testWidgets('the sheet of the panels takes the whole height and scrolls', (
      tester,
    ) async {
      final inverter = systemInverter();
      inverter['pv_arrays'] = [for (var i = 1; i <= 12; i++) _group(i)];
      await _open(tester, _dash([inverter]));
      await _openSheet(tester, 1, 'panels');
      tester.view.physicalSize = const Size(390 * 2, 700 * 2);
      await tester.pump();
      expect(find.byType(Scrollable), findsWidgets);
      expect(_saveButton, findsOneWidget);
      // Save is always in view, at the bottom of the screen.
      expect(tester.getBottomLeft(_saveButton).dy, lessThanOrEqualTo(700));
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('pv-group-0'))).dy,
        lessThan(400),
      );
      const last = 'Você chegou ao limite de 12 grupos de placas.';
      expect(find.text(last), findsNothing);
      await tester.drag(
        find.byKey(const ValueKey('pv-group-0')),
        const Offset(0, -3000),
      );
      await tester.pump();
      expect(find.text(last), findsOneWidget);
      expect(_saveButton, findsOneWidget);
      await disposeScreen(tester);
    });
  });

  group('closing with something typed', () {
    Future<void> change(WidgetTester tester, String sheet) async {
      switch (sheet) {
        case 'panels':
          await _type(tester, 'pv-field-0-name', 'Telhado');
        case 'battery':
          await _type(tester, 'battery-field-quantity', '2');
        default:
          await _type(tester, 'identity-nickname', 'Casa da praia');
      }
    }

    // [id] has nothing registered for panels and battery; 1 has a name.
    const sheets = {'panels': 2, 'battery': 2, 'identity': 1};

    for (final entry in sheets.entries) {
      final (kind, id) = (entry.key, entry.value);

      testWidgets('$kind: nothing typed, it closes at once', (tester) async {
        final api = await _open(tester, _pair());
        await _openSheet(tester, id, kind);
        await tester.tap(find.byKey(const ValueKey('registration-close')));
        await _slide(tester);
        expect(_saveButton, findsNothing);
        expect(find.text('Descartar alterações?'), findsNothing);
        expect(api.calls.where((c) => c.startsWith(kind)), isEmpty);
        await disposeScreen(tester);
      });

      testWidgets('$kind: something typed, the close button asks first', (
        tester,
      ) async {
        final api = await _open(tester, _pair());
        await _openSheet(tester, id, kind);
        await change(tester, kind);
        await tester.tap(find.byKey(const ValueKey('registration-close')));
        await _slide(tester);
        expect(find.text('Descartar alterações?'), findsOneWidget);
        expect(
          find.text('O que você digitou ainda não foi salvo.'),
          findsOneWidget,
        );
        // "Continuar editando" keeps the sheet and what was typed.
        await tester.tap(find.byKey(const ValueKey('discard-keep')));
        await _slide(tester);
        expect(_saveButton, findsOneWidget);
        expect(find.text('Descartar alterações?'), findsNothing);
        // "Descartar" lets go of it, and nothing is saved.
        await tester.tap(find.byKey(const ValueKey('registration-close')));
        await _slide(tester);
        await tester.tap(find.byKey(const ValueKey('discard-confirm')));
        await _slide(tester);
        expect(_saveButton, findsNothing);
        expect(api.calls.where((c) => c.startsWith(kind)), isEmpty);
        expect(find.text('Descartar alterações?'), findsNothing);
        await disposeScreen(tester);
      });

      testWidgets('$kind: back asks too, and after "Descartar" the sheet '
          'opens again as it was', (tester) async {
        await _open(tester, _pair());
        await _openSheet(tester, id, kind);
        await change(tester, kind);
        await tester.binding.handlePopRoute();
        await _slide(tester);
        expect(find.text('Descartar alterações?'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('discard-confirm')));
        await _slide(tester);
        expect(_saveButton, findsNothing);
        // Opened again, what was typed is gone.
        await _openSheet(tester, id, kind);
        expect(_canSave(tester), isFalse);
        await tester.binding.handlePopRoute();
        await _slide(tester);
        expect(find.text('Descartar alterações?'), findsNothing);
        expect(_saveButton, findsNothing);
        await disposeScreen(tester);
      });

      testWidgets('$kind: a pull down on the top asks like the button', (
        tester,
      ) async {
        await _open(tester, _pair());
        await _openSheet(tester, id, kind);
        await change(tester, kind);
        await tester.fling(
          find.byKey(const ValueKey('registration-close')),
          const Offset(0, 250),
          1500,
        );
        await _slide(tester);
        expect(find.text('Descartar alterações?'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('discard-keep')));
        await _slide(tester);
        expect(_saveButton, findsOneWidget);
        await disposeScreen(tester);
      });
    }

    testWidgets(
      'a tap outside asks too (the sheet is short enough to see it)',
      (tester) async {
        await _open(tester, _pair());
        await _openSheet(tester, 1, 'identity');
        await change(tester, 'identity');
        tester.view.physicalSize = const Size(390 * 2, 844 * 2);
        await tester.pump();
        await tester.tapAt(const Offset(195, 20));
        await _slide(tester);
        expect(find.text('Descartar alterações?'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('discard-confirm')));
        await _slide(tester);
        expect(_saveButton, findsNothing);
        await disposeScreen(tester);
      },
    );

    testWidgets('while it is saving, back does nothing', (tester) async {
      final api = await _open(tester, _pair());
      await _openSheet(tester, 1, 'identity');
      await change(tester, 'identity');
      api.registrationGate = later<void>();
      await tester.tap(_saveButton);
      await tester.pump();
      await tester.binding.handlePopRoute();
      await _slide(tester);
      expect(find.text('Descartar alterações?'), findsNothing);
      expect(_saveButton, findsOneWidget);
      api.registrationGate!.complete();
      await settleSystem(tester);
      await tester.pump(const Duration(milliseconds: 500));
      expect(api.identitySaves, hasLength(1));
      expect(_saveButton, findsNothing);
      await disposeScreen(tester);
    });

    testWidgets('after a save that failed, closing still asks', (tester) async {
      final api = await _open(tester, _pair());
      await _openSheet(tester, 1, 'identity');
      await change(tester, 'identity');
      api.registrationError = httpError(503);
      await _save(tester);
      await tester.tap(find.byKey(const ValueKey('registration-close')));
      await _slide(tester);
      expect(find.text('Descartar alterações?'), findsOneWidget);
      await disposeScreen(tester);
    });

    testWidgets('a saved sheet closes without asking', (tester) async {
      final api = await _open(tester, _pair());
      await _openSheet(tester, 1, 'identity');
      await change(tester, 'identity');
      await _save(tester);
      expect(api.identitySaves, hasLength(1));
      expect(find.text('Descartar alterações?'), findsNothing);
      expect(_saveButton, findsNothing);
      await disposeScreen(tester);
    });

    testWidgets('the words of the question are plain', (tester) async {
      await _open(tester, _pair());
      await _openSheet(tester, 1, 'identity');
      await change(tester, 'identity');
      await tester.tap(find.byKey(const ValueKey('registration-close')));
      await _slide(tester);
      expect(find.text('Continuar editando'), findsOneWidget);
      expect(find.text('Descartar'), findsOneWidget);
      final found = [
        for (final text in allTexts(tester))
          if (_jargon.hasMatch(text)) text,
      ];
      expect(found, isEmpty, reason: 'jargon in: $found');
      await disposeScreen(tester);
    });
  });

  group('with the keyboard up, on a small or sideways screen', () {
    // width, height and keyboard, in logical pixels.
    const rooms = <(double, double, double)>[
      (390, 640, 280),
      (360, 600, 270),
      (800, 360, 180),
    ];
    // sheet, card, and a field of the form that is not at the top.
    const forms = <(String, int, String)>[
      ('panels', 2, 'pv-field-0-module_wp'),
      ('battery', 2, 'battery-field-capacity_ah'),
      ('identity', 1, 'identity-model'),
    ];

    for (final (width, height, keyboard) in rooms) {
      for (final (kind, id, field) in forms) {
        for (final dark in [false, true]) {
          testWidgets('$kind in $width x $height, keyboard $keyboard'
              '${dark ? ', dark' : ''}: no overflow, the field in view', (
            tester,
          ) async {
            await _open(tester, _pair(), dark: dark);
            await _openSheet(tester, id, kind);
            tester.view.physicalSize = Size(width * 2, height * 2);
            await tester.pump();
            expect(tester.takeException(), isNull, reason: 'no keyboard');

            // Get to the field, put the cursor in it, then raise the keyboard.
            final scrollable = find
                .descendant(
                  of: find.byType(RegistrationFrame),
                  matching: find.byType(Scrollable),
                )
                .first;
            await tester.scrollUntilVisible(
              _input(field),
              80,
              scrollable: scrollable,
            );
            await tester.ensureVisible(_input(field));
            await tester.pump();
            await tester.tap(_input(field));
            await tester.pump();
            tester.view.viewInsets = FakeViewPadding(bottom: keyboard * 2);
            addTearDown(tester.view.resetViewInsets);
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 400));
            expect(
              tester.takeException(),
              isNull,
              reason: 'RenderFlex overflowed with the keyboard',
            );

            // What is typed in is above the keyboard and inside the screen.
            final rect = tester.getRect(_input(field));
            expect(rect.top, greaterThanOrEqualTo(0), reason: '$rect');
            expect(
              rect.bottom,
              lessThanOrEqualTo(height - keyboard + 0.5),
              reason: '$rect',
            );
            final editable = tester.widget<EditableText>(
              find.descendant(
                of: _input(field),
                matching: find.byType(EditableText),
              ),
            );
            expect(editable.focusNode.hasFocus, isTrue);
            // Typing still works, and the summary stays one line.
            await tester.enterText(_input(field), '5');
            await tester.pump();
            expect(tester.takeException(), isNull);
            await disposeScreen(tester);
          });
        }
      }
    }

    testWidgets(
      'the Save button stays in reach, fixed or at the end of the form',
      (tester) async {
        for (final (width, height, keyboard) in rooms) {
          await _open(tester, _pair());
          await _openSheet(tester, 1, 'identity');
          tester.view.physicalSize = Size(width * 2, height * 2);
          tester.view.viewInsets = FakeViewPadding(bottom: keyboard * 2);
          addTearDown(tester.view.resetViewInsets);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
          expect(tester.takeException(), isNull, reason: '$width x $height');
          final scrollable = find
              .descendant(
                of: find.byType(RegistrationFrame),
                matching: find.byType(Scrollable),
              )
              .first;
          await tester.scrollUntilVisible(
            _saveButton,
            80,
            scrollable: scrollable,
          );
          expect(
            tester.getBottomLeft(_saveButton).dy,
            lessThanOrEqualTo(height - keyboard + 0.5),
            reason: '$width x $height',
          );
          await disposeScreen(tester);
        }
      },
    );

    testWidgets('sideways with no keyboard, the three sheets still fit', (
      tester,
    ) async {
      for (final (kind, id, _) in forms) {
        await _open(tester, _pair());
        await _openSheet(tester, id, kind);
        tester.view.physicalSize = const Size(800 * 2, 360 * 2);
        await tester.pump();
        expect(tester.takeException(), isNull, reason: kind);
        // Close it for the next.
        Navigator.of(tester.element(_saveButton)).pop();
        await _slide(tester);
        await disposeScreen(tester);
      }
    });

    testWidgets('the summary shrinks to one line while the keyboard is up', (
      tester,
    ) async {
      await _open(tester, _pair());
      await _openSheet(tester, 1, 'battery');
      await _type(tester, 'battery-field-quantity', '2');
      expect(_summary(tester), contains('Dá para usar cerca de'));
      tester.view.viewInsets = const FakeViewPadding(bottom: 560);
      addTearDown(tester.view.resetViewInsets);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(_summary(tester), startsWith('2 baterias · cerca de 10 kWh'));
      expect(_summary(tester), isNot(contains('Dá para usar')));
      expect(find.byKey(const ValueKey('registration-reason')), findsNothing);
      await disposeScreen(tester);
    });
  });

  group('Detalhes points to Equipamentos', () {
    testWidgets('and says nothing about the site', (tester) async {
      await _open(tester, _pair());
      await tester.tap(find.text('Detalhes'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('abra a aba Equipamentos'), findsOneWidget);
      expect(find.textContaining('use o site'), findsNothing);
      await disposeScreen(tester);
    });
  });
}
