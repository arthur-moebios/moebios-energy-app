import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../common/sun_rest_style.dart';
import '../day/day_style.dart';
import '../day/day_timeline_charts.dart' show bucketAt, paintLabel;
import 'simulation_calc.dart' show jsIsNum, jsNumber;
import 'whatif_models.dart';

/// "O dia, hora a hora" of "Simular um dia": who feeds the house in every
/// quarter of an hour (one strip for each run), the level of the battery, the
/// moment the energy runs out and, touching the chart, what each run says for
/// that moment. The runs are the two of the answer: "Do jeito que está" and
/// "Com as mudanças"; when they draw the same day there is only one of
/// everything.

double _fraction(WhatIfAnswer answer, int epoch) =>
    (epoch - answer.windowStart!) / answer.windowSeconds;

/// The darker stripe of "sem energia".
const _stripeLight = Color(0xFF7C231A);
const _stripeDark = Color(0xFF5C1A12);

void _hatch(Canvas canvas, Rect rect, ReportPalette palette, bool dark) {
  canvas.save();
  canvas.clipRect(rect);
  canvas.drawRect(rect, Paint()..color = palette.absent);
  final stripe = Paint()
    ..color = (dark ? _stripeDark : _stripeLight).withValues(alpha: 0.75)
    ..strokeWidth = 4;
  for (var x = rect.left - rect.height; x < rect.right + rect.height; x += 11) {
    canvas.drawLine(
      Offset(x, rect.bottom),
      Offset(x + rect.height, rect.top),
      stripe,
    );
  }
  canvas.restore();
}

/// One strip: who feeds the house, left edge 0h, right edge 24h (or 48h).
class WhatIfTrackPainter extends CustomPainter {
  WhatIfTrackPainter({
    required this.answer,
    required this.variant,
    required this.palette,
    required this.dark,
    required this.emptyColor,
    required this.borderColor,
    required this.markColor,
    required this.ringColor,
    required this.textStyle,
    this.marker,
  });

  final WhatIfAnswer answer;
  final WhatIfVariant variant;
  final ReportPalette palette;
  final bool dark;
  final Color emptyColor;
  final Color borderColor;
  final Color markColor;
  final Color ringColor;
  final TextStyle textStyle;
  final WhatIfMarker? marker;

  Color _color(WhatIfKind kind) => switch (kind) {
    WhatIfKind.sun => palette.sun,
    WhatIfKind.battery => palette.battery,
    WhatIfKind.grid => palette.grid,
    WhatIfKind.none => palette.absent,
  };

  @override
  void paint(Canvas canvas, Size size) {
    final series = variant.series!;
    final frame = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(8),
    );
    canvas.save();
    canvas.clipRRect(frame);
    canvas.drawRect(Offset.zero & size, Paint()..color = emptyColor);
    for (final run in whatIfRuns<WhatIfKind>(variant.kinds)) {
      final left = _fraction(answer, series.t[run.from]) * size.width;
      final right =
          _fraction(answer, series.t[run.to] + series.step) * size.width;
      final rect = Rect.fromLTRB(left, 0, right, size.height);
      if (run.value == WhatIfKind.none) {
        _hatch(canvas, rect, palette, dark);
      } else {
        canvas.drawRect(rect, Paint()..color = _color(run.value));
      }
      _label(canvas, rect, run.value);
    }
    final mark = marker;
    if (mark != null) {
      final x = mark.fraction * size.width;
      final bar = RRect.fromRectAndRadius(
        Rect.fromLTRB(x - 2, 0, x + 2, size.height),
        const Radius.circular(2),
      );
      canvas.drawRRect(bar.inflate(1.5), Paint()..color = ringColor);
      canvas.drawRRect(bar, Paint()..color = markColor);
    }
    canvas.restore();
    canvas.drawRRect(
      frame.deflate(0.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = borderColor,
    );
  }

