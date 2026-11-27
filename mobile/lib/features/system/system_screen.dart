import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../shared/app_widgets.dart';
import '../../shared/formatters.dart';

String _localizedEquipmentStatus(Object? value) =>
    switch (value?.toString().toLowerCase()) {
      'online' || 'connected' || 'conectado' || 'installed' => 'Conectado',
      'offline' || 'disconnected' => 'Sem comunicação',
      'operational' || 'valid' || 'approved' => 'Validado',
      'unknown' ||
      'inconclusive' ||
      'unverified' ||
      'pending' => 'Precisa de confirmação',
      'invalid' || 'error' || 'blocked' => 'Incompatibilidade encontrada',
      'draft' => 'Rascunho',
      'active' => 'Ativo',
      'inactive' => 'Inativo',
      _ => 'Não informado',
    };

class SystemScreen extends ConsumerStatefulWidget {
  const SystemScreen({super.key});

  @override
  ConsumerState<SystemScreen> createState() => _SystemScreenState();
}

class _SystemScreenState extends ConsumerState<SystemScreen> {
  int? _inverterId;

  @override
  Widget build(BuildContext context) {
    final plantId = ref.watch(selectedPlantProvider);
    if (plantId == null) {
      return const SizedBox.shrink();
    }

    final dashboard = ref.watch(dashboardProvider(plantId));
    final diagram = ref.watch(diagramProvider(plantId));
    return dashboard.when(
      loading: () => const LoadingPanel(),
      error: (error, stackTrace) => Padding(
        padding: const EdgeInsets.all(20),
        child: ErrorPanel(
          error: error,
          onRetry: () => ref.invalidate(dashboardProvider(plantId)),
        ),
      ),
      data: (dashboardData) {
        final inverters = asJsonMaps(dashboardData['inverters']);
        if (inverters.isEmpty) {
          return const Padding(
            padding: EdgeInsets.all(20),
            child: EmptyPanel(
              title: 'Sem inversores nesta planta',
              message: 'O diagrama aparecerá depois que houver um inversor cadastrado.',
              icon: Icons.electrical_services_outlined,
            ),
          );
        }
        final ids = inverters
            .map((item) => int.tryParse('${item['id']}') ?? 0)
            .where((id) => id > 0)
            .toSet();
        final chosenId = ids.contains(_inverterId) ? _inverterId! : ids.first;
        if (_inverterId != chosenId) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              setState(() => _inverterId = chosenId);
            }
          });
        }
        final inverter = inverters.firstWhere(
          (item) => '${item['id']}' == '$chosenId',
        );
        return diagram.when(
          loading: () => const LoadingPanel(),
          error: (error, stackTrace) => Padding(
            padding: const EdgeInsets.all(20),
            child: ErrorPanel(
              error: error,
              onRetry: () => ref.invalidate(diagramProvider(plantId)),
            ),
          ),
          data: (diagramData) => _content(
            context,
            plantId,
            diagramData,
            inverters,
            chosenId,
            inverter,
          ),
        );
      },
    );
  }

  Widget _content(
    BuildContext context,
    int plantId,
    Map<String, dynamic> diagramData,
    List<Map<String, dynamic>> inverters,
    int inverterId,
    Map<String, dynamic> inverter,
  ) {
    final draft = asJsonMap(diagramData['draft']);
    final topology = asJsonMap(draft['topology']);
    final layout = asJsonMap(draft['layout']);
    final allNodes = asJsonMaps(topology['nodes']);
    final allConnections = asJsonMaps(topology['connections']);
    final component = _componentForInverter(
      allNodes,
      allConnections,
      inverterId,
    );
    final nodes = component.$1;
    final connections = component.$2;
    final board = allNodes.where((node) {
      final properties = asJsonMap(node['properties']);
      return node['type'] == 'distribution_board' &&
          int.tryParse('${properties['inverter_id']}') == inverterId;
    }).firstOrNull;
    final boardCircuits = board == null
        ? const <Map<String, dynamic>>[]
        : _circuitsForBoard(board, allNodes, allConnections);
    final validation = asJsonMap(draft['validation']);
    final modelName = inverter['nickname']?.toString().trim().isNotEmpty == true
        ? inverter['nickname'].toString()
        : inverter['name']?.toString() ?? 'Inversor';

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 30),
      children: [
        Text(
          'SISTEMA',
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
            letterSpacing: 2,
            color: AppTheme.green,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 7),
        Text(
          'Sua instalação, por equipamento.',
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        const SizedBox(height: 6),
        Text(
          'Veja cada inversor e seu banco de baterias separadamente.',
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 18),
        DropdownButtonFormField<int>(
          key: ValueKey('system-inverter-$inverterId'),
          initialValue: inverterId,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Equipamento'),
          items: inverters.map((item) {
            final id = int.tryParse('${item['id']}') ?? 0;
            final nickname = item['nickname']?.toString().trim();
            final label = nickname != null && nickname.isNotEmpty
                ? nickname
                : item['name']?.toString() ?? 'Inversor';
            return DropdownMenuItem(
              value: id,
              child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
            );
          }).toList(),
          onChanged: (value) {
            if (value != null) {
              setState(() => _inverterId = value);
            }
          },
        ),
        const SizedBox(height: 12),
        _LiveEquipmentCard(inverter: inverter, title: modelName),
        const SizedBox(height: 12),
        _InverterSettingsCard(
          plantId: plantId,
          inverterId: inverterId,
          inverterName: modelName,
          snapshot: asJsonMap(inverter['settings_snapshot']),
          writeEnabled: inverter['write_enabled'] == true,
          canWrite: inverter['can_write'] == true,
        ),
        const SizedBox(height: 18),
        SectionHeading(
          'Diagrama elétrico',
          trailing: StatusBadge(
            label: validation['status'] == 'valid'
                ? 'Sem bloqueios'
                : 'Em revisão',
            color: validation['status'] == 'valid'
                ? AppTheme.green
                : AppTheme.orange,
          ),
        ),
        if (nodes.isEmpty)
          const EmptyPanel(
            title: 'Diagrama ainda não associado',
            message: 'Não há um diagrama cadastrado para este inversor. A instalação continua sendo monitorada pelas leituras disponíveis.',
            icon: Icons.schema_outlined,
          )
        else ...[
          Card(
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.account_tree_outlined,
                        color: AppTheme.green,
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Text(
                          modelName,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text(
                    'Arranjos, rede e banco de corrente contínua ligados ao inversor',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 14),
                  _ElectricalMap(
                    nodes: nodes,
                    connections: connections,
                    onNodeTap: (node) => _showNodeDetails(context, node),
                  ),
                  const SizedBox(height: 12),
                  const _ConnectionLegend(),
                ],
              ),
            ),
          ),
          if (board != null) ...[
            const SizedBox(height: 18),
            SectionHeading(
              'Quadro e circuitos',
              trailing: StatusBadge(
                label: boardCircuits.length == 1
                    ? '1 circuito'
                    : '${boardCircuits.length} circuitos',
                color: AppTheme.purple,
              ),
            ),
            _DistributionBoardCard(
              board: board,
              circuits: boardCircuits,
              inverter: inverter,
              onTap: () => _openQdlEditor(
                context,
                plantId: plantId,
                board: board,
                inverter: inverter,
                topology: topology,
                layout: layout,
              ),
            ),
          ],
          if (validation['status'] != 'valid' ||
              asJsonMaps(validation['warnings']).isNotEmpty) ...[
            const SizedBox(height: 12),
            _ValidationSummary(validation: validation),
          ],
        ],
      ],
    );
  }

  (List<Map<String, dynamic>>, List<Map<String, dynamic>>)
  _componentForInverter(
    List<Map<String, dynamic>> nodes,
    List<Map<String, dynamic>> connections,
    int inverterId,
  ) {
    final root = nodes.where((node) {
      final properties = asJsonMap(node['properties']);
      return node['type'] == 'inverter' &&
          int.tryParse('${properties['inverter_id']}') == inverterId;
    }).firstOrNull;
    if (root == null) {
      return (<Map<String, dynamic>>[], <Map<String, dynamic>>[]);
    }

    final ids = nodes
        .map((node) => node['id']?.toString())
        .whereType<String>()
        .toSet();
    final connected = <String>{root['id'].toString()};
    var changed = true;
    while (changed) {
      changed = false;
      for (final connection in connections) {
        final from = connection['from']?.toString();
        final to = connection['to']?.toString();
        if (from == null ||
            to == null ||
            !ids.contains(from) ||
            !ids.contains(to)) {
          continue;
        }
        if (connected.contains(from) && connected.add(to)) {
          changed = true;
        }
        if (connected.contains(to) && connected.add(from)) {
          changed = true;
        }
      }
    }

    final diagramNodes = nodes
        .where(
          (node) =>
              connected.contains(node['id']?.toString()) &&
              !{'distribution_board', 'circuit', 'load'}.contains(node['type']),
        )
        .toList(growable: false);
    final nodeIds = diagramNodes
        .map((node) => node['id']?.toString())
        .whereType<String>()
        .toSet();
    final diagramConnections = connections
        .where(
          (connection) =>
              nodeIds.contains(connection['from']?.toString()) &&
              nodeIds.contains(connection['to']?.toString()),
        )
        .toList(growable: false);

    return _collapseDcComponents(diagramNodes, diagramConnections);
  }

  (List<Map<String, dynamic>>, List<Map<String, dynamic>>)
  _collapseDcComponents(
    List<Map<String, dynamic>> nodes,
    List<Map<String, dynamic>> connections,
  ) {
    final replacements = <String, Map<String, dynamic>>{};
    final composites = <Map<String, dynamic>>[];
    final hiddenIds = <String>{};

    final busbarGroups = <String, List<Map<String, dynamic>>>{};
    for (final node in nodes.where(
      (node) =>
          node['type'] == 'busbar_positive' ||
          node['type'] == 'busbar_negative',
    )) {
      final properties = asJsonMap(node['properties']);
      final key = '${properties['bus_code']}';
      busbarGroups.putIfAbsent(key, () => []).add(node);
    }
    for (final group in busbarGroups.values) {
      final hasPositive = group.any(
        (node) => node['type'] == 'busbar_positive',
      );
      final hasNegative = group.any(
        (node) => node['type'] == 'busbar_negative',
      );
      if (!hasPositive || !hasNegative) {
        continue;
      }
      final firstProperties = asJsonMap(group.first['properties']);
      final visualNode = <String, dynamic>{
        'id': 'mobile-dc-bus-${firstProperties['bus_code']}',
        'type': 'busbar_dc_pair',
        'label': 'Barramento de cobre de corrente contínua',
        'catalog_id': null,
        'properties': {
          'inverter_id': firstProperties['inverter_id'],
          'bank_code': firstProperties['bank_code'],
          'bus_code': firstProperties['bus_code'],
          'material': firstProperties['material'],
          'pole_description': 'Polos positivo e negativo',
          'source_node_ids': group.map((node) => node['id']).toList(),
        },
      };
      composites.add(visualNode);
      for (final node in group) {
        final id = node['id']?.toString();
        if (id != null) {
          replacements[id] = visualNode;
          hiddenIds.add(id);
        }
      }
    }

    final breakerGroups = <String, List<Map<String, dynamic>>>{};
    for (final node in nodes.where((node) => node['type'] == 'breaker')) {
      final properties = asJsonMap(node['properties']);
      final groupName = properties['device_group']?.toString() ?? '';
      if (!groupName.startsWith('protecao-dc-')) {
        continue;
      }
      breakerGroups.putIfAbsent(groupName, () => []).add(node);
    }
    for (final group in breakerGroups.values) {
      if (group.length < 2) {
        continue;
      }
      final properties = asJsonMap(group.first['properties']);
      final visualNode = <String, dynamic>{
        'id': 'mobile-dc-protection-${properties['device_group']}',
        'type': 'dc_breaker_pair',
        'label': 'Disjuntor CC bipolar',
        'catalog_id': null,
        'properties': {
          'inverter_id': properties['inverter_id'],
          'bank_code': properties['bank_code'],
          'pole_description': 'Polos positivo e negativo',
          'source_node_ids': group.map((node) => node['id']).toList(),
        },
      };
      composites.add(visualNode);
      for (final node in group) {
        final id = node['id']?.toString();
        if (id != null) {
          replacements[id] = visualNode;
          hiddenIds.add(id);
        }
      }
    }

    final visibleNodes = <Map<String, dynamic>>[
      ...nodes.where((node) => !hiddenIds.contains(node['id']?.toString())),
      ...composites,
    ];
    final visibleNodeIds = visibleNodes
        .map((node) => node['id']?.toString())
        .whereType<String>()
        .toSet();
    final visibleConnections = <String, Map<String, dynamic>>{};
    for (final connection in connections) {
      final source = connection['from']?.toString();
      final destination = connection['to']?.toString();
      if (source == null || destination == null) {
        continue;
      }
      final from = replacements[source]?['id']?.toString() ?? source;
      final to = replacements[destination]?['id']?.toString() ?? destination;
      if (from == to ||
          !visibleNodeIds.contains(from) ||
          !visibleNodeIds.contains(to)) {
        continue;
      }
      final key = '$from:$to:${connection['connection_type']}';
      visibleConnections.putIfAbsent(
        key,
        () => {...connection, 'from': from, 'to': to},
      );
    }

    return (visibleNodes, visibleConnections.values.toList(growable: false));
  }

  List<Map<String, dynamic>> _circuitsForBoard(
    Map<String, dynamic> board,
    List<Map<String, dynamic>> nodes,
    List<Map<String, dynamic>> connections,
  ) {
    final boardId = board['id']?.toString();
    if (boardId == null) {
      return const [];
    }
    final connectedIds = connections
        .where(
          (connection) =>
              connection['from']?.toString() == boardId ||
              connection['to']?.toString() == boardId,
        )
        .map(
          (connection) => connection['from']?.toString() == boardId
              ? connection['to']?.toString()
              : connection['from']?.toString(),
        )
        .whereType<String>()
        .toSet();

    return nodes
        .where(
          (node) =>
              node['type'] == 'circuit' &&
              connectedIds.contains(node['id']?.toString()),
        )
        .toList(growable: false);
  }

  Future<void> _openQdlEditor(
    BuildContext context, {
    required int plantId,
    required Map<String, dynamic> board,
    required Map<String, dynamic> inverter,
    required Map<String, dynamic> topology,
    required Map<String, dynamic> layout,
  }) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (context) => _QdlCircuitEditor(
      plantId: plantId,
      board: board,
      inverter: inverter,
      topology: topology,
      layout: layout,
    ),
  );

  Future<void> _showNodeDetails(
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
                    label: _humanType(node['type']?.toString()),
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
                          '${properties['series_units']}S${properties['parallel_units']}P',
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
                        !_isInternalProperty(entry.key),
                  )
                  .take(12)
                  .map(
                    (entry) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: Text(_humanProperty(entry.key))),
                          const SizedBox(width: 12),
                          Flexible(
                            child: Text(
                              _formatProperty(entry.key, entry.value),
                              textAlign: TextAlign.end,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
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
                  'A carga só é mostrada como confirmada quando validada pelo gerenciador da bateria (BMS) ou pelo inversor.',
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

  String _formatProperty(String key, Object? value) {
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
      return formatValue(value, decimals: 0, suffix: ' Wp');
    }
    if (key == 'breaker_interrupting_capacity_ka' ||
        key == 'main_breaker_interrupting_capacity_ka') {
      return formatValue(
        parseNumber(value) == null ? null : parseNumber(value)! * 1000,
        decimals: 0,
        suffix: ' A',
      );
    }
    return _humanizePropertyValue(key, value);
  }

  String _humanizePropertyValue(String key, Object? value) {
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
      return _localizedEquipmentStatus(text);
    }
    if (key == 'bus_code' && text.contains('-')) {
      return text
          .replaceAll('-DC', ' · CC')
          .replaceAll('-AC', ' · CA')
          .replaceAll('-', ' ');
    }
    return text;
  }

  String _humanProperty(String key) => switch (key) {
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
    'dod_percent' => 'Profundidade de descarga',
    'manufacturer_max_dod' => 'Descarga máxima do fabricante',
    'configured_max_dod' => 'Limite de descarga configurado',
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
    'power_w' => 'Potência do arranjo',
    'module_wp' => 'Potência por módulo',
    'strings' => 'Fileiras fotovoltaicas',
    'modules_per_string' => 'Módulos por string',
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
    _ => _humanizeTechnicalKey(key),
  };

  String _humanizeTechnicalKey(String key) {
    const translations = {
      'battery': 'bateria',
      'soc': 'carga',
      'soh': 'saúde',
      'dod': 'descarga',
      'dc': 'CC',
      'ac': 'CA',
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
      'module': 'módulo',
      'string': 'fileira',
      'strings': 'fileiras fotovoltaicas',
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
      'pv': 'fotovoltaico',
    };
    final words = key
        .split('_')
        .map((word) => translations[word] ?? word)
        .join(' ');
    return words.isEmpty
        ? 'Detalhe'
        : '${words[0].toUpperCase()}${words.substring(1)}';
  }

  bool _isInternalProperty(String key) => {
    'plant_id',
    'inverter_id',
    'device_group',
    'catalog_model_unconfirmed',
    'source_node_ids',
    'voltage_captured_at_epoch',
    'series_connection_allowed',
    'parallel_connection_allowed',
  }.contains(key);
}

