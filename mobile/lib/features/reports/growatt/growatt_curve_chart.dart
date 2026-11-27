import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'growatt_report_models.dart';

/// Line chart of a measured curve (power, voltage, temperature...), drawn
/// with a [CustomPainter]. The caption says how many readings, which day and
/// the peak, so every number can be traced back to the measurements.
class GrowattCurveChart extends StatefulWidget {
  const GrowattCurveChart({
    required this.title,
    required this.points,
    required this.color,
    this.unit = 'W',
    this.decimals = 0,
    this.averageLabel = 'média por janela de 5 minutos',
    super.key,
  });

  final String title;
  final List<CurvePoint> points;
  final Color color;
  final String unit;
  final int decimals;
  final String averageLabel;

  /// Gaps longer than this many times the usual step break the line, so a
  /// night without readings is not drawn as a straight "measurement".
  static const double gapFactor = 4;

  /// Splits [points] where the time between two readings is a gap.
  static List<List<CurvePoint>> segments(List<CurvePoint> points) {
    if (points.length < 2) {
      return [points];
    }
    final steps = <int>[
      for (var i = 1; i < points.length; i++)
        points[i].time.difference(points[i - 1].time).inSeconds,
    ]..sort();
    final median = steps[steps.length ~/ 2].clamp(1, 1 << 30);
    final limit = median * gapFactor;
    final result = <List<CurvePoint>>[
      [points.first],
    ];
    for (var i = 1; i < points.length; i++) {
      final gap = points[i].time.difference(points[i - 1].time).inSeconds;
      if (gap > limit) {
        result.add([points[i]]);
      } else {
        result.last.add(points[i]);
      }
    }
    return result;
  }

  @override
  State<GrowattCurveChart> createState() => _GrowattCurveChartState();
}

class _GrowattCurveChartState extends State<GrowattCurveChart> {
  CurvePoint? _selected;

  String _number(double value) => NumberFormat.decimalPatternDigits(
    locale: 'pt_BR',
    decimalDigits: widget.decimals,
  ).format(value);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final points = widget.points;
    if (points.isEmpty) {
      return const SizedBox.shrink();
    }
    final time = DateFormat.Hm('pt_BR');
    final day = DateFormat('dd/MM/yyyy', 'pt_BR');
    final first = points.first.time;
    final last = points.last.time;
    final values = points.map((point) => point.value);
    final minValue = values.reduce(math.min);
    final maxValue = values.reduce(math.max);
    final range = minValue < 0
        ? 'mín ${_number(minValue)} · máx ${_number(maxValue)}'
        : 'pico ${_number(maxValue)}';
    final sameDay =
        first.year == last.year &&
        first.month == last.month &&
        first.day == last.day;
    final span = sameDay
        ? '${day.format(first)} · ${time.format(first)}–${time.format(last)}'
        : '${DateFormat('dd/MM', 'pt_BR').format(first)} ${time.format(first)} → ${DateFormat('dd/MM', 'pt_BR').format(last)} ${time.format(last)}';
    final semantics =
        '${widget.title}, $span, $range ${widget.unit}, ${points.length} medições';

    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.title,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '${points.length} medições · $span · $range ${widget.unit} · ${widget.averageLabel}',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          Semantics(
            label: semantics,
            child: ExcludeSemantics(
              child: LayoutBuilder(
                builder: (context, constraints) => GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (details) =>
                      _select(details.localPosition.dx, constraints.maxWidth),
                  onHorizontalDragUpdate: (details) =>
                      _select(details.localPosition.dx, constraints.maxWidth),
                  child: CustomPaint(
                    key: const ValueKey('growatt-curve-paint'),
                    size: Size(constraints.maxWidth, 150),
                    painter: _CurvePainter(
                      segments: GrowattCurveChart.segments(points),
                      all: points,
                      selected: _selected,
                      color: widget.color,
                      gridColor: theme.colorScheme.outlineVariant,
                      textColor: theme.colorScheme.onSurfaceVariant,
                      maxLabel:
                          '${_number(math.max(0, maxValue))} ${widget.unit}',
                      minLabel: minValue < 0
                          ? '${_number(minValue)} ${widget.unit}'
                          : null,
                      startLabel: time.format(first),
                      endLabel: time.format(last),
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (_selected != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '${DateFormat('dd/MM HH:mm', 'pt_BR').format(_selected!.time)} · ${_number(_selected!.value)} ${widget.unit}',
                style: theme.textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: widget.color,
                ),
              ),
            ),
        ],
      ),
    );
  }

  void _select(double dx, double width) {
    final points = widget.points;
    if (points.isEmpty || width <= 0) {
      return;
    }
    final start = points.first.time.millisecondsSinceEpoch;
    final end = points.last.time.millisecondsSinceEpoch;
    final wanted =
        start + (dx.clamp(0, width) / width) * math.max(1, end - start);
    CurvePoint nearest = points.first;
    var best = double.infinity;
    for (final point in points) {
      final distance = (point.time.millisecondsSinceEpoch - wanted).abs();
      if (distance < best) {
        best = distance;
        nearest = point;
      }
    }
    setState(() => _selected = nearest);
  }
}

