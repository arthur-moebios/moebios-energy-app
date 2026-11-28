import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../day/day_style.dart';
import 'battery_view_models.dart';

/// Colors of the Bateria tab: the convention of the site (discharging red,
/// charging green, grid green, sun gold, house slate), the three level colors
/// of the gauge and the ink of the projection lines.
class BatteryColors {
  const BatteryColors._({
    required this.report,
    required this.levelHigh,
    required this.levelLow,
    required this.line,
    required this.lineAlt,
    required this.past,
    required this.night,
    required this.track,
    required this.hatch,
  });

  static const BatteryColors light = BatteryColors._(
    report: ReportPalette.light,
    levelHigh: Color(0xFF4B9A36),
    levelLow: Color(0xFFD4891A),
    line: Color(0xFF203126),
    lineAlt: Color(0xFF6B7C70),
    past: Color(0xFF8D9B91),
    night: Color(0x1726344A),
    track: Color(0xFFE6EBE2),
    hatch: Color(0xFF9AA79D),
  );

  static const BatteryColors dark = BatteryColors._(
    report: ReportPalette.dark,
    levelHigh: Color(0xFF6DBB52),
    levelLow: Color(0xFFE8A23A),
    line: Color(0xFFE3EDE6),
    lineAlt: Color(0xFF9DB0A3),
    past: Color(0xFF7F9086),
    night: Color(0x40000000),
    track: Color(0xFF2B352D),
    hatch: Color(0xFF6E7B71),
  );

  static BatteryColors of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? dark : light;

  final ReportPalette report;
  final Color levelHigh;
  final Color levelLow;

  /// The ink of the projection lines and dots.
  final Color line;
  final Color lineAlt;
  final Color past;
  final Color night;
  final Color track;
  final Color hatch;

  Color levelColor(String level) => switch (level) {
    'near_reserve' => report.battery,
    'low' => levelLow,
    _ => levelHigh,
  };
}

// ------------------------------------------------------------- time helpers

({int hour, int minute, int weekday, int day}) _local(int epoch, int offset) {
  final moment = DateTime.fromMillisecondsSinceEpoch(
    epoch * 1000,
    isUtc: true,
  ).add(Duration(minutes: offset));
  return (
    hour: moment.hour,
    minute: moment.minute,
    weekday: moment.weekday,
    day: moment.day,
  );
}

const _weekdays = ['seg', 'ter', 'qua', 'qui', 'sex', 'sáb', 'dom'];

/// "14:48", "ontem 14:22", "sex 02:40", "25/11 08:00": the hour with the day in
/// words when it is not today.
String dayClockText(int epoch, int now, int offset) {
  final clock = clockText(epoch, offset);
  DateTime day(int e) {
    final m = DateTime.fromMillisecondsSinceEpoch(
      e * 1000,
      isUtc: true,
    ).add(Duration(minutes: offset));
    return DateTime.utc(m.year, m.month, m.day);
  }

  final diff = day(epoch).difference(day(now)).inDays;
  if (diff == 0) {
    return clock;
  }
  if (diff == -1) {
    return 'ontem $clock';
  }
  if (diff == 1) {
    return 'amanhã $clock';
  }
  final moment = DateTime.fromMillisecondsSinceEpoch(
    epoch * 1000,
    isUtc: true,
  ).add(Duration(minutes: offset));
  if (diff.abs() <= 6) {
    return '${_weekdays[moment.weekday - 1]} $clock';
  }
  final d = moment.day.toString().padLeft(2, '0');
  final m = moment.month.toString().padLeft(2, '0');
  return '$d/$m $clock';
}

/// A whole hour that gets a mark on a time axis.
typedef AxisTick = ({int epoch, int hour, int weekday, int day});

