import '../../shared/formatters.dart';
import '../generation/generation_freshness.dart';
import 'system_format.dart';

/// What the "Equipamentos" tab says about each inverter, worked out from the
/// dashboard answer and nothing else: no number here is made up. The words are
/// the website's ("8 placas", "de 460 W cada", "Na última leitura: ...").
///
/// A line may hold `**bold**` parts; the screen draws them in bold and a test
/// reads them as plain text with [plainText].

enum NodeKind { sun, inverter, battery, house, grid }

enum ChipKind { good, warn, bad, neutral }

enum ChipIcon { dot, check, warning }

/// Which way the energy goes through the battery now.
enum BatteryDirection { charging, discharging, idle, unknown }

/// "**3,68 kW** de placas" as plain text: "3,68 kW de placas".
String plainText(String marked) => marked.replaceAll('**', '');

class ChipFact {
  const ChipFact(this.text, this.kind, [this.icon]);

  final String text;
  final ChipKind kind;
  final ChipIcon? icon;
}

/// What the person has not registered yet.
class MissingFact {
  const MissingFact(this.title, this.text);

  final String title;
  final String text;
}

/// One step of "Placas → Inversor → Bateria → Casa".
class ChainNode {
  const ChainNode({
    required this.kind,
    required this.label,
    this.value,
    this.unit,
    this.modelValue = false,
    this.lines = const [],
    this.now = const [],
    this.meter,
    this.charge,
    this.alert,
    this.missing,
  });

  final NodeKind kind;

  /// "Placas", "Inversor", "Bateria", "Casa", "Rede elétrica".
  final String label;
  final String? value;

  /// The small unit after [value]: "kWh", "W".
  final String? unit;

  /// The value is a model name: smaller type.
  final bool modelValue;

  /// What goes under the value.
  final List<String> lines;

  /// The grey box with the reading: "Na última leitura: **0 W**".
  final List<String> now;

  /// Charge of the battery, 0 to 100, for the bar.
  final double? meter;

  /// "**87%** de carga · Carregando".
  final String? charge;
  final String? alert;
  final MissingFact? missing;
}

class EquipmentFacts {
  const EquipmentFacts({
    required this.id,
    required this.name,
    required this.model,
    required this.photo,
    required this.live,
    required this.chips,
    required this.chain,
    required this.direction,
    required this.hasBattery,
  });

  final int id;
  final String name;

  /// The model, or null when it was never registered.
  final String? model;
  final String? photo;
  final bool live;
  final List<ChipFact> chips;
  final List<ChainNode> chain;
  final BatteryDirection direction;
  final bool hasBattery;
}

/// "assets/inverters/..." for the models the app has a picture of.
String? inverterPhoto(String? model, [String? maker]) {
  final text = '${maker ?? ''} ${model ?? ''}'.toLowerCase();
  if (text.contains('growatt') || text.contains('min 8000')) {
    return 'assets/inverters/growatt-min-8000tl-x.png';
  }
  if (text.contains('felicity') || text.contains('ivem')) {
    return 'assets/inverters/felicity-ivem.png';
  }
  return null;
}

BatteryDirection batteryDirectionOf(Map<String, dynamic> inverter) {
  final flow = asJsonMap(inverter['flow']);
  final value =
      (flow['battery_direction'] ?? inverter['battery_power_direction'])
          ?.toString();
  return switch (value) {
    'charging' => BatteryDirection.charging,
    'discharging' => BatteryDirection.discharging,
    'idle' => BatteryDirection.idle,
    _ => BatteryDirection.unknown,
  };
}

String _w(Object? value) => formatValue(value, decimals: 0);