class _CurvePainter extends CustomPainter {
  _CurvePainter({
    required this.segments,
    required this.all,
    required this.selected,
    required this.color,
    required this.gridColor,
    required this.textColor,
    required this.maxLabel,
    required this.minLabel,
    required this.startLabel,
    required this.endLabel,
  });

  final List<List<CurvePoint>> segments;
  final List<CurvePoint> all;
  final CurvePoint? selected;
  final Color color;
  final Color gridColor;
  final Color textColor;
  final String maxLabel;
  final String? minLabel;
  final String startLabel;
  final String endLabel;

  static const double _top = 20;
  static const double _bottom = 22;

  @override
  void paint(Canvas canvas, Size size) {
    final minValue = math.min(0.0, all.map((p) => p.value).reduce(math.min));
    final maxValue = math.max(0.0, all.map((p) => p.value).reduce(math.max));
    final range = maxValue - minValue;
    final startMs = all.first.time.millisecondsSinceEpoch;
    final endMs = all.last.time.millisecondsSinceEpoch;
    final spanMs = math.max(1, endMs - startMs);
    final plotHeight = size.height - _top - _bottom;

    double xFor(CurvePoint point) =>
        (point.time.millisecondsSinceEpoch - startMs) / spanMs * size.width;
    double yFor(double value) => range == 0
        ? _top + plotHeight / 2
        : _top + plotHeight - (value - minValue) / range * plotHeight;

    final gridPaint = Paint()
      ..color = gridColor.withValues(alpha: 0.6)
      ..strokeWidth = 1;
    for (final fraction in [0.0, 0.5, 1.0]) {
      final y = _top + plotHeight * fraction;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }
    if (minValue < 0) {
      canvas.drawLine(
        Offset(0, yFor(0)),
        Offset(size.width, yFor(0)),
        Paint()
          ..color = textColor.withValues(alpha: 0.6)
          ..strokeWidth = 1.2,
      );
    }

    final linePaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    for (final segment in segments) {
      if (segment.length == 1) {
        canvas.drawCircle(
          Offset(xFor(segment.first), yFor(segment.first.value)),
          1.8,
          Paint()..color = color,
        );
        continue;
      }
      final path = Path()
        ..moveTo(xFor(segment.first), yFor(segment.first.value));
      for (final point in segment.skip(1)) {
        path.lineTo(xFor(point), yFor(point.value));
      }
      canvas.drawPath(path, linePaint);
    }

    if (selected != null) {
      final position = Offset(xFor(selected!), yFor(selected!.value));
      canvas.drawLine(
        Offset(position.dx, _top),
        Offset(position.dx, _top + plotHeight),
        Paint()
          ..color = color.withValues(alpha: 0.4)
          ..strokeWidth = 1,
      );
      canvas.drawCircle(position, 4.5, Paint()..color = color);
      canvas.drawCircle(position, 2, Paint()..color = Colors.white);
    }

    _text(
      canvas,
      startLabel,
      Offset(0, size.height - 16),
      TextAlign.left,
      size.width,
    );
    _text(
      canvas,
      endLabel,
      Offset(0, size.height - 16),
      TextAlign.right,
      size.width,
    );
    _text(canvas, maxLabel, const Offset(0, 0), TextAlign.right, size.width);
    if (minLabel != null) {
      _text(
        canvas,
        minLabel!,
        Offset(0, _top + plotHeight - 14),
        TextAlign.right,
        size.width,
      );
    }
  }

  void _text(
    Canvas canvas,
    String text,
    Offset origin,
    TextAlign align,
    double width,
  ) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(fontSize: 11, color: textColor),
      ),
      textDirection: ui.TextDirection.ltr,
      maxLines: 1,
    )..layout(maxWidth: width);
    final dx = align == TextAlign.right ? width - painter.width : origin.dx;
    painter.paint(canvas, Offset(dx, origin.dy));
  }

  @override
  bool shouldRepaint(covariant _CurvePainter oldDelegate) =>
      oldDelegate.all != all ||
      oldDelegate.selected != selected ||
      oldDelegate.color != color ||
      oldDelegate.textColor != textColor;
}
