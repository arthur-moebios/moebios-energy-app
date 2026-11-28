import 'package:flutter/material.dart';

import '../common/sun_rest_style.dart';
import 'modes_plan.dart';
import 'modes_style.dart';

/// Two lines over 3 days of routine, one chart over the other with the same
/// axis of days: the charge of the battery (%) and the grid by the hour (kWh).
/// The drawing is the website's: the axis on the left, a dotted line at each
/// midnight, the line of the simulated panels dashed.
class ModesLineChart extends StatelessWidget {
  const ModesLineChart({required this.data, super.key});

  final LineChartData data;

  @override
  Widget build(BuildContext context) {
    final colors = SunRestColors.of(context);
    final modes = ModesColors.of(context);
    return Semantics(
      image: true,
      label: '${data.title} em ${data.days} dias de rotina. ${data.summary}',
      child: ExcludeSemantics(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            return SizedBox(
              width: width,
              height: width < 520 ? 220 : 250,
              child: CustomPaint(
                painter: _LinePainter(
                  data: data,
                  grid: colors.rule,
                  day: colors.faint,
                  text: colors.muted,
                  textStyle: Theme.of(context).textTheme.bodySmall,
                  colors: [
                    for (final line in data.lines) modes.lineOf(line.key),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _LinePainter extends CustomPainter {
  _LinePainter({
    required this.data,
    required this.grid,
    required this.day,
    required this.text,
    required this.textStyle,
    required this.colors,
  });

  final LineChartData data;
  final Color grid;
  final Color day;
  final Color text;
  final TextStyle? textStyle;
  final List<Color> colors;

  void _label(Canvas canvas, String value, Offset at, {bool right = false}) {
    final painter = TextPainter(
      text: TextSpan(
        text: value,
        style: (textStyle ?? const TextStyle()).copyWith(
          fontSize: 11,
          color: text,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(
      canvas,
      right ? Offset(at.dx - painter.width, at.dy - painter.height / 2) : at,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    const left = 40.0;
    const top = 12.0;
    final right = size.width - 12;
    final bottom = size.height - 34;
    final count = data.count;
    double x(int i) => left + i / (count - 1) * (right - left);
    double y(double fraction) => bottom - fraction * (bottom - top);

    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    // The ticks of the axis, the first at the bottom.
    for (final (i, label) in data.ticks.indexed) {
      final fraction = i / (data.ticks.length - 1);
      canvas.drawLine(
        Offset(left, y(fraction)),
        Offset(right, y(fraction)),
        gridPaint,
      );
      _label(canvas, label, Offset(left - 6, y(fraction)), right: true);
    }
    // A dotted line and a name at the start of each day.
    final dayPaint = Paint()
      ..color = day.withValues(alpha: 0.6)
      ..strokeWidth = 1;
    for (var d = 0; d < data.days; d++) {
      final at = x(d * 24);
      for (var from = top; from < bottom; from += 6) {
        canvas.drawLine(
          Offset(at, from),
          Offset(at, (from + 2).clamp(top, bottom)),
          dayPaint,
        );
      }
      _label(canvas, 'Dia ${d + 1}', Offset(at + 4, bottom + 9));
    }
    for (final (index, line) in data.lines.indexed) {
      final paint = Paint()
        ..color = colors[index]
        ..style = PaintingStyle.stroke
        ..strokeWidth = line.dashed ? 2.4 : 2.8
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round;
      final path = Path();
      final fractions = line.fractions(data.max);
      for (var i = 0; i < fractions.length; i++) {
        final px = x(i);
        final py = y(fractions[i]);
        i == 0 ? path.moveTo(px, py) : path.lineTo(px, py);
      }
      if (!line.dashed) {
        canvas.drawPath(path, paint);
        continue;
      }
      for (final metric in path.computeMetrics()) {
        for (final span in dashSpans(metric.length)) {
          canvas.drawPath(metric.extractPath(span.dx, span.dy), paint);
        }
      }
    }
  }

  @override
  bool shouldRepaint(_LinePainter old) =>
      old.data != data ||
      old.grid != grid ||
      old.day != day ||
      old.text != text ||
      old.colors != colors;
}