  /// The name inside the stretch, when it fits.
  void _label(Canvas canvas, Rect rect, WhatIfKind kind) {
    final painter = TextPainter(
      text: TextSpan(
        text: kind.label,
        style: textStyle.copyWith(
          color: kind == WhatIfKind.sun
              ? const Color(0xFF2F2204)
              : Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.2,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    if (painter.width + 10 > rect.width) {
      return;
    }
    painter.paint(
      canvas,
      Offset(
        rect.left + (rect.width - painter.width) / 2,
        rect.top + (rect.height - painter.height) / 2,
      ),
    );
  }

  @override
  bool shouldRepaint(WhatIfTrackPainter old) =>
      old.answer != answer ||
      old.variant != variant ||
      old.palette != palette ||
      old.dark != dark ||
      old.textStyle != textStyle ||
      old.marker != marker;
}

/// The level of the battery along the window, 0 to 100%, for the run "Do jeito
/// que está" (dashed, slate) and "Com as mudanças" (solid, red). The dots are
/// the touched moment.
class WhatIfCurvePainter extends CustomPainter {
  WhatIfCurvePainter({
    required this.answer,
    required this.palette,
    required this.backgroundColor,
    required this.gridColor,
    required this.tickColor,
    required this.labelColor,
    required this.borderColor,
    required this.ringColor,
    required this.textStyle,
    this.cursor,
  });

  final WhatIfAnswer answer;
  final ReportPalette palette;
  final Color backgroundColor;
  final Color gridColor;
  final Color tickColor;
  final Color labelColor;
  final Color borderColor;
  final Color ringColor;
  final TextStyle textStyle;
  final int? cursor;

  static const _top = 8.0;
  static const _bottom = 8.0;

  double _y(Size size, num percent) =>
      size.height -
      _bottom -
      (percent.clamp(0, 100) / 100) * (size.height - _top - _bottom);

  Path _line(Size size, WhatIfVariant variant) {
    final path = Path();
    for (final (i, (fraction, percent)) in whatIfLinePoints(
      answer,
      variant,
    ).indexed) {
      final x = fraction * size.width;
      final y = _y(size, percent);
      i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final frame = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(8),
    );
    canvas.save();
    canvas.clipRRect(frame);
    canvas.drawRect(Offset.zero & size, Paint()..color = backgroundColor);
    final grid = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (final percent in const [0, 50, 100]) {
      final y = _y(size, percent);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    final hours = answer.windowHours;
    final tick = Paint()
      ..color = tickColor
      ..strokeWidth = 1;
    for (var h = 6; h < hours; h += 6) {
      if (h != 24) {
        final x = size.width * h / hours;
        canvas.drawLine(Offset(x, 0), Offset(x, size.height), tick);
      }
    }
    if (hours > 24) {
      final x = size.width * 24 / hours;
      final dash = Paint()
        ..color = labelColor
        ..strokeWidth = 1;
      for (var y = 0.0; y < size.height; y += 6) {
        canvas.drawLine(
          Offset(x, y),
          Offset(x, math.min(y + 3, size.height)),
          dash,
        );
      }
    }
    final baseline = answer.baseline!;
    final scenario = answer.scenario!;
    if (!answer.single) {
      _dashed(
        canvas,
        _line(size, baseline),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeJoin = StrokeJoin.round
          ..color = palette.home,
        const [7, 5],
      );
    }
    canvas.drawPath(
      _line(size, scenario),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round
        ..color = palette.battery,
    );
    final at = cursor;
    if (at != null) {
      final x = (at + 0.5) / scenario.series!.length * size.width;
      void dot(WhatIfVariant variant, Color color) {
        final value = variant.series!.batteryPercent[at];
        if (!jsIsNum(value)) {
          return;
        }
        final center = Offset(x, _y(size, jsNumber(value)));
        canvas.drawCircle(center, 5.5, Paint()..color = ringColor);
        canvas.drawCircle(center, 3.5, Paint()..color = color);
      }

      if (!answer.single) {
        dot(baseline, palette.home);
      }
      dot(scenario, palette.battery);
    }
    canvas.restore();
    canvas.drawRRect(
      frame.deflate(0.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = borderColor,
    );
    // The scale: 100, 50 and 0 per cent, over a soft patch so the lines do not
    // run through the words.
    final style = textStyle.copyWith(fontSize: 10.5, color: labelColor);
    for (final (percent, shift) in const [(100, 1.0), (50, 7.0), (0, 15.0)]) {
      final painter = TextPainter(
        text: TextSpan(text: '$percent%', style: style),
        textDirection: TextDirection.ltr,
      )..layout();
      final y = _y(size, percent) - shift;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(3, y, painter.width + 8, painter.height + 1),
          const Radius.circular(4),
        ),
        Paint()..color = backgroundColor.withValues(alpha: 0.82),
      );
      painter.paint(canvas, Offset(7, y + 0.5));
    }
  }

  void _dashed(Canvas canvas, Path path, Paint paint, List<double> pattern) {
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      var on = true;
      var index = 0;
      while (distance < metric.length) {
        final length = pattern[index % pattern.length];
        if (on) {
          canvas.drawPath(
            metric.extractPath(
              distance,
              math.min(distance + length, metric.length),
            ),
            paint,
          );
        }
        distance += length;
        on = !on;
        index++;
      }
    }
  }

  @override
  bool shouldRepaint(WhatIfCurvePainter old) =>
      old.answer != answer ||
      old.cursor != cursor ||
      old.palette != palette ||
      old.backgroundColor != backgroundColor ||
      old.textStyle != textStyle;
}

/// The grid that went away (soft red, dashed edges) and the finger, over the
/// strips and the curve.
class WhatIfOverlayPainter extends CustomPainter {
  WhatIfOverlayPainter({
    required this.answer,
    required this.palette,
    required this.cursorColor,
    this.cursor,
  });

  final WhatIfAnswer answer;
  final ReportPalette palette;
  final Color cursorColor;
  final int? cursor;

  @override
  void paint(Canvas canvas, Size size) {
    final series = answer.scenario!.series!;
    final fill = Paint()..color = palette.absent.withValues(alpha: 0.10);
    final edge = Paint()
      ..color = palette.absent
      ..strokeWidth = 1.5;
    for (final run in whatIfOutageRuns(series)) {
      final left = _fraction(answer, series.t[run.from]) * size.width;
      final right =
          _fraction(answer, series.t[run.to] + series.step) * size.width;
      canvas.drawRect(Rect.fromLTRB(left, 0, right, size.height), fill);
      for (final x in [left + 0.75, right - 0.75]) {
        for (var y = 0.0; y < size.height; y += 6) {
          canvas.drawLine(
            Offset(x, y),
            Offset(x, math.min(y + 3.5, size.height)),
            edge,
          );
        }
      }
    }
    final at = cursor;
    if (at != null) {
      final x = (at + 0.5) / series.length * size.width;
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, size.height),
        Paint()
          ..color = cursorColor.withValues(alpha: 0.6)
          ..strokeWidth = 2,
      );
    }
  }

