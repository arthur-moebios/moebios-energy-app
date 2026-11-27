import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'mode_models.dart';

/// Colors of the two compared scenarios; B is also dashed so the lines do not
/// depend on color alone.
const Color modesColorA = Color(0xFF2E6B43);
const Color modesColorB = Color(0xFF287BA6);
const Color modesSolar = Color(0xFFC98A12);
const Color modesBattery = Color(0xFF416F2C);
const Color modesGrid = Color(0xFF287BA6);

/// Stacked bar (sol, bateria, rede) of how the house consumption is served.
class ModesBalanceBar extends StatelessWidget {
  const ModesBalanceBar({required this.scenario, super.key});

  final ModesScenario scenario;

  @override
  Widget build(BuildContext context) {
    final balance = scenario.balance;
    final total = balance.total;
    final parts = [
      ('Sol', balance.solarToLoad, modesSolar),
      ('Bateria', balance.batteryToLoad, modesBattery),
      ('Rede', balance.gridToLoad, modesGrid),
    ];
    final theme = Theme.of(context);
    return Semantics(
      container: true,
      label:
          'Quem atende a casa em ${scenario.label}: '
          '${balance.text.isEmpty ? 'sem dados' : balance.text}',
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              scenario.label,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                height: 22,
                child: total <= 0.0001
                    ? ColoredBox(
                        color: theme.colorScheme.surfaceContainerHighest,
                      )
                    : Row(
                        children: [
                          for (final part in parts)
                            if (part.$2 > 0.0001)
                              Expanded(
                                flex: math.max(
                                  1,
                                  (part.$2 / total * 1000).round(),
                                ),
                                child: ColoredBox(
                                  color: part.$3,
                                  child: const SizedBox.expand(),
                                ),
                              ),
                        ],
                      ),
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 14,
              runSpacing: 2,
              children: [
                for (final part in parts)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: part.$3,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        '${part.$1} ${formatDecimal(part.$2, 1)} kWh',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
              ],
            ),
            if (balance.note.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                balance.note,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Two-line chart over 72 hours (3 days). [maxY] null means 0..100 (percent).
class ModesLineChart extends StatelessWidget {
  const ModesLineChart({
    required this.title,
    required this.hint,
    required this.unit,
    required this.a,
    required this.b,
    required this.labelA,
    required this.labelB,
    this.maxY,
    super.key,
  });

  final String title;
  final String hint;
  final String unit;
  final List<double> a;
  final List<double> b;
  final String labelA;
  final String labelB;
  final double? maxY;

  String get _semantics {
    String summary(String label, List<double> values) {
      if (values.isEmpty) {
        return '$label sem dados';
      }
      final low = values.reduce(math.min);
      final high = values.reduce(math.max);
      return '$label vai de ${formatDecimal(low, 1)} a ${formatDecimal(high, 1)} $unit';
    }

    return '$title em 3 dias de rotina (72 horas). ${summary(labelA, a)}. ${summary(labelB, b)}.';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final top = maxY ?? 100;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: theme.textTheme.titleSmall),
        Text(
          hint,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 8),
        Semantics(
          image: true,
          label: _semantics,
          child: ExcludeSemantics(
            child: SizedBox(
              height: 160,
              width: double.infinity,
              child: CustomPaint(
                painter: _LineChartPainter(
                  a: a,
                  b: b,
                  maxY: top <= 0 ? 1 : top,
                  unit: unit,
                  gridColor: theme.colorScheme.outlineVariant,
                  textColor: theme.colorScheme.onSurfaceVariant,
                  textStyle: theme.textTheme.bodySmall,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _LineChartPainter extends CustomPainter {
  _LineChartPainter({
    required this.a,
    required this.b,
    required this.maxY,
    required this.unit,
    required this.gridColor,
    required this.textColor,
    required this.textStyle,
  });

  final List<double> a;
  final List<double> b;
  final double maxY;
  final String unit;
  final Color gridColor;
  final Color textColor;
  final TextStyle? textStyle;

  void _label(Canvas canvas, String text, Offset at, {bool right = true}) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: (textStyle ?? const TextStyle()).copyWith(
          fontSize: 10,
          color: textColor,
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
    const left = 38.0;
    const bottom = 18.0;
    final plot = Rect.fromLTWH(
      left,
      4,
      size.width - left - 4,
      size.height - bottom - 4,
    );
    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (var i = 0; i <= 4; i++) {
      final y = plot.bottom - plot.height * i / 4;
      canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), gridPaint);
      final value = maxY * i / 4;
      _label(
        canvas,
        maxY > 20 ? value.round().toString() : formatDecimal(value, 1),
        Offset(plot.left - 4, y),
      );
    }
    // Day separators and labels.
    for (var day = 0; day < 3; day++) {
      final x = plot.left + plot.width * day / 3;
      if (day > 0) {
        canvas.drawLine(Offset(x, plot.top), Offset(x, plot.bottom), gridPaint);
      }
      _label(
        canvas,
        'dia ${day + 1}',
        Offset(x + 3, plot.bottom + 3),
        right: false,
      );
    }

    void line(List<double> values, Color color, {bool dashed = false}) {
      if (values.length < 2) {
        return;
      }
      final paint = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeJoin = StrokeJoin.round;
      final path = Path();
      for (var i = 0; i < values.length; i++) {
        final x = plot.left + plot.width * i / (values.length - 1);
        final y =
            plot.bottom - plot.height * (values[i] / maxY).clamp(0.0, 1.0);
        i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
      }
      if (!dashed) {
        canvas.drawPath(path, paint);
        return;
      }
      for (final metric in path.computeMetrics()) {
        var distance = 0.0;
        while (distance < metric.length) {
          canvas.drawPath(
            metric.extractPath(distance, math.min(distance + 6, metric.length)),
            paint,
          );
          distance += 10;
        }
      }
    }

    line(a, modesColorA);
    line(b, modesColorB, dashed: true);
  }

  @override
  bool shouldRepaint(_LineChartPainter old) =>
      old.a != a ||
      old.b != b ||
      old.maxY != maxY ||
      old.gridColor != gridColor ||
      old.textColor != textColor;
}

class ModesChartLegend extends StatelessWidget {
  const ModesChartLegend({
    required this.labelA,
    required this.labelB,
    super.key,
  });

  final String labelA;
  final String labelB;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 16,
    children: [
      _item(context, labelA, modesColorA, false),
      _item(context, labelB, modesColorB, true),
    ],
  );

  Widget _item(BuildContext context, String label, Color color, bool dashed) =>
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 26,
            height: 8,
            child: CustomPaint(painter: _LegendPainter(color, dashed)),
          ),
          const SizedBox(width: 6),
          Text(label, style: Theme.of(context).textTheme.bodySmall),
        ],
      );
}

class _LegendPainter extends CustomPainter {
  _LegendPainter(this.color, this.dashed);

  final Color color;
  final bool dashed;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2.5;
    final y = size.height / 2;
    if (!dashed) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
      return;
    }
    for (var x = 0.0; x < size.width; x += 8) {
      canvas.drawLine(
        Offset(x, y),
        Offset(math.min(x + 5, size.width), y),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_LegendPainter old) =>
      old.color != color || old.dashed != dashed;
}