/// Whole-hour marks between [from] and [to], at most about [maxLabels] of them
/// (steps of 1, 2, 3, 4, 6, 12, 24 or 48 hours).
List<AxisTick> axisTicks(int from, int to, int maxLabels, int offset) {
  final spanHours = (to - from) / 3600;
  const steps = [1, 2, 3, 4, 6, 12, 24, 48];
  final step = steps.firstWhere(
    (s) => spanHours / s <= maxLabels,
    orElse: () => 48,
  );
  final out = <AxisTick>[];
  for (var t = (from / 3600).ceil() * 3600; t <= to; t += 3600) {
    final p = _local(t, offset);
    if (p.minute != 0) {
      continue;
    }
    if (step >= 24) {
      if (p.hour != 0) {
        continue;
      }
    } else if (p.hour % step != 0) {
      continue;
    }
    out.add((epoch: t, hour: p.hour, weekday: p.weekday, day: p.day));
  }
  return out;
}

List<AxisTick> _inner(int from, int to, int maxLabels, int offset) =>
    axisTicks(from, to, maxLabels, offset).where((k) {
      final fraction = (k.epoch - from) / (to - from);
      return fraction > 0.04 && fraction < 0.96;
    }).toList();

/// Hour labels under a chart ("15h", "sáb 21" at midnights of long spans).
class TimeAxisPainter extends CustomPainter {
  TimeAxisPainter({
    required this.from,
    required this.to,
    required this.maxLabels,
    required this.offsetMinutes,
    required this.color,
    required this.textStyle,
  });

  final int from;
  final int to;
  final int maxLabels;
  final int offsetMinutes;
  final Color color;
  final TextStyle textStyle;

  @override
  void paint(Canvas canvas, Size size) {
    final longSpan = to - from > 20 * 3600;
    for (final tick in _inner(from, to, maxLabels, offsetMinutes)) {
      final midnight = tick.hour == 0 && longSpan;
      final text = midnight
          ? '${_weekdays[tick.weekday - 1]} ${tick.day}'
          : '${tick.hour}h';
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: textStyle.copyWith(
            fontSize: 11,
            color: color,
            fontWeight: midnight ? FontWeight.w700 : FontWeight.w400,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final x = (tick.epoch - from) / (to - from) * size.width;
      painter.paint(canvas, Offset(x - painter.width / 2, 2));
    }
  }

  @override
  bool shouldRepaint(TimeAxisPainter old) =>
      old.from != from ||
      old.to != to ||
      old.color != color ||
      old.textStyle != textStyle;
}

/// A pill with [text] centered on [x] (clamped to the width) at [y].
void _pill(
  Canvas canvas,
  Size size,
  String text,
  double x,
  double y, {
  required Color fill,
  required Color ink,
  required TextStyle style,
  double fontSize = 11.5,
  FontWeight weight = FontWeight.w700,
  Color? border,
}) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: style.copyWith(
        fontSize: fontSize,
        color: ink,
        fontWeight: weight,
        height: 1.1,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  final width = painter.width + 14;
  final height = painter.height + 8;
  final left = (x - width / 2)
      .clamp(0.0, math.max(0.0, size.width - width))
      .toDouble();
  final rect = RRect.fromRectAndRadius(
    Rect.fromLTWH(left, y, width, height),
    const Radius.circular(99),
  );
  canvas.drawRRect(rect, Paint()..color = fill);
  if (border != null) {
    canvas.drawRRect(
      rect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = border,
    );
  }
  painter.paint(canvas, Offset(left + 7, y + 4));
}

void _dashed(
  Canvas canvas,
  Offset a,
  Offset b,
  Paint paint, {
  double dash = 7,
  double gap = 5,
}) {
  final total = (b - a).distance;
  if (total <= 0) {
    return;
  }
  final step = (b - a) / total;
  var at = 0.0;
  while (at < total) {
    final end = math.min(at + dash, total);
    canvas.drawLine(a + step * at, a + step * end, paint);
    at += dash + gap;
  }
}

void _dot(Canvas canvas, Offset at, Color color, Color ring, {double r = 4.5}) {
  canvas.drawCircle(at, r + 2, Paint()..color = ring);
  canvas.drawCircle(at, r, Paint()..color = color);
}

/// Linear value of a polyline at [t] (null outside it).
double? valueAt(List<(int, double)> points, double t) {
  if (points.length < 2 || t < points.first.$1 || t > points.last.$1) {
    return null;
  }
  for (var i = 1; i < points.length; i++) {
    if (t <= points[i].$1) {
      final (t0, v0) = points[i - 1];
      final (t1, v1) = points[i];
      return t1 == t0 ? v1 : v0 + (v1 - v0) * (t - t0) / (t1 - t0);
    }
  }
  return points.last.$2;
}

// ----------------------------------------------------------------- gauge

/// The half-circle level meter: the charge in the level color, the reserve
/// hatched and marked, 0% and 100% at the ends.
class BatteryGaugePainter extends CustomPainter {
  BatteryGaugePainter({
    required this.percent,
    required this.fillColor,
    required this.trackColor,
    required this.hatchColor,
    required this.tickColor,
    required this.textStyle,
    required this.labelColor,
    this.reserve,
    this.progress = 1,
  });

