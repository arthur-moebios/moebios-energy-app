import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../common/sun_rest_style.dart';
import '../history/history_models.dart';
import 'planning_models.dart';

/// Height of the whole plot, the day labels included.
const planningPlotHeight = 232.0;

/// Left margin of the plot (the numbers of the vertical axis).
const planningPlotLeft = 30.0;

const _plotTop = 10.0;
const _axisHeight = 34.0;

/// Index of the day under [dx] (a position inside the plot widget).
int planningBucketAt(double dx, double width, int count) {
  final inner = width - planningPlotLeft;
  if (inner <= 0 || count <= 0) {
    return 0;
  }
  return ((dx - planningPlotLeft) / inner * count).floor().clamp(0, count - 1);
}

/// The top of the axis for these days.
double planningAxisMax(PlanningModel model) {
  final values = <double>[0.5];
  for (final day in model.days) {
    values
      ..add(day.sun.kwh ?? 0)
      ..add(day.rest.kwh ?? 0);
  }
  values
    ..add(model.sun.kwh ?? 0)
    ..add(model.rest.kwh ?? 0);
  return planningMax(values.reduce(math.max));
}

/// Two bars for every day, side by side: the sun hours and the rest of the
/// day that follows them. A dashed line marks the average of each, and a day
/// that is not complete is pale and hatched.
class PlanningBarsPainter extends CustomPainter {
  PlanningBarsPainter({
    required this.model,
    required this.colors,
    required this.textStyle,
    required this.max,
    this.selected,
  });

  final PlanningModel model;
  final SunRestColors colors;
  final TextStyle textStyle;
  final double max;
  final int? selected;