class _DistributionBoardCard extends StatelessWidget {
  const _DistributionBoardCard({
    required this.board,
    required this.circuits,
    required this.inverter,
    required this.onTap,
  });

  final Map<String, dynamic> board;
  final List<Map<String, dynamic>> circuits;
  final Map<String, dynamic> inverter;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final voltage = parseNumber(inverter['ac_output_voltage']);
    final title = board['label']?.toString() ?? 'Quadro de distribuição';
    final countLabel = circuits.length == 1
        ? '1 circuito'
        : '${circuits.length} circuitos';

    return Card(
      color: Theme.of(context).colorScheme.surface,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const CircleAvatar(
                    backgroundColor: Color(0xFFFFF1E4),
                    child: Icon(Icons.home_outlined, color: AppTheme.orange),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'Alimentado pela saída de corrente alternada do inversor',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right_rounded),
                ],
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  StatusBadge(
                    label: voltage == null
                        ? 'Tensão sem leitura'
                        : '${formatValue(voltage, decimals: 1)} V medidos',
                    color: voltage == null ? AppTheme.orange : AppTheme.green,
                  ),
                  StatusBadge(label: countLabel, color: AppTheme.purple),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                circuits.isEmpty
                    ? 'Cadastre os circuitos para organizar as cargas deste quadro.'
                    : circuits
                          .map((circuit) {
                            final properties = asJsonMap(circuit['properties']);
                            final number = properties['circuit_number']
                                ?.toString();
                            final name =
                                circuit['label']?.toString() ?? 'Circuito';
                            return number == null ? name : '$number · $name';
                          })
                          .join('  •  '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: onTap,
                icon: const Icon(Icons.tune_rounded),
                label: const Text('Editar circuitos'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(46),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LiveEquipmentCard extends StatelessWidget {
  const _LiveEquipmentCard({required this.inverter, required this.title});

  final Map<String, dynamic> inverter;
  final String title;

  @override
  Widget build(BuildContext context) {
    final estimate = asJsonMap(inverter['battery_estimate']);
    final status = inverter['online'] == true;
    final soc = parseNumber(estimate['soc_percent']);
    final candidate =
        parseNumber(estimate['soc_candidate_percent']) ??
        parseNumber(estimate['soc_main_candidate_percent']);
    final socVerified =
        estimate['soc_candidate_verified'] == true ||
        estimate['soc_source'] == 'verified_bms' ||
        estimate['soc_source'] == 'verified_inverter_register';
    final socLabel = soc != null
        ? '${formatValue(soc, decimals: 0)}% · ${estimate['soc_is_estimate'] == true
              ? 'estimativa'
              : socVerified
              ? 'validada'
              : 'não confirmada'}'
        : candidate != null
        ? '${formatValue(candidate, decimals: 0)}% · em validação'
        : 'Sem indicação confiável';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Leituras atuais',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                StatusBadge(
                  label: status ? 'Atual' : 'Desatualizado',
                  color: status ? AppTheme.green : AppTheme.orange,
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _SmallMetric(
                  'Saída CA',
                  formatValue(
                    inverter['ac_output_voltage'],
                    decimals: 1,
                    suffix: ' V',
                  ),
                ),
                _SmallMetric(
                  'Consumo',
                  formatPower(inverter['ac_output_power']),
                ),
                _SmallMetric(
                  'Tensão da bateria',
                  formatValue(
                    inverter['battery_voltage'],
                    decimals: 2,
                    suffix: ' V',
                  ),
                ),
                _SmallMetric(
                  'Corrente da bateria',
                  formatValue(
                    inverter['battery_current'],
                    decimals: 1,
                    suffix: ' A',
                  ),
                ),
                _SmallMetric('Carga da bateria', socLabel),
              ],
            ),
            if (inverter['timestamp'] != null) ...[
              const SizedBox(height: 10),
              Text(
                'Última leitura · ${formatTimestamp(inverter['timestamp'])}',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

const _onOffSettingKeys = {
  'overload_bypass',
  'overload_restart',
  'temperature_restart',
  'backlight',
  'buzzer',
};

const _openCommandStatuses = {'pending', 'sent'};

class _InverterSettingsCard extends ConsumerStatefulWidget {
  const _InverterSettingsCard({
    required this.plantId,
    required this.inverterId,
    required this.inverterName,
    required this.snapshot,
    required this.writeEnabled,
    required this.canWrite,
  });

  final int plantId;
  final int inverterId;
  final String inverterName;
  final Map<String, dynamic> snapshot;
  final bool writeEnabled;
  final bool canWrite;

  @override
  ConsumerState<_InverterSettingsCard> createState() =>
      _InverterSettingsCardState();
}

class _InverterSettingsCardState extends ConsumerState<_InverterSettingsCard> {
  Timer? _timer;
  final Map<int, String> _knownStatuses = {};

  SettingCommandsQuery get _query =>
      SettingCommandsQuery(widget.plantId, widget.inverterId);

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _syncPolling(List<Map<String, dynamic>> commands) {
    final hasOpen = commands.any(
      (command) => _openCommandStatuses.contains(command['status']),
    );
    var applied = false;
    for (final command in commands) {
      final id = int.tryParse('${command['id']}');
      final status = command['status']?.toString() ?? '';
      if (id == null) {
        continue;
      }
      final previous = _knownStatuses[id];
      if (previous != null && previous != status && status == 'applied') {
        applied = true;
      }
      _knownStatuses[id] = status;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      if (hasOpen && _timer == null) {
        _timer = Timer.periodic(const Duration(seconds: 8), (_) {
          if (mounted) {
            ref.invalidate(inverterSettingCommandsProvider(_query));
          }
        });
      } else if (!hasOpen && _timer != null) {
        _timer?.cancel();
        _timer = null;
      }
      if (applied) {
        ref.invalidate(dashboardProvider(widget.plantId));
      }
    });
  }

  Map<String, Map<String, dynamic>> _latestByKey(
    List<Map<String, dynamic>> commands,
  ) {
    final latest = <String, Map<String, dynamic>>{};
    final cutoff = DateTime.now().subtract(const Duration(minutes: 30));
    for (final command in commands) {
      final key = command['setting_key']?.toString();
      final status = command['status']?.toString();
      if (key == null || status == 'cancelled' || latest.containsKey(key)) {
        continue;
      }
      final completed = DateTime.tryParse('${command['completed_at']}');
      if (!_openCommandStatuses.contains(status) &&
          (completed == null || completed.isBefore(cutoff))) {
        continue;
      }
      latest[key] = command;
    }
    return latest;
  }

  Future<void> _edit(Map<String, dynamic> setting) async {
    final newValue = await showDialog<num>(
      context: context,
      builder: (context) => _SettingEditorDialog(setting: setting),
    );
    if (newValue == null || !mounted) {
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirmar alteração'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.inverterName),
            const SizedBox(height: 8),
            Text('${setting['label'] ?? setting['key']}'),
            const SizedBox(height: 4),
            Text(
              '${setting['display'] ?? '—'}  →  '
              '${_settingValueLabel(setting, newValue)}',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 12),
            Text(
              'O agente aplica a alteração em cerca de 1 minuto e lê o valor '
              'de volta do inversor para confirmar.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Alterar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(apiClientProvider)
          .requestInverterSetting(
            widget.plantId,
            widget.inverterId,
            settingKey: setting['key'].toString(),
            value: newValue,
          );
      ref.invalidate(inverterSettingCommandsProvider(_query));
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Alteração enviada. Aguardando o agente do inversor.'),
        ),
      );
    } catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(friendlyError(error))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final snapshot = widget.snapshot;
    final values = asJsonMaps(snapshot['values']);
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final value in values) {
      final group = value['group']?.toString() ?? 'Outros';
      groups.putIfAbsent(group, () => []).add(value);
    }
    final model = snapshot['model']?.toString();
    var commands = const <Map<String, dynamic>>[];
    if (widget.canWrite) {
      final response = ref.watch(inverterSettingCommandsProvider(_query));
      final data = response.value;
      if (data != null) {
        commands = asJsonMaps(data['commands']);
        _syncPolling(commands);
      }
    }
    final latest = _latestByKey(commands);
    final role = ref.watch(bootstrapProvider).value?.user['role']?.toString();
    final isAdmin = role == 'admin' || role == 'super_admin';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Configurações do inversor',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                if (model != null && model.isNotEmpty)
                  StatusBadge(label: model, color: AppTheme.green),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              widget.canWrite
                  ? 'Toque em uma configuração para alterá-la. Os programas 12 '
                        'e 13 só têm efeito quando a prioridade de saída '
                        '(programa 04) está em SBU.'
                  : 'Somente leitura. Os programas 12 e 13 só têm efeito '
                        'quando a prioridade de saída (programa 04) está em SBU.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (!widget.writeEnabled && isAdmin) ...[
              const SizedBox(height: 4),
              Text(
                'Alteração desativada no painel',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ],
            if (snapshot['available'] != true || values.isEmpty) ...[
              const SizedBox(height: 12),
              const Text('Configurações ainda não recebidas deste inversor.'),
            ] else
              for (final entry in groups.entries) ...[
                const SizedBox(height: 14),
                Text(entry.key, style: theme.textTheme.titleSmall),
                const SizedBox(height: 6),
                for (final value in entry.value)
                  _SettingRow(
                    value: value,
                    command: latest[value['key']?.toString()],
                    onEdit:
                        widget.canWrite &&
                            widget.writeEnabled &&
                            value['writable'] == true &&
                            !_openCommandStatuses.contains(
                              latest[value['key']?.toString()]?['status'],
                            )
                        ? () => _edit(value)
                        : null,
                  ),
              ],
          ],
        ),
      ),
    );
  }
}

