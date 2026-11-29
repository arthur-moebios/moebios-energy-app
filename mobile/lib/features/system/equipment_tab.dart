import 'package:flutter/material.dart';

import 'equipment_facts.dart';
import 'registration_form.dart';
import 'registration_sheets.dart';
import 'system_style.dart';

/// "Equipamentos": one card for each inverter, with what is installed and what
/// is still to register, as a chain: Placas → Inversor → Bateria → Casa. An
/// inverter that only feeds the grid has its own chain, with no battery.
///
/// With a [plantId], each inverter can have its panels, its battery and its
/// name and model registered or changed from here.
class EquipmentTab extends StatelessWidget {
  const EquipmentTab({
    required this.inverters,
    required this.gridDevices,
    required this.now,
    required this.onOpenReports,
    this.needsPlant = false,
    this.plantId,
    this.catalog,
    super.key,
  });

  final List<Map<String, dynamic>> inverters;
  final List<Map<String, dynamic>> gridDevices;
  final DateTime now;
  final VoidCallback onOpenReports;
  final bool needsPlant;
  final int? plantId;

  /// `equipment_catalog` of the dashboard, where the battery models are.
  final Object? catalog;

  @override
  Widget build(BuildContext context) {
    if (inverters.isEmpty && gridDevices.isEmpty) {
      return SystemEmpty(
        icon: Icons.electrical_services_outlined,
        title: needsPlant ? 'Escolha uma planta' : 'Nenhum equipamento ainda',
        text: needsPlant
            ? 'Selecione a planta no menu acima para ver o que está instalado.'
            : 'Quando um inversor for vinculado à sua instalação, ele aparece '
                  'aqui com as placas e a bateria cadastradas.',
      );
    }
    return Column(
      key: const ValueKey('system-equipment'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final inverter in inverters) ...[
          InverterEquipmentCard(
            key: ValueKey('equipment-${inverter['id']}'),
            facts: inverterFacts(inverter, now),
            onOpenReports: onOpenReports,
            onRegister: plantId == null
                ? null
                : (kind) => openRegistration(
                    context,
                    kind: kind,
                    plantId: plantId!,
                    inverter: inverter,
                    batteryModels: batteryModelsOf(catalog),
                  ),
          ),
          const SizedBox(height: 14),
        ],
        for (final device in gridDevices) ...[
          GridEquipmentCard(
            key: ValueKey('equipment-grid-${device['id']}'),
            facts: gridDeviceFacts(device, now),
          ),
          const SizedBox(height: 14),
        ],
      ],
    );
  }
}

/// The empty state: no equipment yet, or no plant chosen yet.
class SystemEmpty extends StatelessWidget {
  const SystemEmpty({
    required this.icon,
    required this.title,
    required this.text,
    super.key,
  });

  final IconData icon;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = SystemColors.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 26, 18, 26),
        child: Column(
          children: [
            Icon(icon, size: 38, color: colors.inverter),
            const SizedBox(height: 10),
            Text(
              title,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            Text(
              text,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class InverterEquipmentCard extends StatelessWidget {
  const InverterEquipmentCard({
    required this.facts,
    required this.onOpenReports,
    this.onRegister,
    super.key,
  });

  final EquipmentFacts facts;
  final VoidCallback onOpenReports;

  /// Opens the form to register the panels, the battery or the name and model.
  /// Without it the card only shows.
  final ValueChanged<RegistrationKind>? onRegister;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          EquipmentHead(
            name: facts.name,
            subtitle: facts.model ?? 'Modelo não informado',
            photo: facts.photo,
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [for (final chip in facts.chips) SystemChip(chip)],
          ),
          const SizedBox(height: 14),
          EquipmentChain(
            nodes: facts.chain,
            direction: facts.direction,
            onOpenReports: onOpenReports,
            onRegister: onRegister,
          ),
        ],
      ),
    ),
  );
}

/// The picture (or a plain icon), the name and the model. A name is never cut.
class EquipmentHead extends StatelessWidget {
  const EquipmentHead({
    required this.name,
    required this.subtitle,
    required this.photo,
    super.key,
  });