/// The facts of one inverter, as of [now] (the server clock).
EquipmentFacts inverterFacts(Map<String, dynamic> inverter, DateTime now) {
  final live = isLiveInverter(inverter, now);
  final id = int.tryParse('${inverter['id']}') ?? 0;
  final model = inverter['model']?.toString().trim() ?? '';
  final nowWord = live ? 'Agora' : 'Na última leitura';
  final arrays = asJsonMaps(inverter['pv_arrays']);
  final config = inverter['battery_config'] is Map
      ? asJsonMap(inverter['battery_config'])
      : null;
  final estimate = asJsonMap(inverter['battery_estimate']);
  final kwp = parseNumber(asJsonMap(inverter['pv_estimate'])['installed_kwp']);
  final direction = batteryDirectionOf(inverter);

  // Placas
  final ChainNode sun;
  if (arrays.isNotEmpty) {
    final panels = arrays.fold<double>(
      0,
      (sum, array) =>
          sum +
          (parseNumber(array['strings']) ?? 0) *
              (parseNumber(array['modules_per_string']) ?? 0),
    );
    final watts = <double>{
      for (final array in arrays)
        if (parseNumber(array['module_wp']) != null)
          parseNumber(array['module_wp'])!,
    };
    final name = arrays.first['name']?.toString().trim() ?? '';
    final pvPower = parseNumber(inverter['pv_power']);
    sun = ChainNode(
      kind: NodeKind.sun,
      label: 'Placas',
      value: panels > 0
          ? pluralText(panels, 'placa', 'placas')
          : pluralText(arrays.length, 'grupo', 'grupos'),
      lines: [
        if (arrays.length == 1 && name.isNotEmpty) name,
        if (arrays.length > 1)
          pluralText(arrays.length, 'grupo de placas', 'grupos de placas'),
        if (panels > 0 && watts.length == 1) 'de ${_w(watts.first)} W cada',
        if (kwp != null) '**${formatValue(kwp, decimals: 2)} kW** de placas',
      ],
      now: [if (pvPower != null) '$nowWord: **${_w(pvPower)} W**'],
    );
  } else {
    sun = const ChainNode(
      kind: NodeKind.sun,
      label: 'Placas',
      missing: MissingFact(
        'Falta cadastrar',
        'Cadastre as placas deste inversor para ver a previsão de sol.',
      ),
    );
  }

  // Inversor
  final sourceName = switch (inverter['source']) {
    'grid' => 'Rede elétrica',
    'battery' => 'Bateria',
    'solar' => 'Solar',
    _ => '',
  };
  final ChainNode inverterNode;
  if (model.isNotEmpty) {
    final load = parseNumber(inverter['load_percent']);
    inverterNode = ChainNode(
      kind: NodeKind.inverter,
      label: 'Inversor',
      value: model,
      modelValue: true,
      now: [
        if (load != null) '$nowWord: usando **${_w(load)}%** da capacidade',
        if (live && sourceName.isNotEmpty) 'Energia vinda de: **$sourceName**',
      ],
    );
  } else {
    inverterNode = const ChainNode(
      kind: NodeKind.inverter,
      label: 'Inversor',
      missing: MissingFact(
        'Falta informar o modelo',
        'Informe o modelo para saber exatamente qual equipamento é este.',
      ),
    );
  }

  // Bateria
  ChainNode? battery;
  var batteryIssue = false;
  if (config != null) {
    final quantity = parseNumber(config['quantity']);
    final units = quantity == null || quantity == 0 ? 2.0 : quantity;
    final capacity =
        (parseNumber(config['nominal_voltage']) ?? 0) *
        (parseNumber(config['capacity_ah']) ?? 0) *
        units /
        1000;
    final bank = asJsonMap(
      config['installation'],
    )['bank_code']?.toString().trim();
    final validation = asJsonMap(config['topology_validation']);
    final issues = [
      ...asJsonMaps(validation['errors']),
      ...asJsonMaps(validation['warnings']),
    ];
    batteryIssue = validation['status'] == 'invalid';
    final percent = parseNumber(estimate['soc_percent']);
    final hasCharge =
        (estimate['soc_source']?.toString().isNotEmpty ?? false) &&
        percent != null &&
        percent >= 0 &&
        percent <= 100;
    final isEstimate =
        estimate['soc_source'] == 'operator_estimate' ||
        estimate['soc_is_estimate'] == true;
    final directionText = switch (direction) {
      BatteryDirection.charging => 'Carregando',
      BatteryDirection.discharging => 'Descarregando',
      BatteryDirection.idle => 'Em espera',
      BatteryDirection.unknown => '',
    };
    final model = config['model']?.toString().trim() ?? '';
    final usable = parseNumber(estimate['usable_kwh']);
    final messages = issues
        .map((issue) => issue['message']?.toString() ?? '')
        .where((text) => text.isNotEmpty)
        .join(' ');
    battery = ChainNode(
      kind: NodeKind.battery,
      label: 'Bateria',
      value: formatValue(capacity, decimals: 2),
      unit: 'kWh',
      lines: [
        '${pluralText(units, 'bateria', 'baterias')}'
            '${model.isEmpty ? '' : ' $model'}'
            '${bank == null || bank.isEmpty ? '' : ' · Banco $bank'}',
        if (usable != null)
          '**${formatValue(usable, decimals: 2)} kWh** aproveitáveis',
      ],
      meter: hasCharge ? percent : null,
      charge: hasCharge
          ? '**${isEstimate ? '~' : ''}${_w(percent)}%** de carga'
                '${isEstimate ? ' (estimativa)' : ''}'
                '${directionText.isEmpty ? '' : ' · $directionText'}'
          : null,
      alert: batteryIssue
          ? '**Ligação das baterias com problema.** '
                '${messages.isEmpty ? 'Confira a ligação cadastrada.' : messages}'
          : null,
    );
  } else {
    battery = const ChainNode(
      kind: NodeKind.battery,
      label: 'Bateria',
      missing: MissingFact(
        'Falta cadastrar',
        'Cadastre a bateria deste inversor para ver quanto tempo ela segura a casa.',
      ),
    );
  }

  // Casa
  final consumption = parseNumber(inverter['ac_output_power']);
  final house = ChainNode(
    kind: NodeKind.house,
    label: 'Casa',
    value: consumption == null ? '—' : _w(consumption),
    unit: consumption == null ? null : 'W',
    lines: [
      if (consumption != null)
        'consumo da casa ${live ? 'agora' : 'na última leitura'}',
    ],
  );

  // Situação e cadastro
  final missing = [
    if (arrays.isEmpty) 'placas',
    if (config == null) 'bateria',
    if (model.isEmpty) 'modelo',
  ];
  final list = missing.length > 1
      ? '${missing.sublist(0, missing.length - 1).join(', ')} e ${missing.last}'
      : missing.isEmpty
      ? ''
      : missing.first;
  final reading = parseNumber(inverter['timestamp']);
  final status = live
      ? 'Atualizado agora'
      : reading != null && reading > 0
      ? 'Sem leitura desde ${sinceText(parseTimestamp(reading)!, now)}'
      : 'Ainda sem leitura';
  return EquipmentFacts(
    id: id,
    name: inverterDisplayName(inverter),
    model: model.isEmpty ? null : model,
    photo: inverterPhoto(model),
    live: live,
    direction: config == null ? BatteryDirection.unknown : direction,
    hasBattery: config != null,
    chips: [
      ChipFact(status, live ? ChipKind.good : ChipKind.warn, ChipIcon.dot),
      if (missing.isNotEmpty)
        ChipFact('Falta cadastrar: $list', ChipKind.warn, ChipIcon.warning)
      else if (batteryIssue)
        const ChipFact(
          'Revise a ligação das baterias',
          ChipKind.bad,
          ChipIcon.warning,
        )
      else
        const ChipFact('Tudo cadastrado', ChipKind.good, ChipIcon.check),
      if (inverter['working_mode'] == 'FAULT')
        const ChipFact(
          'O equipamento informou uma falha',
          ChipKind.bad,
          ChipIcon.warning,
        ),
    ],
    chain: [sun, inverterNode, battery, house],
  );
}