  @override
  bool shouldRepaint(WhatIfOverlayPainter old) =>
      old.answer != answer || old.cursor != cursor || old.palette != palette;
}

/// 0h, 6h, 12h, 18h and 24h (or up to 48h with "dia seguinte" under the first
/// 24h mark).
class WhatIfAxisPainter extends CustomPainter {
  WhatIfAxisPainter({
    required this.hours,
    required this.textColor,
    required this.textStyle,
  });

  final int hours;
  final Color textColor;
  final TextStyle textStyle;

  @override
  void paint(Canvas canvas, Size size) {
    final style = textStyle.copyWith(
      fontSize: 11,
      color: textColor,
      height: 1.2,
      fontFeatures: const [ui.FontFeature.tabularFigures()],
    );
    for (var h = 0; h <= hours; h += 6) {
      final text = h == hours && hours == 24 ? '24h' : '${h % 24}h';
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: TextDirection.ltr,
      )..layout();
      final x = h / hours * size.width;
      final dx = h == 0
          ? 0.0
          : h == hours
          ? size.width - painter.width
          : x - painter.width / 2;
      painter.paint(canvas, Offset(dx, 2));
    }
    if (hours > 24) {
      final painter = TextPainter(
        text: TextSpan(
          text: 'dia seguinte',
          style: style.copyWith(fontSize: 10.5, fontWeight: FontWeight.w700),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final x = 24 / hours * size.width;
      paintLabel(
        canvas,
        'dia seguinte',
        Offset(
          (x - painter.width / 2).clamp(0.0, size.width - painter.width),
          17,
        ),
        style: style.copyWith(fontSize: 10.5, fontWeight: FontWeight.w700),
      );
    }
  }

  @override
  bool shouldRepaint(WhatIfAxisPainter old) =>
      old.hours != hours ||
      old.textColor != textColor ||
      old.textStyle != textStyle;
}

// ---------------------------------------------------------------- the card

/// The whole chart with its legend and the reading of the touched moment right
/// under it.
class WhatIfChart extends StatefulWidget {
  const WhatIfChart({required this.answer, this.onRetry, super.key});

