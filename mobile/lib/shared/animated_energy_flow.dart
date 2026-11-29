import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import 'formatters.dart';

/// The biggest letters the drawing takes from the system's text size.
const double _maxTextScale = 1.3;

class AnimatedEnergyFlow extends StatefulWidget {
  const AnimatedEnergyFlow({required this.inverter, this.live, super.key});

  final Map<String, dynamic> inverter;

  /// The reading is recent (the card is "ao vivo"). The dots of the flow run
  /// while it is, whatever the device asks for in fewer animations: they are
  /// data (which way, how much), not decoration. With an old reading, or no
  /// connection, everything stands still. Null follows the inverter's own
  /// `online` flag.
  final bool? live;

  @override
  State<AnimatedEnergyFlow> createState() => _AnimatedEnergyFlowState();
}

class _AnimatedEnergyFlowState extends State<AnimatedEnergyFlow>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  bool get _live => widget.live ?? widget.inverter['online'] == true;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
      // The dots keep running with "fewer animations" on: the controller must
      // not be slowed down for it.
      animationBehavior: AnimationBehavior.preserve,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncController();
  }

  @override
  void didUpdateWidget(AnimatedEnergyFlow oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncController();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// Runs while the reading is live; stands still otherwise. "Fewer
  /// animations" only takes away the swaying of the inverter, not the dots:
  /// with it on, the clock runs only while a line has energy on it.
  void _syncController() {
    final dots = _flowLegs(widget.inverter)
        .any((leg) => leg.active && !leg.down);
    final swaying = !MediaQuery.disableAnimationsOf(context);
    if (_live && (dots || swaying)) {
      if (!_controller.isAnimating) {
        _controller.repeat();
      }
    } else if (_controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    // Inside the drawing the system's big letters stop at 1.3x: the four
    // corners and the inverter have a fixed room, and the same numbers are in
    // the cards below at full size.
    maxScaleFactor: _maxTextScale,
    child: Builder(builder: _flow),
  );

  Widget _flow(BuildContext context) {
    final inverter = widget.inverter;
    final flow = asJsonMap(inverter['flow']);
    final online = inverter['online'] == true;
    final pvPower = parseNumber(inverter['pv_power']);
    final outputPower = parseNumber(inverter['ac_output_power']);
    final batteryDirection = flow['battery_direction']?.toString();
    final gridDirection = flow['grid_direction']?.toString();
    // The inverter reports "idle" for the grid direction when the grid is
    // gone, so the availability bit has to win: no grid is no grid.
    final gridDown = flow['grid_available'] == false;
    final legs = _flowLegs(inverter);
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
    // The level alone when it is confirmed; the note only when it is not.
    final (batteryLabel, batteryNote) = soc != null
        ? (
            '${formatValue(soc, decimals: 0)}%',
            batteryEstimate['soc_is_estimate'] == true ? 'estimativa' : null,
          )
        : socCandidate != null
        ? ('${formatValue(socCandidate, decimals: 0)}%', 'em validação')
        : (directionLabel, null);
    final gridLabel = gridDown
        ? 'Sem rede'
        : switch (gridDirection) {
            'importing' => 'Rede alimentando',
            'exporting' => 'Energia exportada',
            'idle' => 'Rede em espera',
            _ =>
              flow['grid_available'] == true
                  ? 'Rede disponível'
                  : 'Sem leitura',
          };
    final dark = Theme.of(context).brightness == Brightness.dark;
    final noGridColor = dark
        ? const Color(0xFFFF8A80)
        : const Color(0xFFB3261E);
    final model = inverter['model']?.toString() ?? '';
    final normalizedModel = model.toLowerCase();
    final image = normalizedModel.contains('growatt')
        ? 'assets/inverters/growatt-min-8000tl-x.png'
        : normalizedModel.contains('felicity') ||
              normalizedModel.contains('ivem')
        ? 'assets/inverters/felicity-ivem.png'
        : null;
    final confirmedFlow = online && legs.any((leg) => leg.active);
    final live = _live;
    final animationsDisabled = MediaQuery.disableAnimationsOf(context);

    return Semantics(
      label:
          'Fluxo de energia do inversor ${inverter['nickname'] ?? inverter['name'] ?? ''}',
      value:
          'Rede: $gridLabel. Bateria: $batteryLabel'
          '${batteryNote == null ? '' : ', $batteryNote'}.',
      child: Container(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(20),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        child: LayoutBuilder(
          builder: (context, constraints) {
            // On a narrow phone the four corners shrink so they never run
            // into the inverter in the middle.
            final side = ((constraints.maxWidth - 100 - 8) / 2).clamp(
              60.0,
              104.0,
            );
            // The bottom corners keep their place whatever the battery
            // caption needs: a longer caption grows the box downwards, so
            // "Bateria" and "Casa" stay on the same line.
            final captionStyle = Theme.of(context).textTheme.labelSmall;
            double textHeight(String text) {
              final painter = TextPainter(
                text: TextSpan(text: text, style: captionStyle),
                maxLines: 2,
                textDirection: TextDirection.ltr,
                textScaler: MediaQuery.textScalerOf(context),
              )..layout(maxWidth: side);
              final height = painter.height;
              painter.dispose();
              return height;
            }

            final line = textHeight('A');
            final extra =
                (textHeight(batteryLabel) +
                        (batteryNote == null ? 0 : textHeight(batteryNote)) -
                        line)
                    .clamp(0.0, 40.0);
            const baseHeight = 194.0;
            final bottomTop = baseHeight - (2 * line + 42);
            return SizedBox(
              height: baseHeight + extra,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: AnimatedBuilder(
                      animation: _controller,
                      builder: (context, child) => CustomPaint(
                        painter: _EnergyFlowPainter(
                          // The dots: they run whenever the card is live.
                          progress: live ? _controller.value : 0,
                          legs: legs,
                          side: side,
                          baseHeight: baseHeight,
                          downColor: noGridColor,
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    top: 0,
                    width: side,
                    child: _FlowEndpoint(
                      title: 'SOLAR',
                      value: pvPower == null
                          ? 'Sem leitura'
                          : formatPower(pvPower),
                      icon: Icons.wb_sunny_outlined,
                      color: AppTheme.orange,
                      valueLines: 1,
                    ),
                  ),
                  Positioned(
                    right: 0,
                    top: 0,
                    width: side,
                    child: _FlowEndpoint(
                      title: 'REDE',
                      value: gridLabel,
                      icon: gridDown
                          ? Icons.power_off_outlined
                          : Icons.electrical_services_outlined,
                      color: gridDown ? noGridColor : const Color(0xFF536C78),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    top: bottomTop,
                    width: side,
                    child: _FlowEndpoint(
                      title: 'BATERIA',
                      value: batteryLabel,
                      note: batteryNote,
                      icon: Icons.battery_full_rounded,
                      color: batteryDirection == 'discharging'
                          ? const Color(0xFFB42318)
                          : AppTheme.green,
                    ),
                  ),
                  Positioned(
                    right: 0,
                    top: bottomTop,
                    width: side,
                    child: _FlowEndpoint(
                      title: 'CASA',
                      value: outputPower == null
                          ? 'Sem leitura'
                          : formatPower(outputPower),
                      icon: Icons.home_outlined,
                      color: AppTheme.green,
                      valueLines: 1,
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
                        // The swaying is decoration: it follows the device's
                        // wish for fewer animations.
                        final phase = animationsDisabled || !live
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
                                    color: AppTheme.green.withValues(
                                      alpha: 0.12,
                                    ),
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
                                          (
                                            context,
                                            error,
                                            stackTrace,
                                          ) => const Icon(
                                            Icons.electrical_services_rounded,
                                            size: 48,
                                            color: AppTheme.green,
                                          ),
                                    ),
                            ),
                            _FitText(
                              model.isEmpty ? 'INVERSOR' : model,
                              style: Theme.of(context).textTheme.labelSmall
                                  ?.copyWith(fontWeight: FontWeight.w800),
                              maxLines: 2,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// The four lines of the flow and which of them carry energy now.
List<_FlowLeg> _flowLegs(Map<String, dynamic> inverter) {
  final flow = asJsonMap(inverter['flow']);
  final online = inverter['online'] == true;
  final pvPower = parseNumber(inverter['pv_power']);
  final outputPower = parseNumber(inverter['ac_output_power']);
  final batteryPower = parseNumber(inverter['battery_power']);
  final batteryDirection = flow['battery_direction']?.toString();
  final gridDirection = flow['grid_direction']?.toString();
  // The inverter reports "idle" for the grid direction when the grid is
  // gone, so the availability bit has to win: no grid is no grid.
  final gridDown = flow['grid_available'] == false;
  return <_FlowLeg>[
    _FlowLeg(
      name: 'solar',
      active: online && (flow['pv_generating'] == true || (pvPower ?? 0) > 5),
    ),
    _FlowLeg(
      name: 'grid',
      active:
          online &&
          !gridDown &&
          (gridDirection == 'importing' || gridDirection == 'exporting'),
      reverse: gridDirection == 'exporting',
      down: online && gridDown,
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
}

/// A caption of the drawing, whole: on as many lines as it is given when it
/// has to, and smaller (never below half) when even that is not enough, a long
/// word or a big system font. A word is never broken in the middle and it
/// ends in "…" only when it is hopeless.
class _FitText extends StatelessWidget {
  const _FitText(this.text, {required this.style, this.maxLines = 1});

  final String text;
  final TextStyle? style;
  final int maxLines;

  /// The sizes tried, from the normal one down.
  static const _steps = [1.0, 0.92, 0.84, 0.76, 0.68, 0.6, 0.52];

  @override
  Widget build(BuildContext context) {
    final base = (style ?? const TextStyle(fontSize: 11));
    final scaler = MediaQuery.textScalerOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final size = base.fontSize ?? 11;

        bool fits(double factor) {
          final sized = base.copyWith(fontSize: size * factor);
          final wrapped = TextPainter(
            text: TextSpan(text: text, style: sized),
            maxLines: maxLines,
            textDirection: TextDirection.ltr,
            textAlign: TextAlign.center,
            textScaler: scaler,
          )..layout(maxWidth: width);
          final tooLong = wrapped.didExceedMaxLines;
          wrapped.dispose();
          if (tooLong) {
            return false;
          }
          // A word wider than the line would be broken in the middle.
          for (final word in text.split(RegExp(r'\s+'))) {
            final single = TextPainter(
              text: TextSpan(text: word, style: sized),
              textDirection: TextDirection.ltr,
              textScaler: scaler,
            )..layout();
            final wide = single.width > width;
            single.dispose();
            if (wide) {
              return false;
            }
          }
          return true;
        }

        var factor = _steps.last;
        for (final step in _steps) {
          if (fits(step)) {
            factor = step;
            break;
          }
        }
        return Text(
          text,
          maxLines: maxLines,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: base.copyWith(fontSize: size * factor),
        );
      },
    );
  }
}

class _FlowEndpoint extends StatelessWidget {
  const _FlowEndpoint({
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
    this.note,
    this.valueLines = 2,
  });

  final String title;
  final String value;
  final IconData icon;
  final Color color;

  /// How many lines the value may take: a number stays on one (the bottom
  /// corners have room for one), a sentence of the grid or the battery on two.
  final int valueLines;

  /// A smaller second line, when the value needs a caveat.
  final String? note;

  @override
  Widget build(BuildContext context) {
    final label = Theme.of(context).textTheme.labelSmall;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _FitText(
          title,
          style: label?.copyWith(
            letterSpacing: 0.8,
            color: muted,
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
        _FitText(
          value,
          maxLines: valueLines,
          style: label?.copyWith(fontWeight: FontWeight.w700),
        ),
        if (note != null)
          _FitText(note!, maxLines: 2, style: label?.copyWith(color: muted)),
      ],
    );
  }
}

class _FlowLeg {
  const _FlowLeg({
    required this.name,
    required this.active,
    this.reverse = false,
    this.down = false,
  });

  final String name;
  final bool active;
  final bool reverse;

  /// The source of this leg is gone (no grid): the line is dashed and faint.
  final bool down;
}

class _EnergyFlowPainter extends CustomPainter {
  const _EnergyFlowPainter({
    required this.progress,
    required this.legs,
    required this.side,
    required this.baseHeight,
    required this.downColor,
  });

  final double progress;
  final List<_FlowLeg> legs;

  /// Width of each corner; the lines start under the middle of it.
  final double side;

  /// Height the four corners are laid out in (the box can be taller when the
  /// battery caption needs more lines).
  final double baseHeight;
  final Color downColor;

  @override
  void paint(Canvas canvas, Size size) {
    final centerX = size.width / 2;
    final edge = side / 2 - 4;
    final points = <String, (Offset, Offset)>{
      'solar': (Offset(edge, 42), Offset(centerX - 44, 70)),
      'grid': (Offset(size.width - edge, 42), Offset(centerX + 44, 70)),
      'battery': (Offset(edge, baseHeight - 42), Offset(centerX - 44, 124)),
      'load': (
        Offset(size.width - edge, baseHeight - 42),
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
      if (leg.down) {
        _paintDashed(canvas, path, downColor.withValues(alpha: 0.5));
        continue;
      }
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

  /// A line of short dashes: the way a source that is gone is drawn.
  void _paintDashed(Canvas canvas, Path path, Color color) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final end = math.min(distance + 5, metric.length);
        canvas.drawPath(metric.extractPath(distance, end), paint);
        distance += 11;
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
      oldDelegate.progress != progress ||
      oldDelegate.legs != legs ||
      oldDelegate.side != side ||
      oldDelegate.baseHeight != baseHeight ||
      oldDelegate.downColor != downColor;
}
