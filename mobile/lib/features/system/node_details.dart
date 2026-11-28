import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../shared/app_widgets.dart';
import '../../shared/formatters.dart';
import 'diagram_map.dart';
import 'system_format.dart';

Future<void> showNodeDetails(
  BuildContext context,
  Map<String, dynamic> node,
) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  builder: (context) {
    final properties = asJsonMap(node['properties']);
    final label = node['label']?.toString() ?? 'Equipamento';
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 8, 22, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                StatusBadge(
                  label: humanNodeType(node['type']?.toString()),
                  color: AppTheme.green,
                ),
                if (properties['bank_code'] != null)
                  StatusBadge(
                    label: 'Banco ${properties['bank_code']}',
                    color: AppTheme.purple,
                  ),
                if (properties['series_units'] != null &&
                    properties['parallel_units'] != null)
                  StatusBadge(
                    label:
                        '${properties['series_units']} em série · ${properties['parallel_units']} em paralelo',
                    color: AppTheme.orange,
                  ),
                if (properties['series_connection_allowed'] is bool)
                  StatusBadge(
                    label: properties['series_connection_allowed'] == true
                        ? 'Ligação em série permitida'
                        : 'Ligação em série proibida',
                    color: properties['series_connection_allowed'] == true
                        ? AppTheme.green
                        : Theme.of(context).colorScheme.error,
                  ),
                if (properties['parallel_connection_allowed'] is bool)
                  StatusBadge(
                    label: properties['parallel_connection_allowed'] == true
                        ? 'Ligação em paralelo permitida'
                        : 'Ligação em paralelo proibida',
                    color: properties['parallel_connection_allowed'] == true
                        ? AppTheme.green
                        : Theme.of(context).colorScheme.error,
                  ),
              ],
            ),
            const SizedBox(height: 14),
            ...properties.entries
                .where(
                  (entry) =>
                      entry.value != null &&
                      entry.value.toString().isNotEmpty &&
                      !isInternalProperty(entry.key),
                )
                .take(12)
                .map(
                  (entry) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: Text(humanProperty(entry.key))),
                        const SizedBox(width: 12),
                        Flexible(
                          child: Text(
                            formatProperty(entry.key, entry.value),
                            textAlign: TextAlign.end,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            if (node['type'] == 'battery' ||
                node['type'] == 'battery_bank') ...[
              const SizedBox(height: 8),
              const Text(
                'A carga só aparece como confirmada quando o sistema da própria bateria ou o inversor a informa.',
              ),
            ],
            if (node['type'] == 'dc_breaker_pair' ||
                node['type'] == 'busbar_dc_pair') ...[
              const SizedBox(height: 8),
              const Text(
                'O cartão reúne os polos positivo e negativo do mesmo caminho elétrico.',
              ),
            ],
          ],
        ),
      ),
    );
  },
);

String formatProperty(String key, Object? value) {
  if (value is bool) {
    return value ? 'Sim' : 'Não';
  }
  if (key.contains('cable') && value is Map) {
    final cable = asJsonMap(value);
    return [
      cable['section_mm2'] == null ? null : '${cable['section_mm2']} mm²',
      cable['length_m'] == null ? null : '${cable['length_m']} m',
    ].whereType<String>().join(' · ');
  }
  if (value is bool) {
    return value ? 'Sim' : 'Não';
  }
  if (key.endsWith('_voltage_v') || key == 'voltage_v') {
    return formatValue(value, decimals: 1, suffix: ' V');
  }
  if (key == 'battery_input_voltage_min' ||
      key == 'battery_input_voltage_max') {
    return formatValue(value, decimals: 1, suffix: ' V');
  }
  if (key.endsWith('_current_a') || key.endsWith('_limit_a')) {
    return formatValue(value, decimals: 1, suffix: ' A');
  }
  if (key == 'capacity_ah') {
    return formatValue(value, decimals: 1, suffix: ' Ah');
  }
  if (key.endsWith('_rating_a')) {
    return formatValue(value, decimals: 1, suffix: ' A');
  }
  if (key.endsWith('_energy_kwh')) {
    return formatEnergy(value);
  }
  if (key == 'manufacturer_max_dod' ||
      key == 'configured_max_dod' ||
      key.endsWith('_dod_percent')) {
    final dod = parseNumber(value);
    return formatValue(
      dod == null ? null : (dod <= 1 ? dod * 100 : dod),
      decimals: 0,
      suffix: '%',
    );
  }
  if (key.contains('efficiency') && !key.endsWith('_source')) {
    final efficiency = parseNumber(value);
    return formatValue(
      efficiency == null
          ? null
          : (efficiency <= 1 ? efficiency * 100 : efficiency),
      decimals: 1,
      suffix: '%',
    );
  }
  if (key.endsWith('_power_w') || key == 'power_w') {
    return formatPower(value);
  }
  if (key == 'module_wp') {
    return formatValue(value, decimals: 0, suffix: ' W');
  }
  if (key == 'breaker_interrupting_capacity_ka' ||
      key == 'main_breaker_interrupting_capacity_ka') {
    return formatValue(
      parseNumber(value) == null ? null : parseNumber(value)! * 1000,
      decimals: 0,
      suffix: ' A',
    );
  }
  return humanizePropertyValue(key, value);
}