/// A line of numbers under the chain of an inverter that only feeds the grid.
class StatFact {
  const StatFact(this.label, this.value, [this.small]);

  final String label;
  final String value;
  final String? small;
}

/// An inverter that sends its energy to the grid, with no battery: its own
/// chain is "Placas → Inversor → Rede elétrica".
class GridDeviceFacts {
  const GridDeviceFacts({
    required this.name,
    required this.subtitle,
    required this.photo,
    required this.live,
    required this.status,
    required this.model,
    required this.stats,
    required this.note,
  });

  final String name;
  final String subtitle;
  final String? photo;
  final bool live;
  final String status;
  final String model;
  final List<StatFact> stats;
  final String? note;
}

GridDeviceFacts gridDeviceFacts(Map<String, dynamic> device, DateTime now) {
  final energy = asJsonMap(device['latest_energy']);
  final isLocal = energy['sample_source'] == 'local_modbus';
  final updated = isLocal
      ? energy['captured_at']
      : (energy['device_updated_at'] ?? energy['captured_at']);
  final at = updated == null ? null : parseTimestamp(updated);
  // The server decides live, night or stale (the same block the overview
  // shows); the phone's own count is only the reserve, and it is the very one
  // of the overview (150 s for a local sample, 15 min for one of the portal):
  // the state, the label of the numbers and the sentence agree.
  final server = GenerationFreshness.tryParse(device['freshness']);
  final freshness = server ?? GenerationFreshness.fallback(device, now: now);
  final live = freshness.isLive;
  final maker = device['manufacturer']?.toString().trim() ?? '';
  final model = device['model']?.toString().trim() ?? '';
  final name = device['name']?.toString().trim() ?? '';
  final label = server?.lastReadingLabel;
  final status = server != null
      ? switch (server.state) {
          GenerationState.live => 'Atualizado agora',
          GenerationState.night =>
            label == null ? 'Noite' : 'Noite · última leitura $label',
          GenerationState.stale =>
            label == null ? 'Sem leituras' : 'Sem leitura desde $label',
        }
      : at == null
      ? 'Sem data da última leitura'
      : live
      ? 'Atualizado agora'
      : 'Sem leitura desde ${sinceText(at, now)}';
  // What the numbers are: today, or "na última leitura (26/11)".
  final scope = freshness.valuesLabel;
  return GridDeviceFacts(
    name: name.isEmpty ? 'Inversor' : name,
    subtitle: [maker, model].where((text) => text.isNotEmpty).join(' · '),
    photo: inverterPhoto(model, maker),
    live: live,
    status: status,
    model: model.isEmpty ? 'Inversor' : model,
    stats: [
      StatFact(
        live || scope == null ? 'Hoje' : 'Gerado $scope',
        formatValue(
          energy['daily_generation_kwh'],
          decimals: 1,
          suffix: ' kWh',
        ),
      ),
      StatFact(
        'Total gerado',
        formatValue(
          energy['total_generation_kwh'],
          decimals: 1,
          suffix: ' kWh',
        ),
        live || scope == null ? null : scope,
      ),
    ],
    note: isLocal && at != null
        ? 'Leitura feita direto no equipamento ${server?.lastReadingLabel ?? sinceText(at, now)}.'
        : null,
  );
}

/// The sentence under the tabs: "0 de 2 equipamentos conectados." (and what
/// needs attention). Empty when only grid inverters exist.
String systemHealthText(
  List<Map<String, dynamic>> inverters,
  bool hasGridDevices,
  DateTime now,
) {
  if (inverters.isEmpty) {
    return hasGridDevices
        ? ''
        : 'Nenhum equipamento vinculado à sua instalação.';
  }
  final fresh = inverters.where((i) => isLiveInverter(i, now)).toList();
  final buffer = StringBuffer(
    fresh.length == inverters.length
        ? 'Todos os equipamentos estão conectados.'
        : '${fresh.length} de ${inverters.length} equipamentos conectados.',
  );
  final faults = fresh.where((i) => i['working_mode'] == 'FAULT');
  if (faults.isNotEmpty) {
    buffer.write(
      ' Atenção: ${faults.map(inverterDisplayName).join(', ')} informou uma falha.',
    );
  }
  final high = fresh.where((i) => (parseNumber(i['load_percent']) ?? 0) >= 85);
  if (high.isNotEmpty) {
    buffer.write(
      ' Consumo alto em: ${high.map(inverterDisplayName).join(', ')}.',
    );
  }
  return buffer.toString();
}
