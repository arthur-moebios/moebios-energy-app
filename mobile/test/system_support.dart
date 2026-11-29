import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/core/app_state.dart';
import 'package:moebios_mobile/core/auth/auth_repository.dart';
import 'package:moebios_mobile/core/network/api_client.dart';
import 'package:moebios_mobile/core/providers.dart';
import 'package:moebios_mobile/core/theme/app_theme.dart';

import 'support.dart';

/// The "now" of the server in the system fixtures: a plain epoch second.
const systemServerTime = 1795747662.0;

/// What the server answered, plus every call the screen made, in order.
///
/// The screen of "Sistema" talks to five routes; this fake keeps what each was
/// asked so a test can say which call left and with what data.
class FakeSystemApi extends ApiClient {
  FakeSystemApi({
    required this.dashboardData,
    this.diagramData,
    Map<int, List<Map<String, dynamic>>>? commands,
  }) : commands = commands ?? {},
       super(AuthRepository());

  Map<String, dynamic> dashboardData;
  Map<String, dynamic>? diagramData;

  /// The setting commands of each inverter, newest first.
  final Map<int, List<Map<String, dynamic>>> commands;

  /// "dashboard 1", "diagram 1", "commands 1/2"...
  final calls = <String>[];

  /// Each `requestInverterSetting`: plant, inverter, key and value.
  final settingRequests =
      <({int plant, int inverter, String key, num value})>[];

  /// Each `saveElectricalDiagramDraft`: plant, topology and layout.
  final drafts = <({int plant, JsonMap topology, JsonMap layout})>[];

  /// Each save of the registration of "Equipamentos", with what was sent.
  final panelSaves =
      <({int plant, int inverter, List<Map<String, Object?>> arrays})>[];
  final batterySaves =
      <({int plant, int inverter, Map<String, Object?> body})>[];
  final identitySaves =
      <({int plant, int inverter, String nickname, String model})>[];

  /// What the battery save answers (the server's `topology_validation`).
  Map<String, dynamic>? topologyAnswer = {'status': 'valid', 'errors': []};

  /// Thrown by the next registration saves while it is set.
  Object? registrationError;

  /// A registration save waits for this to complete, when it is set.
  Completer<void>? registrationGate;

  /// Runs when a registration save went through (a test makes the server
  /// "keep" the data by changing [dashboardData] here).
  void Function()? onRegistrationSaved;

  Object? dashboardError;
  Object? settingError;
  Object? saveError;

  int count(String prefix) => calls.where((c) => c.startsWith(prefix)).length;

  @override
  Future<JsonMap> dashboard(int plantId) async {
    calls.add('dashboard $plantId');
    if (dashboardError != null) {
      throw dashboardError!;
    }
    return dashboardData;
  }

  @override
  Future<JsonMap> electricalDiagram(int plantId) async {
    calls.add('diagram $plantId');
    return diagramData ?? <String, dynamic>{'draft': null, 'versions': []};
  }

  @override
  Future<JsonMap> inverterSettingCommands(int plantId, int inverterId) async {
    calls.add('commands $plantId/$inverterId');
    return {'commands': commands[inverterId] ?? const []};
  }

  @override
  Future<JsonMap> requestInverterSetting(
    int plantId,
    int inverterId, {
    required String settingKey,
    required num value,
  }) async {
    calls.add('setting $plantId/$inverterId');
    if (settingError != null) {
      throw settingError!;
    }
    settingRequests.add((
      plant: plantId,
      inverter: inverterId,
      key: settingKey,
      value: value,
    ));
    return {'id': 99, 'status': 'pending'};
  }

  Future<void> _registrationTurn(String call) async {
    calls.add(call);
    await registrationGate?.future;
    if (registrationError != null) {
      throw registrationError!;
    }
  }

  @override
  Future<JsonMap> savePvArrays(
    int plantId,
    int inverterId,
    List<Map<String, Object?>> arrays,
  ) async {
    await _registrationTurn('panels $plantId/$inverterId');
    panelSaves.add((plant: plantId, inverter: inverterId, arrays: arrays));
    onRegistrationSaved?.call();
    return {'saved': true};
  }

  @override
  Future<JsonMap> saveBatteryConfig(
    int plantId,
    int inverterId,
    Map<String, Object?> body,
  ) async {
    await _registrationTurn('battery $plantId/$inverterId');
    batterySaves.add((plant: plantId, inverter: inverterId, body: body));
    onRegistrationSaved?.call();
    return {
      'battery_config': <String, dynamic>{},
      'topology_validation': topologyAnswer,
    };
  }

