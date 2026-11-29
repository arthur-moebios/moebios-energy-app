import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import 'fit_text.dart';
import 'formatters.dart';

/// PV (DC input) → inverter → AC output for an on-grid inverter.
///
/// It only draws what the inverter measures: the DC power coming in from the
/// panels and the AC power going out. It never invents a battery, the house
/// consumption or a net export figure. Each leg animates only while its power
/// is positive AND the reading is recent. The dots are data (where the energy
/// goes, and that it is going now), not decoration: they run while the card
/// is live even when the device asks for fewer animations, and stand still
/// when the reading is old.
class OnGridEnergyFlow extends StatefulWidget {
  const OnGridEnergyFlow({
    required this.pvPowerW,
    required this.acPowerW,
    required this.readingIsRecent,
    this.modelLabel,
    this.imageAsset,
    super.key,
  });

  /// DC input power (`pv_input_power_w`), null when there is no reading.
  final double? pvPowerW;

  /// AC output power (`ac_power_w`), null when there is no reading.
  final double? acPowerW;

  /// False pauses the animation: no recent reading confirms the flow.
  final bool readingIsRecent;
  final String? modelLabel;
  final String? imageAsset;

  /// Powers above this (in watts) count as flowing, like the web panel.
  static const double flowThresholdW = 5;

  static bool legFlows(double? powerW, bool readingIsRecent) =>
      readingIsRecent && powerW != null && powerW > flowThresholdW;

  /// Whether anything should move on screen: a leg with power on a recent
  /// reading. The device's wish for fewer animations does not change it.
  static bool shouldAnimate({
    required double? pvPowerW,
    required double? acPowerW,
    required bool readingIsRecent,
  }) =>
      legFlows(pvPowerW, readingIsRecent) ||
      legFlows(acPowerW, readingIsRecent);

  @override
  State<OnGridEnergyFlow> createState() => _OnGridEnergyFlowState();
}

