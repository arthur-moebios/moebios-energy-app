import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../shared/app_widgets.dart';
import '../../shared/formatters.dart';
import 'board_card.dart';
import 'circuit_editor.dart';
import 'diagram_map.dart';
import 'diagram_model.dart';
import 'inverter_chooser.dart';
import 'node_details.dart';
import 'system_format.dart';

/// "Diagrama": what is wired to the inverter, the board of the house with its
/// circuits and what the check of the diagram found. One inverter at a time.
class DiagramTab extends StatelessWidget {
  const DiagramTab({
    required this.plantId,
    required this.inverters,
    required this.inverterId,
    required this.onInverter,
    required this.diagram,
    required this.onRetry,
    this.onlyGridInverters = false,
    super.key,
  });

  final int plantId;
  final List<Map<String, dynamic>> inverters;
  final int? inverterId;
  final ValueChanged<int> onInverter;
  final AsyncValue<Map<String, dynamic>> diagram;
  final VoidCallback onRetry;

  /// The plant has inverters that only feed the grid, and no other.
  final bool onlyGridInverters;

  @override
  Widget build(BuildContext context) {
    final chosen = inverterId;
    if (inverters.isEmpty || chosen == null) {
      return EmptyPanel(
        title: onlyGridInverters
            ? 'Ainda não há diagrama para esta planta'
            : 'Sem inversores nesta planta',
        message: onlyGridInverters
            ? 'Esta planta só tem inversor ligado à rede, sem bateria. O '
                  'diagrama aparece aqui quando houver um inversor com bateria.'
            : 'O diagrama aparecerá depois que houver um inversor cadastrado.',
        icon: Icons.schema_outlined,
      );
    }
    final inverter = inverters.firstWhere(
      (item) => '${item['id']}' == '$chosen',
      orElse: () => inverters.first,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InverterChooser(
          inverters: inverters,
          inverterId: chosen,
          onChanged: onInverter,
        ),
        diagram.when(
          loading: () => const LoadingPanel(),
          error: (error, stackTrace) =>
              ErrorPanel(error: error, onRetry: onRetry),
          data: (data) => _content(context, data, inverter, chosen),
        ),
      ],
    );
  }

  Widget _content(
    BuildContext context,
    Map<String, dynamic> diagramData,
    Map<String, dynamic> inverter,
    int inverterId,
  ) {
    final draft = asJsonMap(diagramData['draft']);
    final topology = asJsonMap(draft['topology']);
    final layout = asJsonMap(draft['layout']);
    final allNodes = asJsonMaps(topology['nodes']);
    final allConnections = asJsonMaps(topology['connections']);
    final component = componentForInverter(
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
        : circuitsForBoard(board, allNodes, allConnections);
    final validation = asJsonMap(draft['validation']);
    final name = inverterDisplayName(inverter);
    final valid = validation['status'] == 'valid';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeading(
          'Diagrama elétrico',
          trailing: StatusBadge(
            label: valid ? 'Sem bloqueios' : 'Em revisão',
            color: valid ? AppTheme.green : AppTheme.orange,
          ),
        ),
        if (nodes.isEmpty)
          const EmptyPanel(
            title: 'Diagrama ainda não associado',
            message:
                'Não há um diagrama cadastrado para este inversor. A '
                'instalação continua sendo monitorada pelas leituras '
                'disponíveis.',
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
                          name,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Text(
                    'Placas, rede e bateria ligadas a este inversor. Toque em '
                    'um item para ver os detalhes.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 14),
                  ElectricalMap(
                    nodes: nodes,
                    connections: connections,
                    onNodeTap: (node) => showNodeDetails(context, node),
                  ),
                  const SizedBox(height: 12),
                  const ConnectionLegend(),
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
            DistributionBoardCard(
              board: board,
              circuits: boardCircuits,
              inverter: inverter,
              onTap: () => openQdlEditor(
                context,
                plantId: plantId,
                board: board,
                inverter: inverter,
                topology: topology,
                layout: layout,
              ),
            ),
          ],
          if (!valid || asJsonMaps(validation['warnings']).isNotEmpty) ...[
            const SizedBox(height: 12),
            ValidationSummary(validation: validation),
          ],
        ],
      ],
    );
  }
}