  @override
  Future<JsonMap> saveInverterIdentity(
    int plantId,
    int inverterId, {
    required String nickname,
    required String model,
  }) async {
    await _registrationTurn('identity $plantId/$inverterId');
    identitySaves.add((
      plant: plantId,
      inverter: inverterId,
      nickname: nickname,
      model: model,
    ));
    onRegistrationSaved?.call();
    return {'saved': true};
  }

  @override
  Future<JsonMap> saveElectricalDiagramDraft(
    int plantId,
    JsonMap topology,
    JsonMap layout,
  ) async {
    calls.add('save $plantId');
    if (saveError != null) {
      throw saveError!;
    }
    drafts.add((plant: plantId, topology: topology, layout: layout));
    return {'saved': true};
  }
}

DioException httpError(int status, {Object? body}) {
  final options = RequestOptions(path: '/x');
  return DioException(
    requestOptions: options,
    type: DioExceptionType.badResponse,
    response: Response<Object?>(
      requestOptions: options,
      statusCode: status,
      data: body,
    ),
  );
}

/// The screen with the fake server behind it.
Widget systemApp(
  FakeSystemApi api, {
  String role = 'admin',
  Widget? child,
  ThemeData? theme,
  List<Override> overrides = const [],
}) => ProviderScope(
  overrides: [
    apiClientProvider.overrideWithValue(api),
    selectedPlantProvider.overrideWith(() => FixedPlant(1)),
    bootstrapProvider.overrideWith(
      (ref) async => AppBootstrap(
        user: {'role': role},
        plants: const [],
        requiresPlantSelection: false,
      ),
    ),
    ...overrides,
  ],
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: theme ?? AppTheme.light(),
    home: Scaffold(body: child),
  ),
);

// ---------------------------------------------------------------- the data

/// A setting as the server sends it.
Map<String, dynamic> systemSetting({
  required String key,
  required String label,
  required num value,
  required String display,
  int? program,
  String group = 'Outros',
  String unit = '',
  num scale = 1,
  num? min,
  num? max,
  num? step,
  List<Map<String, dynamic>>? options,
  bool writable = true,
  bool verified = true,
  bool active = true,
  String? note,
}) => {
  'key': key,
  'label': label,
  'value': value,
  'unit': unit,
  'display': display,
  'register': '0x2100',
  'program': program,
  'group': group,
  'raw': scale == 1 ? value : (value / scale).round(),
  'scale': scale,
  'min': min,
  'max': max,
  'step': step,
  'options': options,
  'writable': writable,
  'verified': verified,
  'active': active,
  'applies_when': null,
  'note': note,
};

List<Map<String, dynamic>> _options(
  List<(int, String)> items, {
  int? inferred,
}) => [
  for (final (code, label) in items)
    {'code': code, 'label': label, 'inferred': code == inferred},
];

/// The settings of a hybrid inverter: a list, a number, a decimal, a switch, a
/// setting that is not writable, one that is off with the current priority and
/// one that is not confirmed.
List<Map<String, dynamic>> systemSettings() => [
  systemSetting(
    key: 'application_mode',
    label: 'Faixa de entrada da rede',
    value: 0,
    display: 'Ampla (APL)',
    program: 3,
    group: 'Saída e prioridades',
    options: _options([(0, 'Ampla (APL)'), (1, 'Restrita (UPS)')]),
    writable: false,
  ),
  systemSetting(
    key: 'output_priority',
    label: 'Prioridade de fornecimento',
    value: 2,
    display: 'FV > Bateria > Rede (SBU)',
    program: 4,
    group: 'Saída e prioridades',
    options: _options([
      (0, 'Rede > FV > Bateria (USB)'),
      (1, 'FV > Rede > Bateria (SUB)'),
      (2, 'FV > Bateria > Rede (SBU)'),
    ]),
  ),
  systemSetting(
    key: 'charging_priority',
    label: 'Fontes permitidas para carregar',
    value: 1,
    display: 'FV e rede (SNU)',
    program: 5,
    group: 'Carga da bateria',
    options: _options([
      (0, 'FV primeiro (CSO)'),
      (1, 'FV e rede (SNU)'),
      (2, 'Somente FV (OSO)'),
    ]),
  ),
  systemSetting(
    key: 'max_charge_current',
    label: 'Limite total de carga',
    value: 60,
    display: '60 A',
    unit: 'A',
    program: 6,
    group: 'Carga da bateria',
    min: 10,
    max: 100,
    step: 5,
  ),
  systemSetting(
    key: 'charge_voltage',
    label: 'Tensão de carga',
    value: 56.4,
    display: '56,4 V',
    unit: 'V',
    scale: 0.1,
    program: 9,
    group: 'Tensões da bateria',
    min: 48,
    max: 60,
    step: 0.1,
  ),
  systemSetting(
    key: 'return_to_grid_voltage',
    label: 'Voltar para a rede abaixo de',
    value: 48,
    display: '48,0 V',
    unit: 'V',
    scale: 0.1,
    program: 12,
    group: 'Tensões da bateria',
    min: 44,
    max: 54,
    step: 0.1,
    active: false,
    note: 'Só vale com a prioridade solar, depois bateria, depois rede.',
  ),
  systemSetting(
    key: 'buzzer',
    label: 'Aviso sonoro',
    value: 1,
    display: 'Ativado',
    program: 19,
    group: 'Outros',
    options: _options([(0, 'Desativado'), (1, 'Ativado')]),
  ),
  systemSetting(
    key: 'soc_cutoff_percent',
    label: 'Interromper descarga abaixo de (SOC)',
    value: 20,
    display: '20 %',
    unit: '%',
    program: 11,
    group: 'Limites por SOC (IVEM6048, bateria de lítio)',
    min: 0,
    max: 90,
    step: 5,
    verified: false,
  ),
];