  final double percent;
  final double? reserve;
  final Color fillColor;
  final Color trackColor;
  final Color hatchColor;
  final Color tickColor;
  final TextStyle textStyle;
  final Color labelColor;

  /// 0..1: how much of the fill is drawn (the sweep when it appears).
  final double progress;

  static const _center = Offset(120, 118);
  static const _radius = 98.0;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 240, size.height / 142);
    final rect = Rect.fromCircle(center: _center, radius: _radius);
    final p = percent.clamp(0.0, 100.0);
    final res = (reserve ?? 0).clamp(0.0, 100.0);
    Paint stroke(Color color) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 20
      ..color = color;
    canvas.drawArc(rect, math.pi, math.pi, false, stroke(trackColor));
    final sweep = math.pi * math.max(p - res, 0) / 100 * progress;
    if (sweep > 0) {
      canvas.drawArc(
        rect,
        math.pi + math.pi * res / 100,
        sweep,
        false,
        stroke(fillColor),
      );
    }
    if (res > 0) {
      final reserveSweep = math.pi * res / 100;
      final ring = Path()
        ..arcTo(
          Rect.fromCircle(center: _center, radius: _radius + 10),
          math.pi,
          reserveSweep,
          true,
        )
        ..arcTo(
          Rect.fromCircle(center: _center, radius: _radius - 10),
          math.pi + reserveSweep,
          -reserveSweep,
          false,
        )
        ..close();
      canvas.save();
      canvas.clipPath(ring);
      canvas.drawPath(ring, Paint()..color = trackColor);
      final stripe = Paint()
        ..color = hatchColor
        ..strokeWidth = 2.4;
      for (var x = 6.0; x < 60; x += 6) {
        canvas.drawLine(
          Offset(_center.dx - _radius - 14 + x, _center.dy + 8),
          Offset(_center.dx - _radius - 14 + x + 30, _center.dy - 30),
          stripe,
        );
      }
      canvas.restore();
      final a = math.pi * (1 - res / 100);
      canvas.drawLine(
        Offset(
          _center.dx + (_radius - 15) * math.cos(a),
          _center.dy - (_radius - 15) * math.sin(a),
        ),
        Offset(
          _center.dx + (_radius + 15) * math.cos(a),
          _center.dy - (_radius + 15) * math.sin(a),
        ),
        Paint()
          ..color = tickColor
          ..strokeWidth = 2.5
          ..strokeCap = StrokeCap.round,
      );
    }
    for (final (x, text) in [
      (_center.dx - _radius, '0%'),
      (_center.dx + _radius, '100%'),
    ]) {
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: textStyle.copyWith(fontSize: 11, color: labelColor),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      painter.paint(canvas, Offset(x - painter.width / 2, _center.dy + 14));
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(BatteryGaugePainter old) =>
      old.percent != percent ||
      old.reserve != reserve ||
      old.progress != progress ||
      old.fillColor != fillColor ||
      old.trackColor != trackColor ||
      old.textStyle != textStyle;
}

// -------------------------------------------------------- outage projection

/// The projection of the charge if the grid falls: the two curves, night,
/// the sun that would help, the reserve and, while the grid is out, the charge
/// measured so far.
class BatteryOutagePainter extends CustomPainter {
  BatteryOutagePainter({
    required this.chart,
    required this.colors,
    required this.textStyle,
    required this.gridColor,
    required this.labelColor,
    required this.surface,
    required this.offsetMinutes,
    this.cursor,
  });