  final String name;
  final String subtitle;
  final String? photo;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = SystemColors.of(context);
    final icon = Icon(
      Icons.electrical_services_outlined,
      size: 32,
      color: colors.inverter,
    );
    return Row(
      children: [
        Container(
          width: 64,
          height: 64,
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: theme.dividerColor),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [colors.photoFrom, colors.photoTo],
            ),
          ),
          child: photo == null
              ? icon
              : Image.asset(
                  photo!,
                  fit: BoxFit.contain,
                  excludeFromSemantics: true,
                  errorBuilder: (context, error, stack) => icon,
                ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(
                  name,
                  style: const TextStyle(
                    fontSize: 20,
                    height: 1.2,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
              if (subtitle.isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 13,
                    height: 1.4,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// The steps one under the other, each joined to the next by a dashed arrow.
class EquipmentChain extends StatelessWidget {
  const EquipmentChain({
    required this.nodes,
    required this.direction,
    required this.onOpenReports,
    this.onRegister,
    super.key,
  });

  final List<ChainNode> nodes;
  final BatteryDirection direction;
  final VoidCallback onOpenReports;
  final ValueChanged<RegistrationKind>? onRegister;

  /// "Cadastrar placas" while there are none, "Alterar placas" after.
  Widget? _registerButton(ChainNode node) {
    final register = onRegister;
    if (register == null) {
      return null;
    }
    final (kind, noun) = switch (node.kind) {
      NodeKind.sun => (RegistrationKind.panels, 'placas'),
      NodeKind.inverter => (RegistrationKind.identity, 'nome e modelo'),
      NodeKind.battery => (RegistrationKind.battery, 'bateria'),
      _ => (null, ''),
    };
    if (kind == null) {
      return null;
    }
    final adding = node.missing != null;
    final label = Text('${adding ? 'Cadastrar' : 'Alterar'} $noun');
    final style = (adding ? FilledButton.styleFrom : OutlinedButton.styleFrom)(
      minimumSize: const Size(0, 44),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
    );
    final key = ValueKey('register-${kind.name}');
    return Align(
      alignment: Alignment.centerLeft,
      child: adding
          ? FilledButton.icon(
              key: key,
              onPressed: () => register(kind),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: label,
              style: style,
            )
          : OutlinedButton.icon(
              key: key,
              onPressed: () => register(kind),
              icon: const Icon(Icons.edit_outlined, size: 18),
              label: label,
              style: style,
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = SystemColors.of(context);
    final children = <Widget>[];
    for (var i = 0; i < nodes.length; i++) {
      final node = nodes[i];
      if (i > 0) {
        final before = nodes[i - 1];
        // The battery takes energy: the arrow into it is green. It gives
        // energy: the arrow out of it is red.
        final color = switch ((before.kind, node.kind)) {
          (_, NodeKind.battery) when direction == BatteryDirection.charging =>
            colors.charging,
          (NodeKind.battery, _)
              when direction == BatteryDirection.discharging =>
            colors.discharging,
          _ => colors.of(before.kind).link,
        };
        children.add(ChainLink(color: color));
      }
      children.add(
        ChainNodeView(
          node: node,
          direction: direction,
          action: node.kind == NodeKind.house
              ? OutlinedButton.icon(
                  onPressed: onOpenReports,
                  icon: const Icon(Icons.bar_chart_rounded, size: 18),
                  label: const Text('Ver relatórios'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(13),
                    ),
                  ),
                )
              : _registerButton(node),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }
}

/// A dashed arrow down, under the middle of the round icon.
class ChainLink extends StatelessWidget {
  const ChainLink({required this.color, super.key});

  final Color color;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: ExcludeSemantics(
      child: SizedBox(
        width: 48,
        height: 22,
        child: CustomPaint(painter: _LinkPainter(color)),
      ),
    ),
  );
}

class _LinkPainter extends CustomPainter {
  const _LinkPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.butt;
    final x = size.width / 2;
    for (var y = 0.0; y < size.height - 7; y += 6) {
      canvas.drawLine(
        Offset(x, y),
        Offset(x, (y + 3.5).clamp(0, size.height - 7)),
        paint,
      );
    }
    canvas.drawPath(
      Path()
        ..moveTo(x - 5, size.height - 7)
        ..lineTo(x + 5, size.height - 7)
        ..lineTo(x, size.height)
        ..close(),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(covariant _LinkPainter oldDelegate) =>
      oldDelegate.color != color;
}

class ChainNodeView extends StatelessWidget {
  const ChainNodeView({
    required this.node,
    required this.direction,
    this.action,
    super.key,
  });

  final ChainNode node;
  final BatteryDirection direction;
  final Widget? action;

  IconData get _icon => switch (node.kind) {
    NodeKind.sun => Icons.solar_power_outlined,
    NodeKind.inverter => Icons.bolt_rounded,
    NodeKind.battery => Icons.battery_full_rounded,
    NodeKind.house => Icons.home_outlined,
    NodeKind.grid => Icons.electrical_services_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = SystemColors.of(context);
    final kind = colors.of(node.kind);
    final run = colors.sunRest;
    final missing = node.missing != null;
    final alert = node.alert != null;
    final muted = theme.colorScheme.onSurfaceVariant;
    final batteryInk = colors.batteryColor(direction);
    final tile = Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(
        color: missing
            ? theme.colorScheme.surface
            : alert
            ? colors.badSoft
            : kind.soft,
        borderRadius: BorderRadius.circular(15),
        border: missing ? Border.all(color: run.warnBorder) : null,
      ),
      child: Icon(
        _icon,
        size: 28,
        color: missing
            ? run.warn.withValues(alpha: 0.7)
            : alert
            ? colors.bad
            : kind.ink,
      ),
    );
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          node.label.toUpperCase(),
          style: TextStyle(
            fontSize: 11,
            height: 1.3,
            fontWeight: FontWeight.w700,
            letterSpacing: 1,
            color: muted,
          ),
        ),
        if (missing) ...[
          const SizedBox(height: 2),
          Text(
            node.missing!.title,
            style: TextStyle(
              fontSize: 17,
              height: 1.2,
              fontWeight: FontWeight.w600,
              color: run.warn,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            node.missing!.text,
            style: TextStyle(
              fontSize: 13.5,
              height: 1.5,
              color: run.warn.withValues(alpha: 0.9),
            ),
          ),
        ] else ...[
          if (node.value != null) ...[
            const SizedBox(height: 2),
            node.modelValue
                ? Text(
                    node.value!,
                    style: const TextStyle(
                      fontSize: 16,
                      height: 1.3,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.2,
                    ),
                  )
                : Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(text: node.value),
                        if (node.unit != null)
                          TextSpan(
                            text: ' ${node.unit}',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                              letterSpacing: 0,
                              color: muted,
                            ),
                          ),
                      ],
                    ),
                    style: const TextStyle(
                      fontSize: 22,
                      height: 1.2,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.4,
                    ),
                  ),
          ],
          for (final line in node.lines)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: MarkedText(
                line,
                style: TextStyle(fontSize: 13, height: 1.5, color: muted),
              ),
            ),
          if (node.meter != null) ...[
            const SizedBox(height: 8),
            ChargeMeter(percent: node.meter!, color: batteryInk),
          ],
          if (node.charge != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: MarkedText(
                node.charge!,
                style: TextStyle(fontSize: 12.5, height: 1.4, color: muted),
                boldColor: direction == BatteryDirection.discharging
                    ? colors.report.batteryInk
                    : colors.chargeInk,
              ),
            ),
          if (node.now.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 7),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: run.soft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final line in node.now)
                      MarkedText(
                        line,
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.5,
                          color: muted,
                        ),
                      ),
                  ],
                ),
              ),
            ),
        ],
        if (alert)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Icon(
                    Icons.warning_amber_rounded,
                    size: 17,
                    color: colors.bad,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: MarkedText(
                    node.alert!,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.5,
                      color: colors.bad,
                    ),
                    boldColor: colors.bad,
                  ),
                ),
              ],
            ),
          ),
        if (action != null)
          Padding(padding: const EdgeInsets.only(top: 12), child: action),
      ],
    );
    final row = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        tile,
        const SizedBox(width: 13),
        Expanded(child: body),
      ],
    );
    final framed = missing || alert;
    return Semantics(
      container: true,
      label: node.label,
      child: framed
          ? CustomPaint(
              painter: missing
                  ? _DashedBox(run.warnBorder, run.warnSoft)
                  : _SolidBox(colors.badBorder, colors.badSoft),
              child: Padding(padding: const EdgeInsets.all(12), child: row),
            )
          : Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: row,
            ),
    );
  }
}