/// A hybrid inverter as the dashboard sends it (anonymous values).
///
/// [timestamp] defaults to a reading made 4 seconds before the server clock.
Map<String, dynamic> systemInverter({
  int id = 1,
  String name = 'Inversor 1',
  String? nickname = 'Casa 127 V',
  String? model = 'FELICITY IVEM5048-LV',
  bool online = true,
  num? timestamp,
  bool battery = true,
  bool panels = true,
  String bank = 'A',
  num acPower = 731,
  num pvPower = 0,
  num loadPercent = 16,
  String direction = 'discharging',
  String? source = 'battery',
  num soc = 32,
  String socSource = 'verified_bms',
  bool socIsEstimate = false,
  bool settings = true,
  bool canWrite = true,
  bool writeEnabled = true,
  String topologyStatus = 'valid',
  List<Map<String, dynamic>>? settingValues,
  String workingMode = 'BATTERY',
}) => {
  'id': id,
  'name': name,
  'nickname': nickname ?? '',
  'model': model ?? '',
  'online': online,
  'plant_id': 1,
  'plant_name': 'Planta de teste',
  'battery_voltage': 51.9,
  'battery_current': direction == 'charging' ? 15 : -15,
  'battery_power': direction == 'charging' ? 778 : -778,
  'pv_voltage': 0,
  'pv_power': pvPower,
  'ac_output_voltage': 127,
  'ac_output_power': acPower,
  'load_percent': loadPercent,
  'grid_voltage': 0,
  'working_mode': workingMode,
  'charging_stage': 'NONE',
  'source': source,
  'timestamp': timestamp ?? systemServerTime - 4,
  'fault_code': 0,
  'flow': {
    'battery_connected': battery,
    'battery_direction': direction,
    'grid_available': false,
    'pv_available': false,
  },
  'battery_estimate': battery
      ? {
          'soc_percent': soc,
          'soc_source': socSource,
          'soc_is_estimate': socIsEstimate,
          'soc_candidate_percent': soc,
          'soc_candidate_verified': true,
          'nominal_kwh': 10.24,
          'usable_kwh': 9.73,
        }
      : null,
  'battery_config': battery
      ? {
          'model': 'FLA48100',
          'quantity': 2,
          'nominal_voltage': 51.2,
          'capacity_ah': 100.0,
          'usable_fraction': 0.95,
          'installation': {'bank_code': bank, 'quantity': 2},
          'maximum_continuous_discharge_w': 4000.0,
          'catalog': {
            'technical_specs': {
              'chemistry': {'value': 'LFP'},
              'operating_voltage_min_v': {'value': 44.8},
              'operating_voltage_max_v': {'value': 57.6},
              'peak_charge_discharge_power_w': {'value': 6000},
            },
          },
          'topology_validation': {
            'status': topologyStatus,
            'errors': topologyStatus == 'invalid'
                ? [
                    {
                      'message': 'A tensão das baterias fica fora da faixa do inversor.',
                    },
                  ]
                : [],
            'warnings': [],
          },
        }
      : null,
  'pv_arrays': panels
      ? [
          {
            'id': 10 + id,
            'name': 'Telhado principal',
            'strings': 2,
            'modules_per_string': 4,
            'module_wp': 460.0,
            'azimuth': 0,
            'tilt': 20,
            'peak_sun_hours': 4.5,
          },
        ]
      : <Map<String, dynamic>>[],
  'pv_estimate': {
    'installed_kwp': panels ? 3.68 : 0.0,
    'daily_generation_kwh': panels ? 13.2 : 0.0,
    'performance_factor': 0.8,
  },
  'settings_snapshot': settings
      ? {
          'available': true,
          'model': 'IVEM5048',
          'captured_at': systemServerTime - 60,
          'stale': false,
          'values': settingValues ?? systemSettings(),
        }
      : {'available': false, 'values': <Map<String, dynamic>>[]},
  'write_enabled': writeEnabled,
  'can_write': canWrite,
};