  final OutageChart chart;
  final BatteryColors colors;
  final TextStyle textStyle;
  final Color gridColor;
  final Color labelColor;
  final Color surface;
  final int offsetMinutes;

  /// 0..1 along the chart.
  final double? cursor;

  static const _top = 12.0;
  static const _bottom = 4.0;

  /// Height of the band above the plot that holds the "agora" tag.
  static const tagBand = 22.0;

  double _y(double percent, Size size) =>
      size.height -
      _bottom -
      percent.clamp(0.0, 100.0) / 100 * (size.height - _top - _bottom);

  @override
  void paint(Canvas canvas, Size full) {
    final c = chart;
    final span = (c.to - c.from).toDouble();
    if (span <= 0) {
      return;
    }
    final size = Size(full.width, full.height - tagBand);
    double x(num t) => (t - c.from) / span * size.width;
    _pill(
      canvas,
      full,
      'agora',
      c.from < c.now - 60 ? x(c.now) : 26,
      0,
      fill: colors.line,
      ink: surface,
      style: textStyle,
      fontSize: 10.5,
    );
    canvas.save();
    canvas.translate(0, tagBand);
    double xClamped(num t) => x(t).clamp(0.0, size.width);
    final night = Paint()..color = colors.night;
    for (final (a, b) in c.night) {
      canvas.drawRect(
        Rect.fromLTRB(xClamped(a), 0, xClamped(b), size.height),
        night,
      );
    }
    if (c.sun.available) {
      final band = Paint()..color = colors.report.sun.withValues(alpha: 0.17);
      final edge = Paint()..color = colors.report.sun.withValues(alpha: 0.8);
      for (final (a, b) in c.sun.bands) {
        final rect = Rect.fromLTRB(xClamped(a), 0, xClamped(b), size.height);
        canvas.drawRect(rect, band);
        canvas.drawRect(Rect.fromLTWH(rect.left, 0, rect.width, 5), edge);
      }
    }
    final grid = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (final level in [100.0, 50.0, 0.0]) {
      canvas.drawLine(
        Offset(0, _y(level, size)),
        Offset(size.width, _y(level, size)),
        grid,
      );
    }
    for (final tick in _inner(c.from, c.to, 7, offsetMinutes)) {
      canvas.drawLine(
        Offset(x(tick.epoch), 0),
        Offset(x(tick.epoch), size.height),
        Paint()
          ..color = gridColor.withValues(alpha: 0.6)
          ..strokeWidth = 1,
      );
    }
    final reserveY = _y(c.reservePercent, size);
    _dashed(
      canvas,
      Offset(0, reserveY),
      Offset(size.width, reserveY),
      Paint()
        ..color = labelColor
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round,
      dash: 1,
      gap: 5,
    );

    Path pathOf(List<(int, double)> points) {
      final path = Path();
      for (var i = 0; i < points.length; i++) {
        final point = Offset(x(points[i].$1), _y(points[i].$2, size));
        if (i == 0) {
          path.moveTo(point.dx, point.dy);
        } else {
          path.lineTo(point.dx, point.dy);
        }
      }
      return path;
    }

    Paint lineStroke(Color color, double width) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round
      ..strokeWidth = width
      ..color = color;
    if (c.past.length > 1) {
      canvas.drawPath(pathOf(c.past), lineStroke(colors.past, 3.4));
    }
    for (final curve in c.curves.reversed) {
      if (curve.points.length < 2) {
        continue;
      }
      if (curve.isNormal) {
        final points = [
          for (final p in curve.points) Offset(x(p.$1), _y(p.$2, size)),
        ];
        for (var i = 1; i < points.length; i++) {
          _dashed(
            canvas,
            points[i - 1],
            points[i],
            lineStroke(colors.lineAlt, 2.2),
          );
        }
      } else {
        canvas.drawPath(pathOf(curve.points), lineStroke(colors.line, 2.4));
      }
    }

    // Y labels.
    void yLabel(String text, double y, {bool strong = false}) {
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: textStyle.copyWith(
            fontSize: 10.5,
            color: labelColor,
            height: 1.1,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final rect = Rect.fromLTWH(3, y, painter.width + 8, painter.height + 3);
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(4)),
        Paint()..color = surface.withValues(alpha: 0.85),
      );
      painter.paint(canvas, Offset(rect.left + 4, rect.top + 1.5));
    }

