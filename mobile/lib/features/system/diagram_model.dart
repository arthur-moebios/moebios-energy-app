import '../../shared/formatters.dart';

(List<Map<String, dynamic>>, List<Map<String, dynamic>>) componentForInverter(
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

  return collapseDcComponents(diagramNodes, diagramConnections);
}

(List<Map<String, dynamic>>, List<Map<String, dynamic>>) collapseDcComponents(
  List<Map<String, dynamic>> nodes,
  List<Map<String, dynamic>> connections,
) {
  final replacements = <String, Map<String, dynamic>>{};
  final composites = <Map<String, dynamic>>[];
  final hiddenIds = <String>{};

  final busbarGroups = <String, List<Map<String, dynamic>>>{};
  for (final node in nodes.where(
    (node) =>
        node['type'] == 'busbar_positive' || node['type'] == 'busbar_negative',
  )) {
    final properties = asJsonMap(node['properties']);
    final key = '${properties['bus_code']}';
    busbarGroups.putIfAbsent(key, () => []).add(node);
  }
  for (final group in busbarGroups.values) {
    final hasPositive = group.any((node) => node['type'] == 'busbar_positive');
    final hasNegative = group.any((node) => node['type'] == 'busbar_negative');
    if (!hasPositive || !hasNegative) {
      continue;
    }
    final firstProperties = asJsonMap(group.first['properties']);
    final visualNode = <String, dynamic>{
      'id': 'mobile-dc-bus-${firstProperties['bus_code']}',
      'type': 'busbar_dc_pair',
      'label': 'Barramento de cobre da bateria',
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
      'label': 'Disjuntor da bateria (dois polos)',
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

List<Map<String, dynamic>> circuitsForBoard(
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