String _settingValueLabel(Map<String, dynamic> setting, num newValue) {
  final options = asJsonMaps(setting['options']);
  if (options.isNotEmpty) {
    for (final option in options) {
      if (parseNumber(option['code']) == newValue.toDouble()) {
        return option['label']?.toString() ?? '$newValue';
      }
    }
  }
  final scale = parseNumber(setting['scale']) ?? 1;
  final text = scale < 1
      ? newValue.toStringAsFixed(1).replaceAll('.', ',')
      : newValue.toStringAsFixed(0);
  final unit = setting['unit']?.toString() ?? '';
  return unit.isEmpty ? text : '$text $unit';
}

class _SettingEditorDialog extends StatefulWidget {
  const _SettingEditorDialog({required this.setting});

  final Map<String, dynamic> setting;

  @override
  State<_SettingEditorDialog> createState() => _SettingEditorDialogState();
}

class _SettingEditorDialogState extends State<_SettingEditorDialog> {
  late final List<Map<String, dynamic>> _options;
  late final bool _isOptions;
  late final bool _isOnOff;
  late final double _min;
  late final double _max;
  late final double _step;
  late final bool _decimal;
  late final TextEditingController _controller;
  num? _selected;
  String? _error;

  @override
  void initState() {
    super.initState();
    final setting = widget.setting;
    _options = asJsonMaps(setting['options']);
    _isOptions = _options.isNotEmpty;
    _isOnOff = _isOptions && _onOffSettingKeys.contains(setting['key']);
    final scale = parseNumber(setting['scale']) ?? 1;
    _decimal = scale < 1;
    _min = parseNumber(setting['min']) ?? 0;
    _max = parseNumber(setting['max']) ?? 0;
    _step = parseNumber(setting['step']) ?? scale;
    final current = parseNumber(setting['value']);
    _selected = current;
    _controller = TextEditingController(text: _format(current ?? _min));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String _format(double value) => _decimal
      ? value.toStringAsFixed(1).replaceAll('.', ',')
      : value.toStringAsFixed(0);

  double? _parse() =>
      double.tryParse(_controller.text.trim().replaceAll(',', '.'));

  void _bump(int direction) {
    final current = _parse() ?? _min;
    final next = (current + direction * _step).clamp(_min, _max).toDouble();
    setState(() {
      _error = null;
      _controller.text = _format(next);
    });
  }

  void _submit() {
    if (_isOptions) {
      final selected = _selected;
      if (selected == null) {
        return;
      }
      Navigator.of(context).pop(selected);
      return;
    }
    final value = _parse();
    if (value == null) {
      setState(() => _error = 'Informe um número válido.');
      return;
    }
    if (value < _min - 1e-9 || value > _max + 1e-9) {
      setState(
        () =>
            _error = 'Use um valor entre ${_format(_min)} e ${_format(_max)}.',
      );
      return;
    }
    final steps = (value - _min) / _step;
    if ((steps - steps.round()).abs() > 1e-6) {
      setState(() => _error = 'Use incrementos de ${_format(_step)}.');
      return;
    }
    Navigator.of(context)
        .pop(_decimal ? double.parse(value.toStringAsFixed(1)) : value.round());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final setting = widget.setting;
    final current = parseNumber(setting['value']);
    Map<String, dynamic>? selectedOption;
    for (final option in _options) {
      if (parseNumber(option['code']) == _selected?.toDouble()) {
        selectedOption = option;
      }
    }
    final unit = setting['unit']?.toString() ?? '';
    return AlertDialog(
      title: Text('${setting['label'] ?? setting['key']}'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Atual: ${setting['display'] ?? '—'}',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            if (_isOnOff)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(_selected == 1 ? 'Ativado' : 'Desativado'),
                value: _selected == 1,
                onChanged: (value) => setState(() => _selected = value ? 1 : 0),
              )
            else if (_isOptions)
              DropdownButtonFormField<int>(
                key: ValueKey('setting-${setting['key']}'),
                initialValue:
                    _options.any(
                      (option) => parseNumber(option['code']) == current,
                    )
                    ? current?.toInt()
                    : null,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Novo valor'),
                items: _options.map((option) {
                  final inferred = option['inferred'] == true;
                  return DropdownMenuItem(
                    value: parseNumber(option['code'])?.toInt() ?? 0,
                    child: Text(
                      inferred
                          ? '${option['label']} (inferido pelo manual)'
                          : '${option['label']}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  );
                }).toList(),
                onChanged: (value) => setState(() => _selected = value),
              )
            else ...[
              Row(
                children: [
                  IconButton.outlined(
                    tooltip: 'Diminuir',
                    onPressed: () => _bump(-1),
                    icon: const Icon(Icons.remove),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      textAlign: TextAlign.center,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        suffixText: unit,
                        errorText: _error,
                      ),
                      onChanged: (_) => setState(() => _error = null),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.outlined(
                    tooltip: 'Aumentar',
                    onPressed: () => _bump(1),
                    icon: const Icon(Icons.add),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Entre ${_format(_min)} e ${_format(_max)} $unit, '
                'em passos de ${_format(_step)}.',
                style: theme.textTheme.bodySmall,
              ),
            ],
            if (selectedOption != null && selectedOption['inferred'] == true)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  'Este código foi inferido pelo manual e não foi confirmado '
                  'no equipamento. Confira o resultado no visor do inversor.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: AppTheme.orange,
                  ),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _isOptions && _selected == current ? null : _submit,
          child: const Text('Continuar'),
        ),
      ],
    );
  }
}

class _SettingRow extends StatelessWidget {
  const _SettingRow({required this.value, this.command, this.onEdit});

  final Map<String, dynamic> value;
  final Map<String, dynamic>? command;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final program = parseNumber(value['program']);
    final prefix = program == null
        ? ''
        : 'Prog. ${program.toInt().toString().padLeft(2, '0')} · ';
    final note = value['note']?.toString();
    final status = command?['status']?.toString();
    final statusBadge = switch (status) {
      'pending' => StatusBadge(
        label: 'Aguardando o agente',
        color: AppTheme.orange,
      ),
      'sent' => StatusBadge(
        label: 'Enviado ao inversor',
        color: AppTheme.orange,
      ),
      'applied' => StatusBadge(label: 'Aplicado', color: AppTheme.green),
      'failed' => StatusBadge(
        label: 'Falhou ao aplicar',
        color: theme.colorScheme.error,
      ),
      'expired' => StatusBadge(
        label: 'Expirou sem confirmação',
        color: theme.colorScheme.error,
      ),
      _ => null,
    };
    return InkWell(
      onTap: onEdit,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 5,
                  child: Text('$prefix${value['label'] ?? value['key']}'),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 4,
                  child: Text(
                    value['display']?.toString() ?? '—',
                    textAlign: TextAlign.end,
                    style: theme.textTheme.titleSmall,
                  ),
                ),
                if (onEdit != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: Icon(
                      Icons.edit_outlined,
                      size: 16,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
            if (value['verified'] == false ||
                value['active'] == false ||
                statusBadge != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    ?statusBadge,
                    if (value['verified'] == false)
                      StatusBadge(
                        label: 'Não confirmado',
                        color: AppTheme.orange,
                      ),
                    if (value['active'] == false)
                      StatusBadge(
                        label: 'Inativo com a prioridade atual',
                        color: theme.colorScheme.outline,
                      ),
                  ],
                ),
              ),
            if (status == 'failed' && command?['error'] != null)
              Text(
                '${command?['error']}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            if (note != null && note.isNotEmpty)
              Text(
                note,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SmallMetric extends StatelessWidget {
  const _SmallMetric(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minWidth: 120),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerHighest
          .withValues(alpha: 0.55),
      borderRadius: BorderRadius.circular(15),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 3),
        Text(value, style: Theme.of(context).textTheme.titleMedium),
      ],
    ),
  );
}

class _ElectricalMap extends StatelessWidget {
  const _ElectricalMap({
    required this.nodes,
    required this.connections,
    required this.onNodeTap,
  });