    yLabel('100%', _y(100, size) + 1);
    if ((c.reservePercent - 50).abs() > 11) {
      yLabel('50%', _y(50, size) - 8);
    }
    yLabel('Reserva ${wholeText(c.reservePercent)}%', reserveY - 17);

    // Now.
    if (c.from < c.now - 60) {
      canvas.drawLine(
        Offset(x(c.now), -tagBand + 18),
        Offset(x(c.now), size.height),
        Paint()
          ..color = colors.line
          ..strokeWidth = 2,
      );
    }

    // Where each curve ends.
    final ends = <({OutageCurve curve, double x, double y})>[
      for (final curve in c.curves)
        if (curve.points.isNotEmpty)
          (
            curve: curve,
            x: x(curve.points.last.$1),
            y: _y(curve.points.last.$2, size),
          ),
    ]..sort((a, b) => a.x.compareTo(b.x));
    for (var i = 0; i < ends.length; i++) {
      final end = ends[i];
      final lift = i > 0 && (end.x - ends[i - 1].x).abs() < size.width * 0.2
          ? 26.0
          : 0.0;
      _dot(
        canvas,
        Offset(end.x, end.y),
        end.curve.isNormal ? colors.lineAlt : colors.line,
        surface,
      );
      final text = end.curve.beyondHorizon || end.curve.endsAt == null
          ? 'passa de ${c.horizonHours} h'
          : clockText(end.curve.endsAt!, offsetMinutes);
      final below = end.y < 18;
      _pill(
        canvas,
        size,
        text,
        end.x,
        below ? end.y + 10 + lift : end.y - 30 - lift,
        fill: surface,
        ink: colors.line,
        style: textStyle,
        border: gridColor,
      );
    }
    _dot(
      canvas,
      Offset(x(c.now), _y(c.startPercent, size)),
      colors.line,
      surface,
    );