  final WhatIfAnswer answer;

  /// "Tentar de novo" under the message when there is no day to draw.
  final VoidCallback? onRetry;

  @override
  State<WhatIfChart> createState() => _WhatIfChartState();
}

class _WhatIfChartState extends State<WhatIfChart> {
  int? _cursor;

  @override
  void didUpdateWidget(WhatIfChart old) {
    super.didUpdateWidget(old);
    if (!identical(old.answer, widget.answer)) {
      _cursor = null;
    }
  }

  void _touch(int index) {
    if (index != _cursor) {
      setState(() => _cursor = index);
    }
  }

  @override
  Widget build(BuildContext context) {
    final answer = widget.answer;
    if (!answer.hasChart) {
      return Padding(
        padding: const EdgeInsets.only(top: 18),
        child: WhatIfNotice(
          key: const ValueKey('whatif-no-chart'),
          title: 'Sem desenho do dia',
          text: 'Não deu para montar o desenho deste dia. Tente de novo em instantes.',
          onRetry: widget.onRetry,
        ),
      );
    }
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final palette = ReportPalette.of(context);
    final colors = SunRestColors.of(context);
    final dark = colors.dark;
    final single = answer.single;
    final baseline = answer.baseline!;
    final scenario = answer.scenario!;
    final n = scenario.series!.length;
    final base = theme.textTheme.bodySmall ?? const TextStyle();
    final empty = dark
        ? scheme.surfaceContainerHighest.withValues(alpha: 0.5)
        : const Color(0xFFF1F4EE);
    final markerBaseline = answer.markerOf(baseline);
    final markerScenario = answer.markerOf(scenario);
    final tags = [
      for (final text in whatIfTagTexts(answer)) _EnergyOutTag(text: text),
    ];
    final hasOutage = whatIfOutageRuns(scenario.series!).isNotEmpty;
    final semantics = whatIfChartSemantics(answer);
    Widget strip(String name, WhatIfVariant variant, WhatIfMarker? marker) =>
        SizedBox(
          key: ValueKey('whatif-track-$name'),
          height: 28,
          width: double.infinity,
          child: CustomPaint(
            painter: WhatIfTrackPainter(
              answer: answer,
              variant: variant,
              palette: palette,
              dark: dark,
              emptyColor: empty,
              borderColor: scheme.outlineVariant,
              markColor: scheme.onSurface,
              ringColor: scheme.surface,
              textStyle: base,
              marker: marker,
            ),
          ),
        );
    final small = base.copyWith(color: colors.muted, fontSize: 11.5);
    final group = theme.textTheme.titleSmall?.copyWith(
      fontSize: 12.5,
      fontWeight: FontWeight.w700,
      color: colors.ink,
    );
    return Column(
      key: const ValueKey('whatif-chart'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 20),
        Text(
          'O dia, hora a hora',
          style: theme.textTheme.titleSmall?.copyWith(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: colors.ink,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          whatIfChartNote(answer),
          style: base.copyWith(fontSize: 12.5, color: colors.muted),
        ),
        const SizedBox(height: 4),
        Semantics(
          container: true,
          label: semantics,
          child: ExcludeSemantics(
            child: LayoutBuilder(
              builder: (context, constraints) => GestureDetector(
                key: const ValueKey('whatif-plot'),
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => _touch(
                  bucketAt(d.localPosition.dx, constraints.maxWidth, n),
                ),
                onHorizontalDragStart: (d) => _touch(
                  bucketAt(d.localPosition.dx, constraints.maxWidth, n),
                ),
                onHorizontalDragUpdate: (d) => _touch(
                  bucketAt(d.localPosition.dx, constraints.maxWidth, n),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text('Casa alimentada por', style: group),
                    ),
                    Stack(
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (single) ...[
                              const SizedBox(height: 6),
                              strip(
                                'sim',
                                scenario,
                                markerScenario ?? markerBaseline,
                              ),
                            ] else ...[
                              Padding(
                                padding: const EdgeInsets.only(
                                  top: 6,
                                  bottom: 3,
                                ),
                                child: Text(whatIfNowLabel, style: small),
                              ),
                              strip('now', baseline, markerBaseline),
                              Padding(
                                padding: const EdgeInsets.only(
                                  top: 6,
                                  bottom: 3,
                                ),
                                child: Text(whatIfSimLabel, style: small),
                              ),
                              strip('sim', scenario, markerScenario),
                            ],
                            Padding(
                              padding: const EdgeInsets.only(
                                top: 12,
                                bottom: 3,
                              ),
                              child: Text('Nível da bateria', style: group),
                            ),
                            SizedBox(
                              height: 160,
                              child: CustomPaint(
                                painter: WhatIfCurvePainter(
                                  answer: answer,
                                  palette: palette,
                                  backgroundColor: scheme.surface,
                                  gridColor: scheme.outlineVariant,
                                  tickColor: scheme.outlineVariant.withValues(
                                    alpha: 0.6,
                                  ),
                                  labelColor: colors.muted,
                                  borderColor: scheme.outlineVariant,
                                  ringColor: scheme.surface,
                                  textStyle: base,
                                  cursor: _cursor,
                                ),
                              ),
                            ),
                          ],
                        ),
                        Positioned.fill(
                          child: IgnorePointer(
                            child: CustomPaint(
                              painter: WhatIfOverlayPainter(
                                answer: answer,
                                palette: palette,
                                cursorColor: scheme.onSurface,
                                cursor: _cursor,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        ExcludeSemantics(
          child: SizedBox(
            height: answer.windowHours > 24 ? 34 : 20,
            child: CustomPaint(
              painter: WhatIfAxisPainter(
                hours: answer.windowHours,
                textColor: colors.muted,
                textStyle: base,
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        WhatIfInstant(answer: answer, index: _cursor),
        if (tags.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 6, children: tags),
        ],
        const SizedBox(height: 10),
        ExcludeSemantics(
          child: Wrap(
            spacing: 14,
            runSpacing: 6,
            children: [
              LegendKey(
                label: WhatIfKind.sun.label,
                swatch: LegendKey.box(palette.sun),
              ),
              LegendKey(
                label: WhatIfKind.battery.label,
                swatch: LegendKey.box(palette.battery),
              ),
              LegendKey(
                label: WhatIfKind.grid.label,
                swatch: LegendKey.box(palette.grid),
              ),
              LegendKey(
                label: WhatIfKind.none.label,
                swatch: LegendKey.box(palette.absent, hatched: true),
              ),
              if (hasOutage)
                LegendKey(
                  label: 'Rede fora',
                  swatch: _OutageSwatch(palette.absent),
                ),
              if (!single) ...[
                LegendKey(
                  label: 'Bateria: ${whatIfFirstLower(whatIfNowLabel)}',
                  swatch: LegendKey.line(palette.home, dashed: true),
                ),
                LegendKey(
                  label: 'Bateria: ${whatIfFirstLower(whatIfSimLabel)}',
                  swatch: LegendKey.line(palette.battery),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Dourado: o sol sozinho sustenta a casa naquele momento.',
          style: base.copyWith(fontSize: 12.5, color: colors.muted),
        ),
      ],
    );
  }
}

/// "Do jeito que está: a energia acaba às 14:30 (dia seguinte)".
class _EnergyOutTag extends StatelessWidget {
  const _EnergyOutTag({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = SunRestColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final palette = colors.palette;
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 6, 12, 6),
      decoration: BoxDecoration(
        color: palette.absent.withValues(alpha: colors.dark ? 0.2 : 0.1),
        border: Border.all(
          color: palette.absent.withValues(alpha: colors.dark ? 0.5 : 0.35),
        ),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            margin: const EdgeInsets.only(top: 1),
            width: 4,
            height: 17,
            decoration: BoxDecoration(
              color: scheme.onSurface,
              borderRadius: BorderRadius.circular(2),
              boxShadow: [BoxShadow(color: scheme.surface, spreadRadius: 1.5)],
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                height: 1.35,
                color: palette.absentInk,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// "Rede fora": the soft red with dashed edges.
class _OutageSwatch extends StatelessWidget {
  const _OutageSwatch(this.color);

  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: const Size(14, 12),
    painter: _OutageSwatchPainter(color),
  );
}

class _OutageSwatchPainter extends CustomPainter {
  const _OutageSwatchPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(3)),
      Paint()..color = color.withValues(alpha: 0.16),
    );
    final edge = Paint()
      ..color = color
      ..strokeWidth = 1.5;
    for (final x in [0.75, size.width - 0.75]) {
      for (var y = 0.0; y < size.height; y += 4) {
        canvas.drawLine(
          Offset(x, y),
          Offset(x, math.min(y + 2.2, size.height)),
          edge,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_OutageSwatchPainter old) => old.color != color;
}

/// A short message in a soft box (used inside the result).
class WhatIfNotice extends StatelessWidget {
  const WhatIfNotice({
    required this.title,
    required this.text,
    this.onRetry,
    super.key,
  });

  final String title;
  final String text;

  /// "Tentar de novo", when asking again may help.
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = SunRestColors.of(context);
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.soft,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Text(
            title,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          Text(
            text,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(color: colors.muted),
          ),
          if (onRetry != null) ...[
            const SizedBox(height: 12),
            OutlinedButton(
              key: const ValueKey('whatif-chart-retry'),
              onPressed: onRetry,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(48, 48),
                padding: const EdgeInsets.symmetric(horizontal: 18),
              ),
              child: const Text('Tentar de novo'),
            ),
          ],
        ],
      ),
    );
  }
}

// ------------------------------------------------------- the touched moment

/// The moment under the finger, and what each run says about it: who feeds the
/// house, the battery, the consumption, the sun and whether the grid is there.
/// Without a touch, an invitation to touch.
class WhatIfInstant extends StatelessWidget {
  const WhatIfInstant({required this.answer, required this.index, super.key});

  final WhatIfAnswer answer;
  final int? index;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final i = index;
    final Widget content;
    if (i == null) {
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Veja cada hora do dia', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          const ReportChip(text: 'Toque ou arraste sobre o gráfico.'),
        ],
      );
    } else {
      final data = whatIfInstant(answer, i);
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: 8,
            children: [
              Text(
                data.clock,
                key: const ValueKey('whatif-instant-time'),
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.4,
                  fontFeatures: [ui.FontFeature.tabularFigures()],
                ),
              ),
              if (data.nextDay)
                Text(
                  'dia seguinte',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
          for (final row in data.rows) _row(context, row),
        ],
      );
    }
    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        key: const ValueKey('whatif-instant'),
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest.withValues(
            alpha: dark ? 0.4 : 0.55,
          ),
          borderRadius: BorderRadius.circular(16),
        ),
        child: content,
      ),
    );
  }

  Widget _row(BuildContext context, WhatIfInstantRow row) {
    final theme = Theme.of(context);
    final palette = ReportPalette.of(context);
    (Color, Color) colors(WhatIfKind kind) => switch (kind) {
      WhatIfKind.sun => (palette.sun, palette.sunInk),
      WhatIfKind.battery => (palette.battery, palette.batteryInk),
      WhatIfKind.grid => (palette.grid, palette.gridInk),
      WhatIfKind.none => (palette.absent, palette.absentInk),
    };
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (row.name != null) ...[
            Text(
              row.name!,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 5),
          ],
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final chip in row.chips)
                chip.tint == null
                    ? ReportChip(text: chip.text, value: chip.value)
                    : ReportChip(
                        text: chip.text,
                        value: chip.value,
                        color: colors(chip.tint!).$1,
                        ink: colors(chip.tint!).$2,
                      ),
            ],
          ),
        ],
      ),
    );
  }
}