String humanizePropertyValue(String key, Object? value) {
  final text = value.toString();
  if (key == 'voltage_source' || key == 'configuration_source') {
    return switch (text) {
      'inverter_telemetry' => 'Leitura do inversor',
      'operator' => 'Informado pelo responsável',
      'catalog' => 'Ficha técnica do equipamento',
      'operator_reported' => 'Informado pelo responsável',
      'manufacturer' => 'Informação do fabricante',
      _ => 'Não informado',
    };
  }
  if (key == 'soc_source') {
    return switch (text) {
      'verified_bms' => 'Leitura validada pelo sistema da bateria',
      'verified_inverter_register' => 'Leitura validada pelo inversor',
      'unverified_bms' => 'Dado recebido da bateria, em validação',
      'unverified_inverter_register' => 'Dado do inversor, em validação',
      'operator_estimate' => 'Estimativa informada pelo responsável',
      _ => 'Origem não confirmada',
    };
  }
  if (key == 'series_connection_allowed' ||
      key == 'parallel_connection_allowed') {
    return value == true ? 'Permitida' : 'Proibida';
  }
  if (key == 'chemistry') {
    return switch (text.toLowerCase()) {
      'lfp' || 'lifepo4' || 'lithium_iron_phosphate' => 'Lítio-ferro-fosfato',
      'lead_acid' => 'Chumbo-ácido',
      _ => text,
    };
  }
  if (key == 'cable_origin') {
    return switch (text) {
      'existing_ongrid' => 'Cabos existentes da instalação solar',
      'new' => 'Novo cabo',
      'operator' => 'Informado pelo responsável',
      _ => 'Não informado',
    };
  }
  if (key == 'polarity') {
    return switch (text) {
      '+' => 'Positivo',
      '−' || '-' => 'Negativo',
      _ => text,
    };
  }
  if (key == 'status' || key.endsWith('_status')) {
    return localizedEquipmentStatus(text);
  }
  if (key == 'bus_code' && text.contains('-')) {
    return text
        .replaceAll('-DC', ' · bateria')
        .replaceAll('-AC', ' · casa')
        .replaceAll('-', ' ');
  }
  return text;
}

