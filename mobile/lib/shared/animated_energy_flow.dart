import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import 'formatters.dart';

class AnimatedEnergyFlow extends StatefulWidget {
  const AnimatedEnergyFlow({required this.inverter, super.key});

  final Map<String, dynamic> inverter;

  @override
  State<AnimatedEnergyFlow> createState() => _AnimatedEnergyFlowState();
}

class _AnimatedEnergyFlowState extends State<AnimatedEnergyFlow>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool? _animationsAllowed;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final animationsAllowed = !MediaQuery.disableAnimationsOf(context);
    if (_animationsAllowed == animationsAllowed) {
      return;
    }
    _animationsAllowed = animationsAllowed;
    if (animationsAllowed) {
      _controller.repeat();
    } else {
      _controller.stop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final inverter = widget.inverter;
    final flow = asJsonMap(inverter['flow']);
    final online = inverter['online'] == true;
    final pvPower = parseNumber(inverter['pv_power']);
    final outputPower = parseNumber(inverter['ac_output_power']);
    final batteryPower = parseNumber(inverter['battery_power']);
    final batteryDirection = flow['battery_direction']?.toString();
    final gridDirection = flow['grid_direction']?.toString();
    final legs = <_FlowLeg>[
      _FlowLeg(
        name: 'solar',
        active: online && (flow['pv_generating'] == true || (pvPower ?? 0) > 5),
      ),
      _FlowLeg(
        name: 'grid',
        active:
            online &&
            (gridDirection == 'importing' || gridDirection == 'exporting'),
        reverse: gridDirection == 'exporting',
      ),
      _FlowLeg(
        name: 'battery',
        active:
            online &&
            (batteryDirection == 'charging' ||
                batteryDirection == 'discharging') &&
            (batteryPower?.abs() ?? 0) > 5,
        reverse: batteryDirection == 'charging',
      ),
      _FlowLeg(
        name: 'load',
        active: online && (outputPower ?? 0) > 5,
        reverse: true,
      ),
    ];
    final batteryEstimate = asJsonMap(inverter['battery_estimate']);
    final soc = parseNumber(batteryEstimate['soc_percent']);
    final socCandidate =
        parseNumber(batteryEstimate['soc_candidate_percent']) ??
        parseNumber(batteryEstimate['soc_main_candidate_percent']);
    final directionLabel = switch (batteryDirection) {
      'charging' => 'Carregando',
      'discharging' => 'Fornecendo energia',
      'idle' => 'Em espera',
      _ => 'Fluxo não confirmado',
    };
    final batteryLabel = soc != null
        ? '${formatValue(soc, decimals: 0)}%${batteryEstimate['soc_is_estimate'] == true ? ' · estimativa' : ' · carga confirmada'}'
        : socCandidate != null
        ? '${formatValue(socCandidate, decimals: 0)}% · em validação'
        : directionLabel;
    final gridLabel = switch (gridDirection) {
      'importing' => 'Rede alimentando',
      'exporting' => 'Energia exportada',
      'idle' => 'Rede em espera',
      _ => flow['grid_available'] == true ? 'Rede disponível' : 'Sem leitura',
    };
    final model = inverter['model']?.toString() ?? '';
    final normalizedModel = model.toLowerCase();
    final image = normalizedModel.contains('growatt')
        ? 'assets/inverters/growatt-min-8000tl-x.png'
        : normalizedModel.contains('felicity') ||
              normalizedModel.contains('ivem')
        ? 'assets/inverters/felicity-ivem.png'
        : null;
    final confirmedFlow = online && legs.any((leg) => leg.active);
    final animationsDisabled = MediaQuery.disableAnimationsOf(context);

    return Semantics(
      label:
          'Fluxo de energia do inversor ${inverter['nickname'] ?? inverter['name'] ?? ''}',
      child: Container(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(20),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        child: LayoutBuilder(
          builder: (context, constraints) => SizedBox(
            height: 194,
            child: Stack(
              clipBehavior: Clip.hardEdge,
              children: [
                Positioned.fill(
                  child: AnimatedBuilder(
                    animation: _controller,
                    builder: (context, child) => CustomPaint(
                      painter: _EnergyFlowPainter(
                        progress: animationsDisabled ? 0 : _controller.value,
                        legs: legs,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  top: 0,
                  width: 104,
                  child: _FlowEndpoint(
                    title: 'SOLAR',
                    value: pvPower == null
                        ? 'Sem leitura'
                        : formatPower(pvPower),
                    icon: Icons.wb_sunny_outlined,
                    color: AppTheme.orange,
                  ),
                ),
                Positioned(
                  right: 0,
                  top: 0,
                  width: 104,
                  child: _FlowEndpoint(
                    title: 'REDE',
                    value: gridLabel,
                    icon: Icons.electrical_services_outlined,
                    color: const Color(0xFF536C78),
                  ),
                ),
                Positioned(
                  left: 0,
                  bottom: 0,
                  width: 104,
                  child: _FlowEndpoint(
                    title: 'BATERIA',
                    value: batteryLabel,
                    icon: Icons.battery_full_rounded,
                    color: batteryDirection == 'discharging'
                        ? const Color(0xFFB42318)
                        : AppTheme.green,
                  ),
                ),
                Positioned(
                  right: 0,
                  bottom: 0,
                  width: 104,
                  child: _FlowEndpoint(
                    title: 'CASA',
                    value: outputPower == null
                        ? 'Sem leitura'
                        : formatPower(outputPower),
                    icon: Icons.home_outlined,
                    color: AppTheme.green,
                  ),
                ),
                Positioned(
                  left: (constraints.maxWidth - 100) / 2,
                  top: 45,
                  width: 100,
                  height: 105,
                  child: AnimatedBuilder(
                    animation: _controller,
                    builder: (context, child) {
                      final phase = animationsDisabled
                          ? 0.0
                          : _controller.value;
                      final bob = math.sin(phase * math.pi * 2);
                      return Transform.translate(
                        offset: Offset(0, bob * (confirmedFlow ? 2.0 : 1.0)),
                        child: Transform.scale(
                          scale: 1 + (confirmedFlow ? bob.abs() * 0.012 : 0),
                          child: child,
                        ),
                      );
                    },
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(9, 5, 9, 6),
                      decoration: BoxDecoration(
                        color: Theme.of(context).cardTheme.color,
                        borderRadius: BorderRadius.circular(17),
                        border: Border.all(
                          color: AppTheme.green.withValues(
                            alpha: confirmedFlow ? 0.5 : 0.28,
                          ),
                        ),
                        boxShadow: confirmedFlow
                            ? [
                                BoxShadow(
                                  color: AppTheme.green.withValues(alpha: 0.12),
                                  blurRadius: 14,
                                  spreadRadius: 1,
                                ),
                              ]
                            : const [],
                      ),
                      child: Column(
                        children: [
                          Expanded(
                            child: image == null
                                ? const Icon(
                                    Icons.electrical_services_rounded,
                                    size: 48,
                                    color: AppTheme.green,
                                  )
                                : Image.asset(
                                    image,
                                    fit: BoxFit.contain,
                                    errorBuilder:
                                        (context, error, stackTrace) =>
                                            const Icon(
                                              Icons.electrical_services_rounded,
                                              size: 48,
                                              color: AppTheme.green,
                                            ),
                                  ),
                          ),
                          Text(
                            model.isEmpty ? 'INVERSOR' : model,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                        ],
                      ),
                    ),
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

class _FlowEndpoint extends StatelessWidget {
  const _FlowEndpoint({
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
  });

  final String title;
  final String value;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        title,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          letterSpacing: 0.8,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w800,
        ),
      ),
      const SizedBox(height: 4),
      Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.15),
          shape: BoxShape.circle,
          border: Border.all(color: color.withValues(alpha: 0.3)),
        ),
        child: Icon(icon, size: 19, color: color),
      ),
      const SizedBox(height: 4),
      Text(
        value,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.labelSmall
            ?.copyWith(fontWeight: FontWeight.w700),
      ),
    ],
  );
}

class _FlowLeg {
  const _FlowLeg({
    required this.name,
    required this.active,
    this.reverse = false,
  });

  final String name;
  final bool active;
  final bool reverse;
}

class _EnergyFlowPainter extends CustomPainter {
  const _EnergyFlowPainter({required this.progress, required this.legs});

  final double progress;
  final List<_FlowLeg> legs;

  @override
  void paint(Canvas canvas, Size size) {
    final centerX = size.width / 2;
    final points = <String, (Offset, Offset)>{
      'solar': (const Offset(48, 42), Offset(centerX - 44, 70)),
      'grid': (Offset(size.width - 48, 42), Offset(centerX + 44, 70)),
      'battery': (Offset(48, size.height - 42), Offset(centerX - 44, 124)),
      'load': (
        Offset(size.width - 48, size.height - 42),
        Offset(centerX + 44, 124),
      ),
    };

    for (final leg in legs) {
      final pair = points[leg.name];
      if (pair == null) {
        continue;
      }
      final path = Path()
        ..moveTo(pair.$1.dx, pair.$1.dy)
        ..quadraticBezierTo(
          centerX,
          (pair.$1.dy + pair.$2.dy) / 2,
          pair.$2.dx,
          pair.$2.dy,
        );
      final color = _colorFor(leg.name);
      canvas.drawPath(
        path,
        Paint()
          ..color = color.withValues(alpha: leg.active ? 0.55 : 0.2)
          ..style = PaintingStyle.stroke
          ..strokeWidth = leg.active ? 2.6 : 1.6,
      );
      if (!leg.active) {
        continue;
      }

      for (var particle = 0; particle < 3; particle++) {
        final metric = path.computeMetrics().firstOrNull;
        if (metric == null) {
          continue;
        }
        var distance = ((progress + particle / 3) % 1) * metric.length;
        if (leg.reverse) {
          distance = metric.length - distance;
        }
        final tangent = metric.getTangentForOffset(distance);
        if (tangent != null) {
          canvas.drawCircle(tangent.position, 3.2, Paint()..color = color);
        }
      }
    }
  }

  Color _colorFor(String name) => switch (name) {
    'solar' => AppTheme.orange,
    'grid' => const Color(0xFF536C78),
    'battery' =>
      legs.where((leg) => leg.name == 'battery').firstOrNull?.reverse == true
          ? AppTheme.green
          : const Color(0xFFB42318),
    _ => AppTheme.green,
  };

  @override
  bool shouldRepaint(covariant _EnergyFlowPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.legs != legs;
}