/// The bar under the battery: how full it is, in the color of what it does.
class ChargeMeter extends StatelessWidget {
  const ChargeMeter({required this.percent, required this.color, super.key});

  final double percent;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final colors = SystemColors.of(context);
    return Semantics(
      label: 'Carga da bateria',
      value: '${percent.round()}%',
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 240),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: SizedBox(
            width: double.infinity,
            height: 8,
            child: Stack(
              children: [
                Positioned.fill(child: ColoredBox(color: colors.track)),
                Positioned.fill(
                  child: FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: (percent / 100).clamp(0, 1),
                    child: ColoredBox(color: color),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SolidBox extends CustomPainter {
  const _SolidBox(this.border, this.fill);

  final Color border;
  final Color fill;

  @override
  void paint(Canvas canvas, Size size) {
    final box = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(16),
    );
    canvas.drawRRect(box, Paint()..color = fill);
    canvas.drawRRect(
      box.deflate(0.5),
      Paint()
        ..color = border
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
  }

  @override
  bool shouldRepaint(covariant _SolidBox oldDelegate) =>
      oldDelegate.border != border || oldDelegate.fill != fill;
}

/// What is still to register: an amber box with a dashed edge.
class _DashedBox extends CustomPainter {
  const _DashedBox(this.border, this.fill);

  final Color border;
  final Color fill;

  @override
  void paint(Canvas canvas, Size size) {
    final box = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(16),
    );
    canvas.drawRRect(box, Paint()..color = fill);
    final path = Path()..addRRect(box.deflate(0.5));
    final paint = Paint()
      ..color = border
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    for (final metric in path.computeMetrics()) {
      var at = 0.0;
      while (at < metric.length) {
        canvas.drawPath(metric.extractPath(at, at + 5), paint);
        at += 8;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedBox oldDelegate) =>
      oldDelegate.border != border || oldDelegate.fill != fill;
}

/// An inverter that feeds the grid, with no battery: Placas → Inversor → Rede
/// elétrica, and what it generated.
class GridEquipmentCard extends StatelessWidget {
  const GridEquipmentCard({required this.facts, super.key});

  final GridDeviceFacts facts;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = SystemColors.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    Widget step(NodeKind kind, IconData icon, String label, String text) {
      final paint = colors.of(kind);
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: paint.soft,
                borderRadius: BorderRadius.circular(15),
              ),
              child: Icon(icon, size: 28, color: paint.ink),
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label.toUpperCase(),
                    style: TextStyle(
                      fontSize: 11,
                      height: 1.3,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1,
                      color: muted,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    text,
                    style: TextStyle(fontSize: 13, height: 1.5, color: muted),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 16, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            EquipmentHead(
              name: facts.name,
              subtitle: facts.subtitle,
              photo: facts.photo,
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                SystemChip(
                  ChipFact(
                    facts.status,
                    facts.live ? ChipKind.good : ChipKind.warn,
                    ChipIcon.dot,
                  ),
                ),
                const SystemChip(
                  ChipFact('Ligado à rede, sem bateria', ChipKind.neutral),
                ),
              ],
            ),
            const SizedBox(height: 14),
            step(
              NodeKind.sun,
              Icons.solar_power_outlined,
              'Placas',
              'Geram a energia',
            ),
            ChainLink(color: colors.of(NodeKind.sun).link),
            step(
              NodeKind.inverter,
              Icons.bolt_rounded,
              'Inversor',
              facts.model,
            ),
            ChainLink(color: colors.of(NodeKind.inverter).link),
            step(
              NodeKind.grid,
              Icons.electrical_services_outlined,
              'Rede elétrica',
              'Ligado à rede',
            ),
            const SizedBox(height: 14),
            GridStatsBlock(facts: facts),
          ],
        ),
      ),
    );
  }
}

/// What a grid inverter generated (today, this month, in all), with the note
/// about where the reading came from.
class GridStatsBlock extends StatelessWidget {
  const GridStatsBlock({required this.facts, super.key});

  final GridDeviceFacts facts;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = SystemColors.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final stat in facts.stats)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: colors.sunRest.soft,
                borderRadius: BorderRadius.circular(15),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          stat.label,
                          style: TextStyle(fontSize: 13, color: muted),
                        ),
                        if (stat.small != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              stat.small!,
                              style: TextStyle(
                                fontSize: 11,
                                height: 1.35,
                                color: colors.sunRest.faint,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    stat.value,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.3,
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (facts.note != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              facts.note!,
              style: TextStyle(fontSize: 12.5, height: 1.5, color: muted),
            ),
          ),
      ],
    );
  }
}