String humanProperty(String key) => switch (key) {
  'quantity' => 'Quantidade',
  'series_units' => 'Unidades em série',
  'parallel_units' => 'Unidades em paralelo',
  'nominal_voltage_v' => 'Tensão nominal',
  'voltage_v' => 'Tensão',
  'average_current_a' => 'Corrente média',
  'breaker_rating_a' => 'Corrente do disjuntor',
  'breaker_interrupting_capacity_ka' => 'Capacidade de interrupção',
  'circuit_number' => 'Circuito',
  'bank_code' => 'Banco',
  'bus_code' => 'Barramento',
  'phase_count' => 'Fases',
  'installed_power_w' => 'Potência instalada',
  'voltage_source' => 'Origem da tensão',
  'model' => 'Modelo',
  'capacity_ah' => 'Capacidade',
  'nominal_energy_kwh' => 'Energia nominal',
  'soc_percent' => 'Carga da bateria',
  'soc_source' => 'Origem da indicação de carga',
  'soc_is_estimate' => 'Carga estimada',
  'soh_percent' => 'Estado de saúde da bateria',
  'dod_percent' => 'Quanto da bateria pode ser usado',
  'manufacturer_max_dod' => 'Uso máximo da bateria (fabricante)',
  'configured_max_dod' => 'Limite de uso da bateria configurado',
  'minimum_soc_percent' => 'Reserva mínima de carga',
  'max_series_units' => 'Máximo de baterias em série',
  'max_parallel_units' => 'Máximo de baterias em paralelo',
  'series_connection_allowed' => 'Ligação em série permitida',
  'parallel_connection_allowed' => 'Ligação em paralelo permitida',
  'recommended_charge_current_a' => 'Corrente recomendada de carga',
  'recommended_discharge_current_a' => 'Corrente recomendada de descarga',
  'maximum_discharge_current_a' => 'Corrente máxima de descarga',
  'manufacturer_round_trip_efficiency' => 'Eficiência de ciclo do fabricante',
  'estimated_round_trip_efficiency' => 'Eficiência de ciclo estimada',
  'efficiency_source' => 'Origem da eficiência',
  'round_trip_efficiency_is_estimate' => 'Eficiência estimada',
  'lifetime_cycles' => 'Vida útil em ciclos',
  'peak_discharge_duration' => 'Duração da descarga de pico',
  'nominal_output_voltage_v' => 'Tensão de saída nominal',
  'battery_input_voltage_min' => 'Tensão mínima do banco',
  'battery_input_voltage_max' => 'Tensão máxima do banco',
  'operator_reported_current_limit_a' => 'Corrente máxima informada',
  'power_w' => 'Potência do grupo de placas',
  'module_wp' => 'Potência de cada placa',
  'strings' => 'Fileiras de placas',
  'modules_per_string' => 'Placas por fileira',
  'material' => 'Material',
  'polarity' => 'Polaridade',
  'poles' => 'Polos',
  'main_breaker_rating_a' => 'Disjuntor geral',
  'main_breaker_interrupting_capacity_ka' => 'Interrupção do disjuntor geral',
  'pole_description' => 'Configuração',
  'configuration_source' => 'Origem do cadastro',
  'cable_origin' => 'Origem dos cabos',
  'current_limit_basis' => 'Referência do limite de corrente',
  'operating_voltage_min_v' => 'Tensão mínima de operação',
  'operating_voltage_max_v' => 'Tensão máxima de operação',
  'status' => 'Estado',
  'voltage_captured_at_epoch' => 'Horário da medição da tensão',
  _ => humanizeTechnicalKey(key),
};

String humanizeTechnicalKey(String key) {
  const translations = {
    'battery': 'bateria',
    'soc': 'carga',
    'soh': 'saúde',
    'dod': 'uso',
    'dc': 'contínua',
    'ac': 'alternada',
    'voltage': 'tensão',
    'current': 'corrente',
    'power': 'potência',
    'energy': 'energia',
    'nominal': 'nominal',
    'minimum': 'mínima',
    'maximum': 'máxima',
    'min': 'mínima',
    'max': 'máxima',
    'source': 'origem',
    'code': 'código',
    'unit': 'unidade',
    'units': 'unidades',
    'series': 'série',
    'parallel': 'paralelo',
    'status': 'estado',
    'connected': 'conectado',
    'protection': 'proteção',
    'breaker': 'disjuntor',
    'catalog': 'catálogo',
    'operator': 'operador',
    'reported': 'informado',
    'limit': 'limite',
    'module': 'placa',
    'string': 'fileira',
    'strings': 'fileiras de placas',
    'phase': 'fase',
    'count': 'quantidade',
    'installation': 'instalação',
    'material': 'material',
    'bank': 'banco',
    'bus': 'barramento',
    'captured': 'capturada',
    'at': 'em',
    'interrupting': 'interrupção',
    'rating': 'nominal',
    'duration': 'duração',
    'temperature': 'temperatura',
    'peak': 'pico',
    'charging': 'carga',
    'discharge': 'descarga',
    'efficiency': 'eficiência',
    'input': 'entrada',
    'output': 'saída',
    'installed': 'instalado',
    'continuous': 'contínua',
    'operational': 'operacional',
    'valid': 'válido',
    'invalid': 'incompatível',
    'unverified': 'não verificado',
    'estimated': 'estimado',
    'estimate': 'estimativa',
    'verified': 'validado',
    'configuration': 'configuração',
    'description': 'descrição',
    'connection': 'conexão',
    'type': 'tipo',
    'identifier': 'identificação',
    'capacity': 'capacidade',
    'pv': 'das placas',
  };
  final words = key
      .split('_')
      .map((word) => translations[word] ?? word)
      .join(' ');
  return words.isEmpty
      ? 'Detalhe'
      : '${words[0].toUpperCase()}${words.substring(1)}';
}

bool isInternalProperty(String key) => {
  'plant_id',
  'inverter_id',
  'device_group',
  'catalog_model_unconfirmed',
  'source_node_ids',
  'voltage_captured_at_epoch',
  'series_connection_allowed',
  'parallel_connection_allowed',
}.contains(key);