  final List<Map<String, dynamic>> nodes;
  final List<Map<String, dynamic>> connections;
  final ValueChanged<Map<String, dynamic>> onNodeTap;

  static const _groupOrder = [
    'pv',
    'grid',
    'inverter',
    'protection',
    'busbar',
    'battery',
    'distribution',
    'other',
  ];

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth;
      final nodeWidth = (width - 38) / 2;
      const nodeHeight = 108.0;
      const rowGap = 34.0;
      final groups = <String, List<Map<String, dynamic>>>{};
      for (final node in nodes) {
        groups
            .putIfAbsent(_group(node['type']?.toString()), () => [])
            .add(node);
      }
      var rowOffset = 0;
      final positions = <String, Offset>{};
      final cards = <Widget>[];
      for (final groupName in _groupOrder) {
        final group = groups[groupName] ?? const <Map<String, dynamic>>[];
        final rows = (group.length / 2).ceil();
        for (var index = 0; index < group.length; index++) {
          final node = group[index];
          final column = index % 2;
          final row = rowOffset + index ~/ 2;
          final left = 6 + column * (nodeWidth + 14);
          final top = 6 + row * (nodeHeight + rowGap);
          final id = node['id']?.toString();
          if (id != null) {
            positions[id] = Offset(left + nodeWidth / 2, top + nodeHeight / 2);
          }
          cards.add(
            Positioned(
              left: left,
              top: top,
              width: nodeWidth,
              height: nodeHeight,
              child: _DiagramNodeCard(node: node, onTap: () => onNodeTap(node)),
            ),
          );
        }
        rowOffset += rows;
      }
      final height =
          (rowOffset == 0 ? 1 : rowOffset) * (nodeHeight + rowGap) + 12;