Map<String, dynamic> systemDashboard(
  List<Map<String, dynamic>> inverters, {
  List<Map<String, dynamic>> generation = const [],
  num serverTime = systemServerTime,
}) => {
  'inverters': inverters,
  'generation_devices': generation,
  'equipment_catalog': <Map<String, dynamic>>[],
  'server_time': serverTime,
};

/// An inverter that only feeds the grid (no battery, no settings).
Map<String, dynamic> systemGridDevice({
  int id = 7,
  String name = 'Inversor da rede',
  String manufacturer = 'Growatt',
  String model = 'MIN 8000TL-X(E)',
  String? capturedAt,
  String source = 'local_modbus',
  num daily = 18.6,
  num monthly = 342.4,
  num total = 38711.4,
}) => {
  'id': id,
  'name': name,
  'manufacturer': manufacturer,
  'model': model,
  'serial_number': 'SN-TESTE',
  'latest_energy': {
    'captured_at': capturedAt ?? '2026-11-26T02:26:00+00:00',
    'fetched_at': capturedAt ?? '2026-11-26T02:26:00+00:00',
    'daily_generation_kwh': daily,
    'monthly_generation_kwh': monthly,
    'monthly_generation_source_at': '2026-11-14T08:36:00+00:00',
    'total_generation_kwh': total,
    'ac_power_w': 0,
    'portal_status': null,
    'device_updated_at': null,
    'sample_source': source,
  },
};

Map<String, dynamic> _node(
  String id,
  String type,
  String label, [
  Map<String, dynamic> properties = const {},
]) => {
  'id': id,
  'type': type,
  'label': label,
  'catalog_id': null,
  'properties': properties,
};

Map<String, dynamic> _link(
  String id,
  String from,
  String to, [
  String type = 'dc_positive',
]) => {
  'id': id,
  'from': from,
  'to': to,
  'connection_type': type,
  'from_port_type': type,
  'to_port_type': type,
  'cable': <String, Object?>{},
};