  @override
  void paint(Canvas canvas, Size size) {
    final days = model.days;
    final n = days.length;
    if (n == 0) {
      return;
    }
    final left = planningPlotLeft;
    final width = size.width - left;
    final height = size.height - _plotTop - _axisHeight;
    final bottom = _plotTop + height;
    double y(double value) => bottom - value.clamp(0, max) / max * height;
    final slot = width / n;

    final rule = Paint()
      ..color = colors.rule
      ..strokeWidth = 1;
    final axis = textStyle.copyWith(fontSize: 11, color: colors.faint);
    for (final value in [max, max / 2, 0.0]) {
      final at = y(value);
      canvas.drawLine(Offset(left, at), Offset(size.width, at), rule);
      _text(
        canvas,
        axisNumber(value),
        Offset(left - 6, at - 7),
        axis,
        align: TextAlign.right,
      );
    }

    if (selected != null && selected! >= 0 && selected! < n) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(left + selected! * slot, _plotTop, slot, height),
          const Radius.circular(6),
        ),
        Paint()..color = colors.ink.withValues(alpha: 0.08),
      );
    }

    final maxBar = size.width >= 560 ? 34.0 : 20.0;
    final barWidth = math.min(maxBar, math.max(3.0, (slot - 4) / 2));
    for (final (i, day) in days.indexed) {
      final centre = left + (i + 0.5) * slot;
      _bar(
        canvas,
        Rect.fromLTRB(
          centre - barWidth - 1,
          y(day.sun.kwh ?? 0),
          centre - 1,
          bottom,
        ),
        colors.sun,
        incomplete: !day.sun.isFinal,
      );
      _bar(
        canvas,
        Rect.fromLTRB(
          centre + 1,
          y(day.rest.kwh ?? 0),
          centre + 1 + barWidth,
          bottom,
        ),
        colors.rest,
        incomplete: !day.rest.isFinal,
      );
    }

    final avgSun = model.sun.kwh;
    final avgRest = model.rest.kwh;
    if (avgSun != null) {
      _average(
        canvas,
        size,
        left,
        y(avgSun),
        avgSun,
        colors.sunInk,
        below: false,
      );
    }
    if (avgRest != null) {
      final close = avgSun != null && (avgRest - avgSun).abs() / max < 0.12;
      _average(
        canvas,
        size,
        left,
        y(avgRest),
        avgRest,
        colors.restInk,
        below: close,
      );
    }

    _labels(canvas, size, left, slot, bottom);
  }

  void _bar(Canvas canvas, Rect rect, Color color, {required bool incomplete}) {
    final tall = math.max(rect.height, 0.0);
    if (tall <= 0) {
      return;
    }
    final bar = RRect.fromRectAndCorners(
      Rect.fromLTRB(
        rect.left,
        rect.bottom - math.max(tall, 2),
        rect.right,
        rect.bottom,
      ),
      topLeft: const Radius.circular(4),
      topRight: const Radius.circular(4),
    );
    canvas.drawRRect(
      bar,
      Paint()..color = incomplete ? color.withValues(alpha: 0.4) : color,
    );
    if (incomplete) {
      canvas.save();
      canvas.clipRRect(bar);
      final stripe = Paint()
        ..color = colors.surface.withValues(alpha: 0.7)
        ..strokeWidth = 1.6;
      final r = bar.outerRect;
      for (var x = r.left - r.height; x < r.right; x += 6) {
        canvas.drawLine(
          Offset(x, r.bottom),
          Offset(x + r.height, r.top),
          stripe,
        );
      }
      canvas.restore();
    }
  }

  void _average(
    Canvas canvas,
    Size size,
    double left,
    double at,
    double value,
    Color color, {
    required bool below,
  }) {
    final dash = Paint()
      ..color = color
      ..strokeWidth = 1.5;
    for (var x = left; x < size.width; x += 8) {
      canvas.drawLine(
        Offset(x, at),
        Offset(math.min(x + 4.5, size.width), at),
        dash,
      );
    }
    final painter = TextPainter(
      text: TextSpan(
        text: 'média ${histKwh(value)}',
        style: textStyle.copyWith(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final box = Rect.fromLTWH(
      size.width - painter.width - 12,
      below ? at + 3 : at - painter.height - 5,
      painter.width + 12,
      painter.height + 2,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(box, const Radius.circular(99)),
      Paint()..color = colors.surface.withValues(alpha: 0.92),
    );
    painter.paint(canvas, Offset(box.left + 6, box.top + 1));
  }

  void _labels(
    Canvas canvas,
    Size size,
    double left,
    double slot,
    double bottom,
  ) {
    final days = model.days;
    final n = days.length;
    final base = textStyle.copyWith(fontSize: 11, color: colors.muted);
    final small = textStyle.copyWith(fontSize: 10.5, color: colors.faint);
    for (final (i, day) in days.indexed) {
      final show = n <= 14 || (n - 1 - i) % 5 == 0;
      if (!show) {
        continue;
      }
      final isPick = i == selected;
      final style = isPick
          ? base.copyWith(fontWeight: FontWeight.w800, color: colors.ink)
          : base;
      final x = left + (i + 0.5) * slot;
      final p = dayParts(day.date);
      final number = p.day.toString().padLeft(2, '0');
      if (n <= 7) {
        _text(canvas, p.weekday, Offset(x, bottom + 5), style);
        _text(canvas, number, Offset(x, bottom + 19), isPick ? style : small);
      } else if (n <= 14) {
        _text(canvas, number, Offset(x, bottom + 5), style);
      } else {
        _text(
          canvas,
          dayMonth(day.date),
          Offset(x, bottom + 5),
          style,
          keepInside: size.width,
        );
      }
    }
  }

  @override
  bool shouldRepaint(PlanningBarsPainter old) =>
      old.model != model ||
      old.selected != selected ||
      old.colors != colors ||
      old.max != max;
}

void _text(
  Canvas canvas,
  String text,
  Offset at,
  TextStyle style, {
  TextAlign align = TextAlign.center,
  double? keepInside,
}) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout();
  var dx = switch (align) {
    TextAlign.right || TextAlign.end => at.dx - painter.width,
    TextAlign.center => at.dx - painter.width / 2,
    _ => at.dx,
  };
  if (keepInside != null) {
    dx = dx.clamp(0.0, math.max(0.0, keepInside - painter.width)).toDouble();
  }
  painter.paint(canvas, Offset(dx, at.dy));
}

/// One solar panel: filled when it is needed for the consumption, pale when
/// it is only needed to charge the battery too.
class PanelIconPainter extends CustomPainter {
  const PanelIconPainter({
    required this.solid,
    required this.colors,
    this.fill,
    this.stroke,
  });

  final bool solid;
  final SunRestColors colors;

  /// Another color for a filled panel (the new ones of a simulation).
  final Color? fill;
  final Color? stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 24;
    final sy = size.height / 34;
    canvas.scale(sx, sy);
    final body = RRect.fromRectAndRadius(
      const Rect.fromLTWH(1.5, 1.5, 21, 31),
      const Radius.circular(3),
    );
    canvas.drawRRect(
      body,
      Paint()
        ..color = solid
            ? (fill ?? colors.sun)
            : colors.sun.withValues(alpha: 0.18),
    );
    final lines = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..color = solid
          ? Colors.white.withValues(alpha: 0.7)
          : colors.sun.withValues(alpha: 0.55);
    for (final y in [12.0, 22.5]) {
      canvas.drawLine(Offset(1.5, y), Offset(22.5, y), lines);
    }
    for (final x in [8.5, 15.5]) {
      canvas.drawLine(Offset(x, 1.5), Offset(x, 32.5), lines);
    }
    canvas.drawRRect(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = solid ? (stroke ?? colors.sunInk) : colors.sun,
    );
  }

  @override
  bool shouldRepaint(PanelIconPainter old) =>
      old.solid != solid ||
      old.colors != colors ||
      old.fill != fill ||
      old.stroke != stroke;
}