      return Container(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(20),
        ),
        child: SizedBox(
          width: width,
          height: height,
          child: Stack(
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: _ConnectionPainter(
                    connections: connections,
                    positions: positions,
                    colorScheme: Theme.of(context).colorScheme,
                  ),
                ),
              ),
              ...cards,
            ],
          ),
        ),
      );
    },
  );

  String _group(String? type) => switch (type) {
    'pv_array' || 'solar_module' => 'pv',
    'grid' || 'meter' || 'generator' => 'grid',
    'inverter' => 'inverter',
    'breaker' ||
    'fuse' ||
    'isolator' ||
    'surge_protector' ||
    'rcd' => 'protection',
    'busbar_positive' ||
    'busbar_negative' ||
    'busbar_ac' ||
    'busbar_dc_pair' ||
    'busbar_pe' => 'busbar',
    'dc_breaker_pair' => 'protection',
    'battery' || 'battery_bank' => 'battery',
    'distribution_board' || 'circuit' || 'load' => 'distribution',
    _ => 'other',
  };
}

class _ConnectionPainter extends CustomPainter {
  const _ConnectionPainter({
    required this.connections,
    required this.positions,
    required this.colorScheme,
  });

  final List<Map<String, dynamic>> connections;
  final Map<String, Offset> positions;
  final ColorScheme colorScheme;