/// The topology of the first inverter: solar, grid, a battery bank behind a
/// pair of copper bars and a two-pole breaker, and a board with two circuits.
/// The second inverter has a bank and a board with no circuits.
Map<String, dynamic> systemTopology() => {
  'nodes': [
    _node('grid-1', 'grid', 'Rede elétrica', {'inverter_id': 1}),
    _node('inv-1', 'inverter', 'Inversor 1', {'inverter_id': 1}),
    _node('pv-1', 'pv_array', 'Placas do telhado', {
      'inverter_id': 1,
      'power_w': 3680,
    }),
    _node('bank-1', 'battery_bank', '2 × FLA48100', {
      'inverter_id': 1,
      'bank_code': 'A',
      'bus_code': 'A-DC',
      'quantity': 2,
      'series_units': 1,
      'parallel_units': 2,
      'nominal_voltage_v': 51.2,
      'soc_percent': 32,
      'soc_source': 'verified_bms',
    }),
    _node('bp-1', 'busbar_positive', 'Barramento +', {
      'inverter_id': 1,
      'bank_code': 'A',
      'bus_code': 'A-DC',
      'material': 'Cobre',
    }),
    _node('bn-1', 'busbar_negative', 'Barramento −', {
      'inverter_id': 1,
      'bank_code': 'A',
      'bus_code': 'A-DC',
      'material': 'Cobre',
    }),
    _node('br-1', 'breaker', 'Disjuntor +', {
      'inverter_id': 1,
      'bank_code': 'A',
      'device_group': 'protecao-dc-A',
    }),
    _node('br-2', 'breaker', 'Disjuntor −', {
      'inverter_id': 1,
      'bank_code': 'A',
      'device_group': 'protecao-dc-A',
    }),
    _node('board-1', 'distribution_board', 'Quadro da casa', {
      'inverter_id': 1,
      'phase_count': 1,
    }),
    _node('circ-1', 'circuit', 'Iluminação', {
      'inverter_id': 1,
      'circuit_number': 'C01',
      'installed_power_w': 300,
      'average_current_a': 2.4,
      'breaker_rating_a': 10,
      'breaker_interrupting_capacity_ka': 0.75,
      'voltage_v': 127,
      'voltage_source': 'inverter_telemetry',
    }),
    _node('circ-2', 'circuit', 'Tomadas', {
      'inverter_id': 1,
      'circuit_number': 'C02',
      'installed_power_w': 1200,
    }),
    _node('grid-2', 'grid', 'Rede elétrica', {'inverter_id': 2}),
    _node('inv-2', 'inverter', 'Inversor 2', {'inverter_id': 2}),
    _node('bank-2', 'battery_bank', '2 × FLA48100', {
      'inverter_id': 2,
      'bank_code': 'B',
      'quantity': 2,
    }),
    _node('board-2', 'distribution_board', 'Quadro da oficina', {
      'inverter_id': 2,
      'phase_count': 1,
    }),
  ],
  'connections': [
    _link('l1', 'grid-1', 'inv-1', 'ac_phase'),
    _link('l2', 'pv-1', 'inv-1'),
    _link('l3', 'inv-1', 'bp-1'),
    _link('l4', 'inv-1', 'bn-1', 'dc_negative'),
    _link('l5', 'bp-1', 'br-1'),
    _link('l6', 'bn-1', 'br-2', 'dc_negative'),
    _link('l7', 'br-1', 'bank-1'),
    _link('l8', 'br-2', 'bank-1', 'dc_negative'),
    _link('l9', 'inv-1', 'board-1', 'ac_phase'),
    _link('l10', 'board-1', 'circ-1', 'ac_phase'),
    _link('l11', 'board-1', 'circ-2', 'ac_phase'),
    _link('l12', 'grid-2', 'inv-2', 'ac_phase'),
    _link('l13', 'bank-2', 'inv-2'),
    _link('l14', 'inv-2', 'board-2', 'ac_phase'),
  ],
};

Map<String, dynamic> systemDiagram({
  String status = 'valid',
  List<Map<String, dynamic>> errors = const [],
  List<Map<String, dynamic>> warnings = const [],
}) => {
  'draft': {
    'topology': systemTopology(),
    'layout': {'zoom': 1.0, 'positions': {}},
    'validation': {'status': status, 'errors': errors, 'warnings': warnings},
    'updated_at': '2026-11-20 10:00:00',
  },
  'versions': <Map<String, dynamic>>[],
};

/// A command as the server lists it.
Map<String, dynamic> systemCommand({
  required int id,
  required String key,
  required String status,
  String? error,
  String? completedAt,
}) => {
  'id': id,
  'setting_key': key,
  'status': status,
  'error': error,
  'completed_at': completedAt,
};

/// Makes the screen wide enough and tall enough to hold everything at once.
void useSystemPhone(
  WidgetTester tester, {
  double width = 390,
  double height = 4200,
}) {
  tester.view.physicalSize = Size(width * 2, height * 2);
  tester.view.devicePixelRatio = 2.0;
  addTearDown(tester.view.reset);
}

/// Opens the part of the screen where [name] lives, when the screen is split in
/// tabs (the first layout of the screen had everything on one page).
Future<void> openTab(WidgetTester tester, String name) async {
  final tab = find.text(name);
  if (tab.evaluate().isNotEmpty) {
    await tester.tap(tab.first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Lets the requests of the fake server answer.
Future<void> settleSystem(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Takes the screen down so no timer is left running.
Future<void> disposeScreen(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(milliseconds: 10));
}

/// Waits for [duration] a bit at a time (the screen polls with a timer).
Future<void> pumpFor(WidgetTester tester, Duration duration) async {
  final step = const Duration(milliseconds: 500);
  var left = duration;
  while (left > Duration.zero) {
    final slice = left < step ? left : step;
    await tester.pump(slice);
    left -= slice;
  }
}

/// What every text of the screen says, for the tests that read the words.
List<String> allTexts(WidgetTester tester) => [
  for (final widget in tester.widgetList<Text>(find.byType(Text)))
    if (widget.data != null)
      widget.data!
    else if (widget.textSpan != null)
      widget.textSpan!.toPlainText(),
];

/// Used by the tests that put a future behind a completer.
Completer<T> later<T>() => Completer<T>();