    // The finger.
    final f = cursor;
    if (f != null) {
      final t = c.from + f * span;
      final cx = f * size.width;
      canvas.drawLine(
        Offset(cx, 0),
        Offset(cx, size.height),
        Paint()
          ..color = colors.line.withValues(alpha: 0.6)
          ..strokeWidth = 2,
      );
      for (final curve in c.curves) {
        var v = t >= c.now ? valueAt(curve.points, t) : null;
        if (v == null && !curve.isNormal && t < c.now) {
          v = valueAt(c.past, t);
        }
        if (v != null) {
          _dot(
            canvas,
            Offset(cx, _y(v, size)),
            curve.isNormal ? colors.lineAlt : colors.line,
            surface,
          );
        }
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(BatteryOutagePainter old) =>
      old.chart != chart ||
      old.cursor != cursor ||
      old.colors != colors ||
      old.textStyle != textStyle ||
      old.gridColor != gridColor;
}

// ----------------------------------------------------------------- history

/// The charge in % over a range, with the stretches without grid, on the
/// battery and charging behind it, and the lowest and highest marks.
class BatteryHistoryPainter extends CustomPainter {
  BatteryHistoryPainter({
    required this.range,
    required this.colors,
    required this.textStyle,
    required this.gridColor,
    required this.labelColor,
    required this.surface,
    required this.offsetMinutes,
    this.cursor,
  });

  final HistoryRange range;
  final BatteryColors colors;
  final TextStyle textStyle;
  final Color gridColor;
  final Color labelColor;
  final Color surface;
  final int offsetMinutes;
  final double? cursor;

  static const _top = 10.0;
  static const _bottom = 4.0;

  double _y(double percent, Size size) =>
      size.height -
      _bottom -
      percent.clamp(0.0, 100.0) / 100 * (size.height - _top - _bottom);

  @override
  void paint(Canvas canvas, Size size) {
    final r = range;
    final span = (r.to - r.from).toDouble();
    if (span <= 0) {
      return;
    }
    double x(num t) => (t - r.from) / span * size.width;
    final grid = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (final level in [100.0, 50.0, 0.0]) {
      canvas.drawLine(
        Offset(0, _y(level, size)),
        Offset(size.width, _y(level, size)),
        grid,
      );
    }
    for (final tick in _inner(r.from, r.to, 6, offsetMinutes)) {
      canvas.drawLine(
        Offset(x(tick.epoch), 0),
        Offset(x(tick.epoch), size.height),
        Paint()
          ..color = gridColor.withValues(alpha: 0.6)
          ..strokeWidth = 1,
      );
    }
    void bands(List<EpochSpan> spans, Color color) {
      final paint = Paint()..color = color;
      for (final (a, b) in spans) {
        canvas.drawRect(
          Rect.fromLTWH(x(a), 0, math.max(1.5, x(b) - x(a)), size.height),
          paint,
        );
      }
    }

    bands(r.gridOut, colors.report.absent.withValues(alpha: 0.2));
    bands(r.battery, colors.report.battery.withValues(alpha: 0.16));
    bands(r.charging, colors.report.charging.withValues(alpha: 0.16));

    var run = <Offset>[];
    void flush() {
      if (run.length >= 2) {
        final line = Path()..moveTo(run.first.dx, run.first.dy);
        for (final p in run.skip(1)) {
          line.lineTo(p.dx, p.dy);
        }
        final area = Path.from(line)
          ..lineTo(run.last.dx, _y(0, size))
          ..lineTo(run.first.dx, _y(0, size))
          ..close();
        canvas.drawPath(
          area,
          Paint()..color = colors.line.withValues(alpha: 0.08),
        );
        canvas.drawPath(
          line,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeJoin = StrokeJoin.round
            ..strokeWidth = 2.4
            ..color = colors.line,
        );
      }
      run = <Offset>[];
    }

    for (final point in r.points) {
      if (point.$2 == null) {
        flush();
      } else {
        run.add(Offset(x(point.$1), _y(point.$2!, size)));
      }
    }
    flush();

    void yLabel(String text, double y) {
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: textStyle.copyWith(
            fontSize: 10.5,
            color: labelColor,
            height: 1.1,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final rect = Rect.fromLTWH(3, y, painter.width + 8, painter.height + 3);
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(4)),
        Paint()..color = surface.withValues(alpha: 0.85),
      );
      painter.paint(canvas, Offset(rect.left + 4, rect.top + 1.5));
    }

    yLabel('100%', _y(100, size) + 1);
    yLabel('50%', _y(50, size) - 8);
    yLabel('0%', _y(0, size) - 15);

    for (final (mark, text) in [
      (r.max, 'máx. ${wholeText(r.max?.percent ?? 0)}%'),
      (r.min, 'mín. ${wholeText(r.min?.percent ?? 0)}%'),
    ]) {
      if (mark == null) {
        continue;
      }
      final at = Offset(x(mark.at), _y(mark.percent, size));
      _dot(canvas, at, colors.line, surface);
      _pill(
        canvas,
        size,
        text,
        at.dx,
        // Above the point, or under it when it sits at the top edge.
        at.dy - 31 < 2 ? at.dy + 9 : at.dy - 31,
        fill: surface,
        ink: colors.line,
        style: textStyle,
        border: gridColor,
      );
    }

    final f = cursor;
    if (f != null) {
      final t = r.from + f * span;
      final cx = f * size.width;
      canvas.drawLine(
        Offset(cx, 0),
        Offset(cx, size.height),
        Paint()
          ..color = colors.line.withValues(alpha: 0.6)
          ..strokeWidth = 2,
      );
      final best = nearestPoint(r, t);
      if (best != null) {
        _dot(canvas, Offset(cx, _y(best.$2!, size)), colors.line, surface);
      }
    }
  }

  @override
  bool shouldRepaint(BatteryHistoryPainter old) =>
      old.range != range ||
      old.cursor != cursor ||
      old.colors != colors ||
      old.textStyle != textStyle ||
      old.gridColor != gridColor;
}

/// The reading nearest to [t] when it is close enough to mean something.
LevelPoint? nearestPoint(HistoryRange range, double t) {
  LevelPoint? best;
  for (final point in range.points) {
    if (point.$2 == null) {
      continue;
    }
    if (best == null || (point.$1 - t).abs() < (best.$1 - t).abs()) {
      best = point;
    }
  }
  if (best == null) {
    return null;
  }
  final limit = math.max(1800, (range.to - range.from) / 150);
  return (best.$1 - t).abs() <= limit ? best : null;
}

/// Three thin strips under the history: grid out (hatched), house on the
/// battery, battery charging.
class BandStripPainter extends CustomPainter {
  BandStripPainter({
    required this.from,
    required this.to,
    required this.spans,
    required this.color,
    required this.trackColor,
    this.hatched = false,
  });