  @override
  void paint(Canvas canvas, Size size) {
    for (final connection in connections) {
      final from = positions[connection['from']?.toString()];
      final to = positions[connection['to']?.toString()];
      if (from == null || to == null) {
        continue;
      }
      final color = _lineColor(connection['connection_type']?.toString());
      final paint = Paint()
        ..color = color.withValues(alpha: 0.65)
        ..strokeWidth = 2.5
        ..style = PaintingStyle.stroke;
      final path = Path()..moveTo(from.dx, from.dy);
      final controlY = (from.dy + to.dy) / 2;
      path.cubicTo(from.dx, controlY, to.dx, controlY, to.dx, to.dy);
      canvas.drawPath(path, paint);
    }
  }

  Color _lineColor(String? type) => switch (type) {
    'dc_positive' => const Color(0xFFBD5B42),
    'dc_negative' => const Color(0xFF52606E),
    'ac_phase' => AppTheme.orange,
    'ac_neutral' => const Color(0xFF557BA5),
    'pe' => AppTheme.green,
    'communication' => AppTheme.purple,
    _ => colorScheme.outline,
  };

  @override
  bool shouldRepaint(covariant _ConnectionPainter oldDelegate) =>
      oldDelegate.connections != connections ||
      oldDelegate.positions != positions ||
      oldDelegate.colorScheme != colorScheme;
}

class _DiagramNodeCard extends StatelessWidget {
  const _DiagramNodeCard({required this.node, required this.onTap});

  final Map<String, dynamic> node;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final label = node['label']?.toString() ?? 'Equipamento';
    final type = _humanType(node['type']?.toString());
    final properties = asJsonMap(node['properties']);
    final quantity = parseNumber(properties['quantity']);
    final voltage =
        parseNumber(properties['nominal_voltage_v']) ??
        parseNumber(properties['voltage_v']);
    final detail = [
      if (quantity != null && quantity > 1)
        '${formatValue(quantity, decimals: 0)} unidades',
      if (voltage != null) '${formatValue(voltage, decimals: 1)} V',
      if (properties['status'] != null)
        _localizedEquipmentStatus(properties['status']),
    ].join(' · ');
    return Material(
      color: Theme.of(context).cardTheme.color,
      borderRadius: BorderRadius.circular(17),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(17),
        child: Container(
          padding: const EdgeInsets.all(11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(17),
            border: Border.all(color: Theme.of(context).dividerColor),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: AppTheme.green.withValues(alpha: 0.1),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      _icon(node['type']?.toString()),
                      size: 15,
                      color: AppTheme.green,
                    ),
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      type,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 7),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 3),
              Text(
                detail.isEmpty ? 'Toque para ver detalhes' : detail,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }

  IconData _icon(String? type) => switch (type) {
    'pv_array' || 'solar_module' => Icons.wb_sunny_outlined,
    'grid' || 'meter' => Icons.electrical_services_outlined,
    'inverter' => Icons.bolt_rounded,
    'dc_breaker_pair' => Icons.toggle_on_outlined,
    'battery' || 'battery_bank' => Icons.battery_full_rounded,
    'distribution_board' || 'circuit' || 'load' => Icons.home_outlined,
    'busbar_positive' ||
    'busbar_negative' ||
    'busbar_ac' ||
    'busbar_pe' => Icons.linear_scale_rounded,
    _ => Icons.electrical_services_outlined,
  };
}

String _humanType(String? type) => switch (type) {
  'pv_array' => 'Arranjo solar',
  'solar_module' => 'Módulo solar',
  'grid' => 'Rede elétrica',
  'meter' => 'Medidor',
  'inverter' => 'Inversor',
  'battery' => 'Bateria',
  'battery_bank' => 'Banco de baterias',
  'breaker' => 'Disjuntor',
  'fuse' => 'Fusível',
  'isolator' => 'Seccionadora',
  'surge_protector' => 'Proteção contra surtos',
  'rcd' => 'Proteção diferencial',
  'busbar_positive' => 'Barramento positivo',
  'busbar_negative' => 'Barramento negativo',
  'busbar_ac' => 'Barramento CA',
  'busbar_pe' => 'Barramento de proteção',
  'busbar_dc_pair' => 'Barramento CC',
  'dc_breaker_pair' => 'Disjuntor CC bipolar',
  'distribution_board' => 'Quadro de distribuição',
  'circuit' => 'Circuito',
  'load' => 'Carga',
  'generator' => 'Gerador',
  _ => 'Componente',
};

class _ConnectionLegend extends StatelessWidget {
  const _ConnectionLegend();

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 12,
    runSpacing: 8,
    children: const [
      _LegendItem('Positivo CC', Color(0xFFBD5B42)),
      _LegendItem('Negativo CC', Color(0xFF52606E)),
      _LegendItem('Fase CA', AppTheme.orange),
      _LegendItem('Neutro', Color(0xFF557BA5)),
      _LegendItem('Terra', AppTheme.green),
      _LegendItem('Comunicação', AppTheme.purple),
    ],
  );
}

class _LegendItem extends StatelessWidget {
  const _LegendItem(this.label, this.color);

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 15,
        height: 3,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(5),
        ),
      ),
      const SizedBox(width: 5),
      Text(label, style: Theme.of(context).textTheme.bodySmall),
    ],
  );
}

class _ValidationSummary extends StatelessWidget {
  const _ValidationSummary({required this.validation});

  final Map<String, dynamic> validation;

