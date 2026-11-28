import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../shared/formatters.dart';
import 'system_format.dart';

/// The drawing of what is wired to one inverter: a card for each item, in rows
/// by kind (placas, rede, inversor, proteção, barramento, bateria), and a line
/// between the ones that are connected. A card is as tall as its words need,
/// so a name is never cut; the lines are drawn from where the cards ended up.
class ElectricalMap extends StatefulWidget {
  const ElectricalMap({
    super.key,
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

  static String groupOf(String? type) => switch (type) {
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

  @override
  State<ElectricalMap> createState() => _ElectricalMapState();
}

class _ElectricalMapState extends State<ElectricalMap> {
  final _host = GlobalKey();
  final _anchors = <String, GlobalKey>{};

  GlobalKey _anchor(String id) => _anchors.putIfAbsent(id, GlobalKey.new);

  @override
  Widget build(BuildContext context) {
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final node in widget.nodes) {
      groups
          .putIfAbsent(
            ElectricalMap.groupOf(node['type']?.toString()),
            () => [],
          )
          .add(node);
    }
    Widget card(Map<String, dynamic> node) {
      final id = node['id']?.toString();
      final view = DiagramNodeCard(
        node: node,
        onTap: () => widget.onNodeTap(node),
      );
      return id == null ? view : KeyedSubtree(key: _anchor(id), child: view);
    }

    final rows = <Widget>[];
    for (final name in ElectricalMap._groupOrder) {
      final group = groups[name] ?? const <Map<String, dynamic>>[];
      // One item takes the whole row; several go two by two.
      for (var i = 0; i < group.length; i += group.length == 1 ? 1 : 2) {
        final pair = group.skip(i).take(group.length == 1 ? 1 : 2).toList();
        rows.add(
          pair.length == 1
              ? card(pair.first)
              : IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: card(pair[0])),
                      const SizedBox(width: 12),
                      Expanded(child: card(pair[1])),
                    ],
                  ),
                ),
        );
      }
    }
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(20),
      ),
      padding: const EdgeInsets.all(10),
      child: Stack(
        key: _host,
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: ConnectionPainter(
                connections: widget.connections,
                anchors: _anchors,
                host: _host,
                colorScheme: colorScheme,
              ),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < rows.length; i++) ...[
                if (i > 0) const SizedBox(height: 30),
                rows[i],
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// A line between two connected cards, from the middle of one to the middle of
/// the other, in the color of what the wire carries.
class ConnectionPainter extends CustomPainter {
  const ConnectionPainter({
    required this.connections,
    required this.anchors,
    required this.host,
    required this.colorScheme,
  });

  final List<Map<String, dynamic>> connections;

  /// The card of each node, by its id.
  final Map<String, GlobalKey> anchors;

  /// The box the lines are drawn in.
  final GlobalKey host;
  final ColorScheme colorScheme;

  Offset? _center(String? id, RenderBox hostBox) {
    final context = id == null ? null : anchors[id]?.currentContext;
    final box = context?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) {
      return null;
    }
    return hostBox.globalToLocal(
      box.localToGlobal(box.size.center(Offset.zero)),
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final hostBox = host.currentContext?.findRenderObject();
    if (hostBox is! RenderBox || !hostBox.attached) {
      return;
    }
    for (final connection in connections) {
      final from = _center(connection['from']?.toString(), hostBox);
      final to = _center(connection['to']?.toString(), hostBox);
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

  // The cards move with the words in them, so the lines are drawn again.
  @override
  bool shouldRepaint(covariant ConnectionPainter oldDelegate) => true;
}

class DiagramNodeCard extends StatelessWidget {
  const DiagramNodeCard({required this.node, required this.onTap, super.key});

  final Map<String, dynamic> node;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final label = node['label']?.toString() ?? 'Equipamento';
    final type = humanNodeType(node['type']?.toString());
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
        localizedEquipmentStatus(properties['status']),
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
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 7),
              Text(
                label,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 3),
              Text(
                detail.isEmpty ? 'Toque para ver detalhes' : detail,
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

String humanNodeType(String? type) => switch (type) {
  'pv_array' => 'Grupo de placas',
  'solar_module' => 'Placa solar',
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
  'busbar_ac' => 'Barramento da casa',
  'busbar_pe' => 'Barramento de proteção',
  'busbar_dc_pair' => 'Barramento da bateria',
  'dc_breaker_pair' => 'Disjuntor da bateria',
  'distribution_board' => 'Quadro de distribuição',
  'circuit' => 'Circuito',
  'load' => 'Carga',
  'generator' => 'Gerador',
  _ => 'Componente',
};

class ConnectionLegend extends StatelessWidget {
  const ConnectionLegend({super.key});

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 12,
    runSpacing: 8,
    children: const [
      LegendItem('Positivo (bateria e placas)', Color(0xFFBD5B42)),
      LegendItem('Negativo (bateria e placas)', Color(0xFF52606E)),
      LegendItem('Fase (casa e rede)', AppTheme.orange),
      LegendItem('Neutro', Color(0xFF557BA5)),
      LegendItem('Terra', AppTheme.green),
      LegendItem('Comunicação', AppTheme.purple),
    ],
  );
}

class LegendItem extends StatelessWidget {
  const LegendItem(this.label, this.color, {super.key});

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
      Flexible(
        child: Text(label, style: Theme.of(context).textTheme.bodySmall),
      ),
    ],
  );
}