class _OnGridEnergyFlowState extends State<OnGridEnergyFlow>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
      // The dots keep running with "fewer animations" on: the controller must
      // not be slowed down for it.
      animationBehavior: AnimationBehavior.preserve,
    );
    _syncAnimation();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant OnGridEnergyFlow oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncAnimation();
  }

  void _syncAnimation() {
    final animate = OnGridEnergyFlow.shouldAnimate(
      pvPowerW: widget.pvPowerW,
      acPowerW: widget.acPowerW,
      readingIsRecent: widget.readingIsRecent,
    );
    if (animate && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!animate && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    // The captions have a third of the card each: the system's big letters
    // stop at 1.3x here, and the numbers are in the cards around it at full
    // size.
    maxScaleFactor: drawingMaxTextScale,
    child: Builder(builder: _flow),
  );

  Widget _flow(BuildContext context) {
    final theme = Theme.of(context);
    final pvFlow = OnGridEnergyFlow.legFlows(
      widget.pvPowerW,
      widget.readingIsRecent,
    );
    final acFlow = OnGridEnergyFlow.legFlows(
      widget.acPowerW,
      widget.readingIsRecent,
    );
    final pvLabel = widget.pvPowerW == null
        ? 'Sem leitura'
        : formatPower(widget.pvPowerW);
    final acLabel = widget.acPowerW == null
        ? 'Sem leitura'
        : formatPower(widget.acPowerW);
    final muted = theme.colorScheme.onSurfaceVariant;
    final labelStyle = theme.textTheme.labelSmall?.copyWith(
      color: muted,
      fontWeight: FontWeight.w800,
      letterSpacing: 0.6,
    );
    final valueStyle = theme.textTheme.labelMedium?.copyWith(
      fontWeight: FontWeight.w800,
    );

    return Semantics(
      container: true,
      label:
          'Fluxo de energia: as placas geram $pvLabel e o inversor entrega '
          '$acLabel para a casa e a rede. ${widget.readingIsRecent ? '' : 'Animação pausada: sem leitura recente.'}',
      child: ExcludeSemantics(
        child: Container(
          key: const ValueKey('on-grid-flow'),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(20),
          ),
          padding: const EdgeInsets.fromLTRB(8, 14, 8, 12),
          child: Column(
            children: [
              SizedBox(
                height: 76,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final width = constraints.maxWidth;
                    return Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned.fill(
                          child: AnimatedBuilder(
                            animation: _controller,
                            builder: (context, child) => CustomPaint(
                              painter: _OnGridFlowPainter(
                                progress: _controller.value,
                                pvFlow: pvFlow,
                                acFlow: acFlow,
                                animated: _controller.isAnimating,
                              ),
                            ),
                          ),
                        ),
                        _node(
                          left: 0,
                          width: width / 3,
                          child: _Bubble(
                            color: AppTheme.orange,
                            child: const Icon(
                              Icons.wb_sunny_outlined,
                              color: AppTheme.orange,
                              size: 26,
                            ),
                          ),
                        ),
                        _node(
                          left: width / 3,
                          width: width / 3,
                          child: _InverterBubble(
                            imageAsset: widget.imageAsset,
                            active: pvFlow || acFlow,
                          ),
                        ),
                        _node(
                          left: width * 2 / 3,
                          width: width / 3,
                          child: const _Bubble(
                            color: AppTheme.green,
                            child: Icon(
                              Icons.electrical_services_rounded,
                              color: AppTheme.green,
                              size: 26,
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _caption('Placas', pvLabel, labelStyle, valueStyle),
                  ),
                  Expanded(
                    child: _caption(
                      'Inversor',
                      // A hyphen that does not break the line: "MIN 8000TL-X(E)"
                      // never ends a line on "8000TL-".
                      (widget.modelLabel ?? '').replaceAll('-', '\u2011'),
                      labelStyle,
                      valueStyle,
                      lines: 2,
                    ),
                  ),
                  Expanded(
                    child: _caption(
                      'Casa e rede',
                      acLabel,
                      labelStyle,
                      valueStyle,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _node({
    required double left,
    required double width,
    required Widget child,
  }) => Positioned(
    left: left,
    width: width,
    top: 0,
    height: 76,
    child: Center(child: child),
  );

  Widget _caption(
    String label,
    String value,
    TextStyle? labelStyle,
    TextStyle? valueStyle, {
    int lines = 1,
  }) => Column(
    children: [
      FitText(label, style: labelStyle),
      const SizedBox(height: 2),
      if (value.isNotEmpty) FitText(value, style: valueStyle, maxLines: lines),
    ],
  );
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.color, required this.child});

  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    width: 52,
    height: 52,
    decoration: BoxDecoration(
      color: Theme.of(context).cardTheme.color ?? Colors.white,
      shape: BoxShape.circle,
      border: Border.all(color: color.withValues(alpha: 0.45), width: 1.6),
    ),
    child: Center(child: child),
  );
}

class _InverterBubble extends StatelessWidget {
  const _InverterBubble({required this.imageAsset, required this.active});

  final String? imageAsset;
  final bool active;

  @override
  Widget build(BuildContext context) => Container(
    width: 62,
    height: 70,
    padding: const EdgeInsets.all(6),
    decoration: BoxDecoration(
      color: Theme.of(context).cardTheme.color ?? Colors.white,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(
        color: AppTheme.green.withValues(alpha: active ? 0.55 : 0.28),
        width: 1.6,
      ),
    ),
    child: imageAsset == null
        ? const Icon(
            Icons.electrical_services_rounded,
            color: AppTheme.green,
            size: 30,
          )
        : Image.asset(
            imageAsset!,
            fit: BoxFit.contain,
            errorBuilder: (context, error, stackTrace) => const Icon(
              Icons.electrical_services_rounded,
              color: AppTheme.green,
              size: 30,
            ),
          ),
  );
}

class _OnGridFlowPainter extends CustomPainter {
  const _OnGridFlowPainter({
    required this.progress,
    required this.pvFlow,
    required this.acFlow,
    required this.animated,
  });

  final double progress;
  final bool pvFlow;
  final bool acFlow;
  final bool animated;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    final third = size.width / 3;
    _leg(
      canvas,
      Offset(third / 2 + 30, y),
      Offset(third + third / 2 - 36, y),
      AppTheme.orange,
      pvFlow,
    );
    _leg(
      canvas,
      Offset(third + third / 2 + 36, y),
      Offset(third * 2 + third / 2 - 30, y),
      AppTheme.green,
      acFlow,
    );
  }

  void _leg(Canvas canvas, Offset from, Offset to, Color color, bool active) {
    canvas.drawLine(
      from,
      to,
      Paint()
        ..color = color.withValues(alpha: active ? 0.6 : 0.22)
        ..strokeWidth = active ? 2.8 : 1.6
        ..strokeCap = StrokeCap.round,
    );
    if (!active) {
      return;
    }
    final dotPaint = Paint()..color = color;
    for (var particle = 0; particle < 3; particle++) {
      // A stopped controller (old reading) leaves the dots evenly spaced.
      final t = animated ? (progress + particle / 3) % 1 : (particle + 0.5) / 3;
      canvas.drawCircle(Offset.lerp(from, to, t)!, 3.4, dotPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _OnGridFlowPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.pvFlow != pvFlow ||
      oldDelegate.acFlow != acFlow ||
      oldDelegate.animated != animated;
}