  final int from;
  final int to;
  final List<EpochSpan> spans;
  final Color color;
  final Color trackColor;
  final bool hatched;

  @override
  void paint(Canvas canvas, Size size) {
    final frame = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(5),
    );
    canvas.save();
    canvas.clipRRect(frame);
    canvas.drawRect(Offset.zero & size, Paint()..color = trackColor);
    final span = (to - from).toDouble();
    if (span > 0) {
      for (final (a, b) in spans) {
        final left = (a - from) / span * size.width;
        final width = math.max(3.0, (b - a) / span * size.width);
        final rect = Rect.fromLTWH(left, 0, width, size.height);
        canvas.drawRect(rect, Paint()..color = color);
        if (hatched) {
          canvas.save();
          canvas.clipRect(rect);
          final stripe = Paint()
            ..color = const Color(0xFF5C1A12).withValues(alpha: 0.7)
            ..strokeWidth = 3;
          for (
            var sx = rect.left - size.height;
            sx < rect.right + size.height;
            sx += 8
          ) {
            canvas.drawLine(
              Offset(sx, size.height),
              Offset(sx + size.height, 0),
              stripe,
            );
          }
          canvas.restore();
        }
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(BandStripPainter old) =>
      old.spans != spans ||
      old.from != from ||
      old.to != to ||
      old.color != color ||
      old.trackColor != trackColor;
}

// ------------------------------------------------------------------- night

/// The hours of the period without sun, each one a bar: what came from the
/// battery on top of what came from the grid. Hours that did not come yet are
/// hatched.
class NightBarsPainter extends CustomPainter {
  NightBarsPainter({
    required this.night,
    required this.colors,
    required this.textStyle,
    required this.surface,
    required this.markColor,
    required this.offsetMinutes,
    this.selected,
  });

  final NightBlock night;
  final BatteryColors colors;
  final TextStyle textStyle;
  final Color surface;
  final Color markColor;
  final int offsetMinutes;
  final int? selected;

  /// Space above the bars for the "agora" and "bateria cheia" tags.
  static const topPad = 30.0;
  static const gap = 3.0;

  @override
  void paint(Canvas canvas, Size size) {
    final total = night.totalHours;
    final slot = (size.width - gap * (total - 1)) / total;
    final plotHeight = size.height - topPad;
    var maxKwh = 0.05;
    for (final hour in night.hours) {
      maxKwh = math.max(maxKwh, hour.kwh);
    }
    final byIndex = <int, NightHour>{
      for (final hour in night.hours)
        ((hour.startEpoch - night.startEpoch) / 3600).round(): hour,
    };
    final base = size.height;
    canvas.drawLine(
      Offset(0, base),
      Offset(size.width, base),
      Paint()
        ..color = colors.track
        ..strokeWidth = 1,
    );
    for (var k = 0; k < total; k++) {
      final left = k * (slot + gap);
      final hour = byIndex[k];
      if (hour == null) {
        final rect = Rect.fromLTWH(left, topPad, slot, plotHeight);
        canvas.save();
        canvas.clipRRect(
          RRect.fromRectAndRadius(rect, const Radius.circular(4)),
        );
        final stripe = Paint()
          ..color = colors.lineAlt.withValues(alpha: 0.18)
          ..strokeWidth = 1;
        for (var sx = rect.left - plotHeight; sx < rect.right; sx += 6) {
          canvas.drawLine(
            Offset(sx, rect.bottom),
            Offset(sx + plotHeight, rect.top),
            stripe,
          );
        }
        canvas.restore();
        continue;
      }
      final batteryH = hour.batteryKwh / maxKwh * plotHeight;
      final gridH = hour.gridKwh / maxKwh * plotHeight;
      var y = base;
      if (gridH > 0.4 / 100 * plotHeight) {
        y -= gridH;
        canvas.drawRect(
          Rect.fromLTWH(left, y, slot, gridH),
          Paint()..color = colors.report.grid,
        );
      }
      if (batteryH > 0.4 / 100 * plotHeight) {
        final top = y - batteryH - (gridH > 0 ? 2 : 0);
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTWH(left, top, slot, batteryH),
            topLeft: const Radius.circular(4),
            topRight: const Radius.circular(4),
          ),
          Paint()..color = colors.report.battery,
        );
      }
      if (selected == k) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(left - 1, topPad - 1, slot + 2, plotHeight + 2),
            const Radius.circular(4),
          ),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = colors.line,
        );
      }
    }
    final windowSeconds = (night.windowEndEpoch - night.startEpoch).toDouble();
    if (windowSeconds <= 0) {
      return;
    }
    final full = night.fullBattery;
    double? fullX;
    if (full != null &&
        full.available &&
        full.endsAt != null &&
        full.endsAt! <= night.windowEndEpoch) {
      fullX = ((full.endsAt! - night.startEpoch) / windowSeconds * size.width)
          .clamp(0.0, size.width);
      _dashed(
        canvas,
        Offset(fullX, 4),
        Offset(fullX, size.height),
        Paint()
          ..color = colors.report.batteryInk
          ..strokeWidth = 2,
        dash: 5,
        gap: 4,
      );
      _pill(
        canvas,
        size,
        'bateria cheia até ${full.endsClock ?? ''}',
        fullX,
        0,
        fill: colors.report.batteryInk,
        ink: Colors.white,
        style: textStyle,
        fontSize: 10.5,
        weight: FontWeight.w600,
      );
    }
    final now = night.nowEpoch;
    if (now != null) {
      final nx = ((now - night.startEpoch) / windowSeconds * size.width).clamp(
        0.0,
        size.width,
      );
      _dashed(
        canvas,
        Offset(nx, 4),
        Offset(nx, size.height),
        Paint()
          ..color = markColor
          ..strokeWidth = 2,
        dash: 5,
        gap: 4,
      );
      final crowded = fullX != null && (fullX - nx).abs() < size.width * 0.2;
      _pill(
        canvas,
        size,
        'agora',
        nx,
        crowded ? -22 : 0,
        fill: markColor,
        ink: surface,
        style: textStyle,
        fontSize: 10.5,
        weight: FontWeight.w600,
      );
    }
  }

  @override
  bool shouldRepaint(NightBarsPainter old) =>
      old.night != night ||
      old.selected != selected ||
      old.colors != colors ||
      old.textStyle != textStyle;
}