  @override
  Widget build(BuildContext context) {
    final errors = asJsonMaps(validation['errors']);
    final warnings = asJsonMaps(validation['warnings']);
    final items = [...errors, ...warnings];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              validation['status'] == 'valid'
                  ? 'Verificação automática'
                  : 'O que falta confirmar',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 7),
            if (items.isEmpty)
              const Text(
                'O cadastro elétrico está incompleto. A ausência de alertas não significa que a instalação foi aprovada.',
              ),
            ...items
                .take(5)
                .map(
                  (item) => Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          errors.contains(item)
                              ? Icons.error_outline
                              : Icons.info_outline,
                          color: errors.contains(item)
                              ? Theme.of(context).colorScheme.error
                              : AppTheme.orange,
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            item['message']?.toString() ??
                                'Revisão técnica necessária.',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

class _QdlCircuitEditor extends ConsumerStatefulWidget {
  const _QdlCircuitEditor({
    required this.plantId,
    required this.board,
    required this.inverter,
    required this.topology,
    required this.layout,
  });

  final int plantId;
  final Map<String, dynamic> board;
  final Map<String, dynamic> inverter;
  final Map<String, dynamic> topology;
  final Map<String, dynamic> layout;

  @override
  ConsumerState<_QdlCircuitEditor> createState() => _QdlCircuitEditorState();
}

class _QdlCircuitEditorState extends ConsumerState<_QdlCircuitEditor> {
  late Map<String, dynamic> _topology;
  bool _dirty = false;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _topology = asJsonMap(jsonDecode(jsonEncode(widget.topology)));
  }

  List<Map<String, dynamic>> get _nodes => asJsonMaps(_topology['nodes']);

  List<Map<String, dynamic>> get _connections =>
      asJsonMaps(_topology['connections']);

  List<Map<String, dynamic>> get _circuits {
    final boardId = widget.board['id']?.toString();
    if (boardId == null) {
      return const [];
    }
    final connectedIds = _connections
        .where(
          (connection) =>
              connection['from']?.toString() == boardId ||
              connection['to']?.toString() == boardId,
        )
        .map(
          (connection) => connection['from']?.toString() == boardId
              ? connection['to']?.toString()
              : connection['from']?.toString(),
        )
        .whereType<String>()
        .toSet();

    return _nodes
        .where(
          (node) =>
              node['type'] == 'circuit' &&
              connectedIds.contains(node['id']?.toString()),
        )
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final outputVoltage = parseNumber(widget.inverter['ac_output_voltage']);
    final title = widget.board['label']?.toString() ?? 'Quadro de distribuição';
    final modelName =
        widget.inverter['nickname']?.toString().trim().isNotEmpty == true
        ? widget.inverter['nickname'].toString()
        : widget.inverter['name']?.toString() ?? 'Inversor';

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.88,
      minChildSize: 0.58,
      maxChildSize: 0.96,
      builder: (context, scrollController) => Column(
        children: [
          Expanded(
            child: ListView(
              controller: scrollController,
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
              children: [
                Text(title, style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 5),
                Text(
                  'Circuitos alimentados pela saída de corrente alternada do inversor $modelName.',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    StatusBadge(
                      label: outputVoltage == null
                          ? 'Tensão sem leitura atual'
                          : '${formatValue(outputVoltage, decimals: 1)} V medidos',
                      color: outputVoltage == null
                          ? AppTheme.orange
                          : AppTheme.green,
                    ),
                    StatusBadge(
                      label: _circuits.length == 1
                          ? '1 circuito'
                          : '${_circuits.length} circuitos',
                      color: AppTheme.purple,
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                SectionHeading(
                  'Circuitos cadastrados',
                  trailing: TextButton.icon(
                    onPressed: _saving ? null : () => _editCircuit(),
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Adicionar'),
                  ),
                ),
                if (_circuits.isEmpty)
                  const EmptyPanel(
                    title: 'Nenhum circuito cadastrado',
                    message: 'Adicione os circuitos deste quadro. Potência e corrente serão estimativas informadas por você.',
                    icon: Icons.electrical_services_outlined,
                  )
                else
                  ..._circuits.map(_circuitTile),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppTheme.orange.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: const Text(
                    'A tensão vem da leitura do inversor. O consumo total do inversor não permite medir cada circuito separadamente; os valores cadastrados são estimativas.',
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: FilledButton.icon(
                onPressed: !_dirty || _saving ? null : _save,
                icon: _saving
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.save_outlined),
                label: Text(_saving ? 'Salvando…' : 'Salvar alterações'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _circuitTile(Map<String, dynamic> circuit) {
    final properties = asJsonMap(circuit['properties']);
    final number = properties['circuit_number']?.toString() ?? 'Circuito';
    final power = parseNumber(properties['installed_power_w']);
    final current = parseNumber(properties['average_current_a']);
    final breaker = parseNumber(properties['breaker_rating_a']);
    final interruptCapacity = parseNumber(
      properties['breaker_interrupting_capacity_ka'],
    );

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '$number · ${circuit['label'] ?? 'Circuito'}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  tooltip: 'Editar circuito',
                  onPressed: _saving ? null : () => _editCircuit(circuit),
                  icon: const Icon(Icons.edit_outlined),
                ),
                IconButton(
                  tooltip: 'Remover circuito',
                  onPressed: _saving ? null : () => _removeCircuit(circuit),
                  icon: Icon(
                    Icons.delete_outline_rounded,
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 7,
              runSpacing: 7,
              children: [
                StatusBadge(
                  label: power == null
                      ? 'Potência não informada'
                      : formatPower(power),
                  color: AppTheme.orange,
                ),
                if (current != null)
                  StatusBadge(
                    label: '${formatValue(current, decimals: 1)} A estimados',
                    color: AppTheme.purple,
                  ),
                if (breaker != null)
                  StatusBadge(
                    label: 'Disjuntor ${formatValue(breaker, decimals: 0)} A',
                    color: AppTheme.green,
                  ),
                if (interruptCapacity != null)
                  StatusBadge(
                    label:
                        'Interrupção ${formatValue(interruptCapacity * 1000, decimals: 0)} A',
                    color: const Color(0xFF536C78),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'A tensão é compartilhada da leitura do inversor; não há medição individual deste circuito.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _editCircuit([Map<String, dynamic>? circuit]) async {
    final properties = asJsonMap(circuit?['properties']);
    final initialNumber = circuit == null
        ? _nextCircuitNumber()
        : properties['circuit_number']?.toString() ?? '';
    final result = await showModalBottomSheet<Map<String, Object?>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => _CircuitFormSheet(
        circuit: circuit,
        properties: properties,
        initialNumber: initialNumber,
        outputVoltage: parseNumber(widget.inverter['ac_output_voltage']),
      ),
    );
    if (result == null || !mounted) {
      return;
    }

    final number = result['circuit_number']?.toString().trim() ?? '';
    final duplicate = _circuits.any((item) {
      if (item['id'] == circuit?['id']) {
        return false;
      }
      return asJsonMap(
            item['properties'],
          )['circuit_number']?.toString().trim().toUpperCase() ==
          number.toUpperCase();
    });
    if (duplicate) {
      setState(() => _error = 'Esse número já está sendo usado neste quadro.');
      return;
    }

    final currentNodes = _nodes;
    final currentConnections = _connections;
    final boardId = widget.board['id']?.toString();
    if (boardId == null) {
      return;
    }
    final circuitId =
        circuit?['id']?.toString() ??
        'mobile-circuit-${DateTime.now().microsecondsSinceEpoch}';
    final outputVoltage = parseNumber(widget.inverter['ac_output_voltage']);
    final timestamp = parseNumber(widget.inverter['timestamp']);
    final boardProperties = asJsonMap(widget.board['properties']);
    final interruptingCapacityA = parseNumber(
      result['breaker_interrupting_capacity_a'],
    );
    final nextProperties = <String, dynamic>{
      ...properties,
      'inverter_id': int.tryParse('${widget.inverter['id']}'),
      'circuit_number': number,
      'phase_count': boardProperties['phase_count'],
      'installed_power_w': result['installed_power_w'],
      'average_current_a': result['average_current_a'],
      'breaker_rating_a': result['breaker_rating_a'],
      'breaker_interrupting_capacity_ka':
          interruptingCapacityA != null && interruptingCapacityA > 0
          ? interruptingCapacityA / 1000
          : null,
    };
    if (outputVoltage != null && outputVoltage > 0) {
      nextProperties['voltage_v'] = outputVoltage;
      nextProperties['voltage_source'] = 'inverter_telemetry';
      if (timestamp != null && timestamp >= 0) {
        nextProperties['voltage_captured_at_epoch'] = timestamp.round();
      }
    } else {
      nextProperties.remove('voltage_v');
      nextProperties.remove('voltage_source');
      nextProperties.remove('voltage_captured_at_epoch');
    }
    nextProperties.removeWhere((key, value) => value == null);
    final nextCircuit = <String, dynamic>{
      'id': circuitId,
      'type': 'circuit',
      'label': result['label'],
      'catalog_id': circuit?['catalog_id'],
      'properties': nextProperties,
    };
    final nodes =
        currentNodes
            .where((item) => item['id'] != circuitId)
            .toList(growable: true)
          ..add(nextCircuit);
    final connections = currentConnections
        .where((item) => item['from'] != circuitId && item['to'] != circuitId)
        .toList(growable: true);
    connections.add({
      'id': 'mobile-qdl-link-${DateTime.now().microsecondsSinceEpoch}',
      'from': boardId,
      'to': circuitId,
      'connection_type': 'ac_phase',
      'from_port_type': 'ac_phase',
      'to_port_type': 'ac_phase',
      'cable': <String, Object?>{},
    });

    setState(() {
      _topology = {..._topology, 'nodes': nodes, 'connections': connections};
      _dirty = true;
      _error = null;
    });
  }

  void _removeCircuit(Map<String, dynamic> circuit) {
    final id = circuit['id']?.toString();
    if (id == null) {
      return;
    }
    setState(() {
      _topology = {
        ..._topology,
        'nodes': _nodes.where((node) => node['id'] != id).toList(),
        'connections': _connections
            .where(
              (connection) =>
                  connection['from'] != id && connection['to'] != id,
            )
            .toList(),
      };
      _dirty = true;
      _error = null;
    });
  }

  String _nextCircuitNumber() {
    final used = _circuits
        .map(
          (circuit) => asJsonMap(
            circuit['properties'],
          )['circuit_number']?.toString().toUpperCase(),
        )
        .whereType<String>()
        .toSet();
    var index = 1;
    while (used.contains('C${index.toString().padLeft(2, '0')}')) {
      index++;
    }
    return 'C${index.toString().padLeft(2, '0')}';
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(apiClientProvider)
          .saveElectricalDiagramDraft(widget.plantId, _topology, widget.layout);
      ref.invalidate(diagramProvider(widget.plantId));
      if (mounted) {
        Navigator.of(context).pop();
      }
    } on DioException catch (error) {
      final statusCode = error.response?.statusCode;
      final responseBody = error.response?.data;
      final serverMessage = responseBody is Map
          ? responseBody['message']?.toString()
          : null;
      setState(() {
        _error = statusCode == 403
            ? 'Entre novamente para autorizar a edição deste diagrama.'
            : serverMessage ??
                  'Não foi possível salvar os circuitos. Tente novamente.';
      });
    } catch (_) {
      setState(
        () => _error = 'Não foi possível salvar os circuitos. Tente novamente.',
      );
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }
}

class _CircuitFormSheet extends StatefulWidget {
  const _CircuitFormSheet({
    required this.circuit,
    required this.properties,
    required this.initialNumber,
    required this.outputVoltage,
  });

  final Map<String, dynamic>? circuit;
  final Map<String, dynamic> properties;
  final String initialNumber;
  final double? outputVoltage;

  @override
  State<_CircuitFormSheet> createState() => _CircuitFormSheetState();
}

class _CircuitFormSheetState extends State<_CircuitFormSheet> {
  late final TextEditingController _number;
  late final TextEditingController _name;
  late final TextEditingController _power;
  late final TextEditingController _current;
  late final TextEditingController _breaker;
  late final TextEditingController _interrupt;

  @override
  void initState() {
    super.initState();
    _number = TextEditingController(text: widget.initialNumber);
    _name = TextEditingController(text: widget.circuit?['label']?.toString());
    _power = _controller('installed_power_w');
    _current = _controller('average_current_a');
    _breaker = _controller('breaker_rating_a');
    final interruptKa = parseNumber(
      widget.properties['breaker_interrupting_capacity_ka'],
    );
    _interrupt = TextEditingController(
      text: interruptKa == null
          ? ''
          : formatValue(interruptKa * 1000, decimals: 0),
    );
  }

  TextEditingController _controller(String key) =>
      TextEditingController(text: widget.properties[key]?.toString() ?? '');

  @override
  void dispose() {
    _number.dispose();
    _name.dispose();
    _power.dispose();
    _current.dispose();
    _breaker.dispose();
    _interrupt.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(
      left: 20,
      right: 20,
      top: 12,
      bottom: MediaQuery.viewInsetsOf(context).bottom + 20,
    ),
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.circuit == null ? 'Novo circuito' : 'Editar circuito',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 6),
          Text(
            'Os valores de potência e corrente são estimativas do circuito.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 14),
          Wrap(
            children: [
              StatusBadge(
                label: widget.outputVoltage == null
                    ? 'Tensão sem leitura atual'
                    : '${formatValue(widget.outputVoltage, decimals: 1)} V medidos no inversor',
                color: widget.outputVoltage == null
                    ? AppTheme.orange
                    : AppTheme.green,
              ),
            ],
          ),
          const SizedBox(height: 14),
          _field(_number, 'Número', hint: 'Ex.: C01'),
          _field(_name, 'Nome', hint: 'Ex.: Iluminação'),
          _field(_power, 'Potência estimada (W)', decimal: true, suffix: 'W'),
          _field(
            _current,
            'Corrente média estimada (A)',
            decimal: true,
            suffix: 'A',
          ),
          _field(
            _breaker,
            'Corrente nominal do disjuntor (A)',
            decimal: true,
            suffix: 'A',
          ),
          _field(
            _interrupt,
            'Capacidade de interrupção (A)',
            decimal: true,
            suffix: 'A',
          ),
          const SizedBox(height: 6),
          FilledButton(
            onPressed: _submit,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(50),
            ),
            child: const Text('Concluir'),
          ),
        ],
      ),
    ),
  );

  Widget _field(
    TextEditingController controller,
    String label, {
    String? hint,
    String? suffix,
    bool decimal = false,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextField(
      controller: controller,
      keyboardType: decimal
          ? const TextInputType.numberWithOptions(decimal: true)
          : TextInputType.text,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        suffixText: suffix,
      ),
    ),
  );

  double? _numberValue(TextEditingController controller) =>
      double.tryParse(controller.text.trim().replaceAll(',', '.'));

  void _submit() {
    final number = _number.text.trim();
    final name = _name.text.trim();
    if (number.isEmpty || name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Informe o número e o nome do circuito.')),
      );
      return;
    }
    Navigator.of(context).pop(<String, Object?>{
      'circuit_number': number,
      'label': name,
      'installed_power_w': _numberValue(_power),
      'average_current_a': _numberValue(_current),
      'breaker_rating_a': _numberValue(_breaker),
      'breaker_interrupting_capacity_a': _numberValue(_interrupt),
    });
  }
}
