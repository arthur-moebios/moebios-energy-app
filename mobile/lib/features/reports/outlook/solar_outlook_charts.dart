import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../day/day_style.dart';
import '../day/day_timeline_charts.dart';
import 'solar_outlook_models.dart';

// ---------------------------------------------------------------- sky icons

/// What an icon of the sky draws.
enum SkyKind { clear, partly, cloudy, overcast, rain, night, neutral }

/// Icon of a sky `code` of the server; unknown codes get the neutral icon.
SkyKind skyKindOf(String? code) => switch (code) {
  'clear' => SkyKind.clear,
  'partly' => SkyKind.partly,
  'cloudy' => SkyKind.cloudy,
  'overcast' => SkyKind.overcast,
  'rain' => SkyKind.rain,
  'night' => SkyKind.night,
  _ => SkyKind.neutral,
};

/// The icon of a day: by `sky.code`, or by `condition` for a server that does
/// not send `sky` yet.
SkyKind skyKindOfDay(OutlookDay day) {
  final sky = day.sky;
  if (sky != null) {
    return skyKindOf(sky.code);
  }
  return switch (day.condition) {
    'sunny' => SkyKind.clear,
    'partly_cloudy' => SkyKind.partly,
    'cloudy' => SkyKind.cloudy,
    'rainy' => SkyKind.rain,
    _ => SkyKind.neutral,
  };
}

class SkyIcon extends StatelessWidget {
  const SkyIcon({required this.kind, super.key, this.size = 52});

  final SkyKind kind;
  final double size;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return ExcludeSemantics(
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _SkyIconPainter(
            kind: kind,
            palette: ReportPalette.of(context),
            dark: dark,
          ),
        ),
      ),
    );
  }
}

class _SkyIconPainter extends CustomPainter {
  _SkyIconPainter({
    required this.kind,
    required this.palette,
    required this.dark,
  });

  final SkyKind kind;
  final ReportPalette palette;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 64, size.height / 64);
    switch (kind) {
      case SkyKind.clear:
        _sun(canvas, const Offset(32, 32), 1.2);
      case SkyKind.partly:
        _sun(canvas, const Offset(25, 25), 0.95);
        _cloud(canvas, const Offset(5, 8), 0.95, _cloudColor());
      case SkyKind.cloudy:
        _cloud(canvas, const Offset(-9, -5), 0.8, _cloudColor(deep: true));
        _cloud(canvas, const Offset(2, 7), 1, _cloudColor());
      case SkyKind.overcast:
        _cloud(canvas, const Offset(-9, -5), 0.8, _cloudColor(deep: true));
        _cloud(canvas, const Offset(2, 7), 1, _cloudColor(deep: true));
      case SkyKind.rain:
        _cloud(canvas, const Offset(0, -7), 1, _cloudColor(deep: true));
        final drop = Paint()
          ..color = palette.rain
          ..strokeWidth = 2.6
          ..strokeCap = StrokeCap.round;
        for (final x in [22.0, 33.0, 44.0]) {
          canvas.drawLine(Offset(x, 44), Offset(x - 2.5, 50), drop);
        }
        for (final x in [27.0, 38.0]) {
          canvas.drawLine(Offset(x, 51), Offset(x - 2.5, 57), drop);
        }
      case SkyKind.night:
        _moon(canvas);
      case SkyKind.neutral:
        _cloud(canvas, const Offset(0, 2), 1.1, _cloudColor());
    }
    canvas.restore();
  }

  Color _cloudColor({bool deep = false}) => deep
      ? (dark ? const Color(0xFF6E7C88) : const Color(0xFF9AA7B1))
      : (dark ? const Color(0xFFA9B6C0) : const Color(0xFFC6D0D7));

  void _sun(Canvas canvas, Offset c, double s) {
    canvas.drawCircle(
      c,
      14 * s + 5,
      Paint()..color = palette.sun.withValues(alpha: 0.18),
    );
    final ray = Paint()
      ..color = palette.sun
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 8; i++) {
      final a = i * math.pi / 4;
      canvas.drawLine(
        c + Offset(math.cos(a), math.sin(a)) * (15 * s),
        c + Offset(math.cos(a), math.sin(a)) * (20 * s),
        ray,
      );
    }
    canvas.drawCircle(c, 11 * s, Paint()..color = palette.sun);
  }

  void _cloud(Canvas canvas, Offset at, double scale, Color color) {
    canvas.save();
    canvas.translate(at.dx, at.dy);
    canvas.scale(scale);
    final paint = Paint()..color = color;
    canvas.drawCircle(const Offset(24, 38), 9, paint);
    canvas.drawCircle(const Offset(35, 31), 12, paint);
    canvas.drawCircle(const Offset(46, 39), 8, paint);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(22, 38, 26, 9),
        const Radius.circular(4.5),
      ),
      paint,
    );
    canvas.restore();
  }

  void _moon(Canvas canvas) {
    final moon = Path()
      ..moveTo(40, 8)
      ..arcToPoint(
        const Offset(56, 48),
        radius: const Radius.circular(24),
        clockwise: false,
        largeArc: true,
      )
      ..arcToPoint(const Offset(40, 8), radius: const Radius.circular(20));
    canvas.drawPath(
      moon,
      Paint()..color = dark ? const Color(0xFFB4BEE0) : const Color(0xFF8C95B8),
    );
    final star = Paint()..color = palette.sun;
    for (final at in const [
      Offset(14, 16),
      Offset(52, 12),
      Offset(50, 54),
      Offset(10, 46),
    ]) {
      canvas.drawCircle(at, 2, star);
    }
  }

  @override
  bool shouldRepaint(_SkyIconPainter old) =>
      old.kind != kind || old.dark != dark;
}

// --------------------------------------------------------------- hour curves

/// "04:59" -> fraction of the day (0..1), null when unreadable.
double? clockFraction(String? hhmm) {
  final parts = (hhmm ?? '').split(':');
  if (parts.length < 2) {
    return null;
  }
  final h = int.tryParse(parts[0]);
  final m = int.tryParse(parts[1]);
  return h == null || m == null ? null : (h + m / 60) / 24;
}

/// Scale tops of the panel generation curve, in watts.
double niceMaxGeneration(double peak) {
  const steps = [
    500.0,
    1000.0,
    1500.0,
    2000.0,
    2500.0,
    3000.0,
    4000.0,
    5000.0,
    6000.0,
    8000.0,
    10000.0,
  ];
  for (final step in steps) {
    if (step >= peak * 1.05) {
      return step;
    }
  }
  return (peak * 1.05 / 5000).ceil() * 5000.0;
}

/// Sun (or generation) hour by hour: night shaded, sunrise/sunset marked,
/// "médio"/"forte" guides for the sun curve, and a cursor.
class HourlyCurvePainter extends CustomPainter {
  HourlyCurvePainter({
    required this.values,
    required this.maxValue,
    required this.palette,
    required this.gridColor,
    required this.labelColor,
    required this.labelBackground,
    required this.nowColor,
    required this.dotRing,
    required this.textStyle,
    this.sunrise,
    this.sunset,
    this.guides = const [],
    this.cursor,
    this.cursorLine = true,
    this.nowFraction,
  });

  final TextStyle textStyle;
  final List<double> values;
  final double maxValue;
  final ReportPalette palette;
  final Color gridColor;
  final Color labelColor;
  final Color labelBackground;
  final Color nowColor;
  final Color dotRing;
  final double? sunrise;
  final double? sunset;
  final List<(double at, String text)> guides;
  final int? cursor;

  /// False draws only the dot (the moment shown before the user picks one).
  final bool cursorLine;
  final double? nowFraction;

  static const double _top = 10;

  double _x(int i, Size size) => (i + 0.5) / values.length * size.width;

  double _y(double v, Size size) =>
      size.height -
      2 -
      math.min(math.max(v, 0), maxValue) / maxValue * (size.height - 2 - _top);

  @override
  void paint(Canvas canvas, Size size) {
    final n = values.length;
    if (n < 2) {
      return;
    }
    final rise = sunrise;
    final set = sunset;
    if (rise != null && set != null) {
      final night = Paint()..color = palette.night.withValues(alpha: 0.9);
      canvas.drawRect(
        Rect.fromLTWH(0, 0, rise * size.width, size.height),
        night,
      );
      canvas.drawRect(
        Rect.fromLTRB(set * size.width, 0, size.width, size.height),
        night,
      );
    }
    final dash = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (final (at, _) in guides) {
      _dashed(
        canvas,
        Offset(0, _y(at, size)),
        Offset(size.width, _y(at, size)),
        dash,
      );
    }
    canvas.drawLine(
      Offset(0, _y(0, size)),
      Offset(size.width, _y(0, size)),
      dash,
    );
    if (rise != null && set != null) {
      final edge = Paint()
        ..color = palette.sun.withValues(alpha: 0.7)
        ..strokeWidth = 1.2;
      for (final f in [rise, set]) {
        _dashed(
          canvas,
          Offset(f * size.width, 0),
          Offset(f * size.width, size.height),
          edge,
          gap: 2,
        );
      }
    }
    final points = [
      for (var i = 0; i < n; i++) Offset(_x(i, size), _y(values[i], size)),
    ];
    final line = Path()..moveTo(points.first.dx, points.first.dy);
    for (final p in points.skip(1)) {
      line.lineTo(p.dx, p.dy);
    }
    final area = Path.from(line)
      ..lineTo(points.last.dx, _y(0, size))
      ..lineTo(points.first.dx, _y(0, size))
      ..close();
    canvas.drawPath(
      area,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            palette.sun.withValues(alpha: 0.55),
            palette.sun.withValues(alpha: 0.06),
          ],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      line,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = 2.2
        ..color = palette.sun,
    );
    for (final (at, text) in guides) {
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
      final rect = Rect.fromLTWH(
        3,
        _y(at, size) - painter.height - 3,
        painter.width + 8,
        painter.height + 3,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(4)),
        Paint()..color = labelBackground,
      );
      painter.paint(canvas, Offset(rect.left + 4, rect.top + 1.5));
    }
    final nowX = nowFraction;
    if (nowX != null) {
      canvas.drawLine(
        Offset(nowX * size.width, 0),
        Offset(nowX * size.width, size.height),
        Paint()
          ..color = nowColor
          ..strokeWidth = 2,
      );
    }
    final index = cursor;
    if (index != null && index >= 0 && index < n) {
      final x = _x(index, size);
      if (cursorLine) {
        canvas.drawLine(
          Offset(x, 0),
          Offset(x, size.height),
          Paint()
            ..color = nowColor.withValues(alpha: 0.6)
            ..strokeWidth = 2,
        );
      }
      canvas.drawCircle(points[index], 6.5, Paint()..color = dotRing);
      canvas.drawCircle(points[index], 4.5, Paint()..color = palette.sun);
    }
  }

  void _dashed(
    Canvas canvas,
    Offset a,
    Offset b,
    Paint paint, {
    double gap = 4,
  }) {
    final total = (b - a).distance;
    final step = (b - a) / total;
    var at = 0.0;
    while (at < total) {
      final end = math.min(at + 4, total);
      canvas.drawLine(a + step * at, a + step * end, paint);
      at += 4 + gap;
    }
  }

  @override
  bool shouldRepaint(HourlyCurvePainter old) =>
      old.values != values ||
      old.cursor != cursor ||
      old.cursorLine != cursorLine ||
      old.maxValue != maxValue ||
      old.nowFraction != nowFraction ||
      old.palette != palette ||
      old.textStyle != textStyle ||
      old.gridColor != gridColor;
}

/// "nasce 04:59" / "se põe 18:21" pills over the curve.
class SunEdgesPainter extends CustomPainter {
  SunEdgesPainter({
    required this.sunrise,
    required this.sunset,
    required this.sunriseText,
    required this.sunsetText,
    required this.fill,
    required this.ink,
    required this.textStyle,
  });

  final TextStyle textStyle;
  final double sunrise;
  final double sunset;
  final String sunriseText;
  final String sunsetText;
  final Color fill;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    void pill(String text, double fraction) {
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: textStyle.copyWith(
            fontSize: 11,
            color: ink,
            fontWeight: FontWeight.w600,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final width = painter.width + 16;
      final left = (fraction * size.width - width / 2)
          .clamp(0.0, math.max(0.0, size.width - width))
          .toDouble();
      final rect = Rect.fromLTWH(left, 3, width, 20);
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(99)),
        Paint()..color = fill,
      );
      painter.paint(canvas, Offset(left + 8, 3 + (20 - painter.height) / 2));
    }

    pill(sunriseText, sunrise);
    pill(sunsetText, sunset);
  }

  @override
  bool shouldRepaint(SunEdgesPainter old) =>
      old.sunrise != sunrise || old.sunset != sunset || old.fill != fill;
}

/// A 24-value curve with its sunrise/sunset pills, axis and finger cursor.
class HourlyCurve extends StatelessWidget {
  const HourlyCurve({
    required this.values,
    required this.maxValue,
    required this.cursor,
    required this.onCursor,
    required this.semanticsLabel,
    super.key,
    this.cursorLine = true,
    this.sunrise,
    this.sunset,
    this.guides = const [],
    this.nowFraction,
    this.semanticsValue,
    this.height = 170,
  });

  final List<double> values;
  final double maxValue;
  final int? cursor;
  final bool cursorLine;
  final ValueChanged<int> onCursor;
  final String semanticsLabel;
  final String? semanticsValue;
  final String? sunrise;
  final String? sunset;
  final List<(double at, String text)> guides;

  /// Only for the day that is today.
  final double? nowFraction;
  final double height;

  @override
  Widget build(BuildContext context) {
    final palette = ReportPalette.of(context);
    final scheme = Theme.of(context).colorScheme;
    final rise = clockFraction(sunrise);
    final set = clockFraction(sunset);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final textStyle =
        Theme.of(context).textTheme.bodySmall ?? const TextStyle();
    return Semantics(
      container: true,
      label: semanticsLabel,
      value: semanticsValue ?? 'Nenhum horário escolhido',
      increasedValue: 'Hora seguinte',
      decreasedValue: 'Hora anterior',
      onIncrease: () => onCursor(math.min(23, (cursor ?? 11) + 1)),
      onDecrease: () => onCursor(math.max(0, (cursor ?? 12) - 1)),
      child: ExcludeSemantics(
        child: Column(
          children: [
            if (rise != null &&
                set != null &&
                sunrise != null &&
                sunset != null)
              SizedBox(
                height: 28,
                width: double.infinity,
                child: CustomPaint(
                  painter: SunEdgesPainter(
                    sunrise: rise,
                    sunset: set,
                    sunriseText: 'nasce $sunrise',
                    sunsetText: 'se põe $sunset',
                    fill: palette.sun.withValues(alpha: dark ? 0.22 : 0.18),
                    ink: palette.sunInk,
                    textStyle: textStyle,
                  ),
                ),
              ),
            SizedBox(
              height: height,
              width: double.infinity,
              child: DayPlot(
                count: values.length,
                onIndex: onCursor,
                child: CustomPaint(
                  painter: HourlyCurvePainter(
                    values: values,
                    maxValue: maxValue,
                    palette: palette,
                    gridColor: scheme.outlineVariant,
                    labelColor: scheme.onSurfaceVariant,
                    labelBackground: scheme.surface.withValues(alpha: 0.85),
                    nowColor: scheme.onSurface,
                    dotRing: scheme.surface,
                    textStyle: textStyle,
                    sunrise: rise,
                    sunset: set,
                    guides: guides,
                    cursor: cursor,
                    cursorLine: cursorLine,
                    nowFraction: nowFraction,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 4),
            SizedBox(
              height: nowFraction == null ? 20 : 38,
              width: double.infinity,
              child: CustomPaint(
                painter: DayAxisPainter(
                  textStyle: textStyle,
                  textColor: scheme.onSurfaceVariant,
                  pillColor: scheme.onSurface,
                  pillTextColor: scheme.surface,
                  now: nowFraction,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------- "if the grid falls"

/// Next 48 hours from the moment of the forecast: night spans, tick labels and
/// day names, as fractions of the whole strip.
class OutageTimeline {
  const OutageTimeline({
    required this.start,
    required this.offsetMinutes,
    required this.nights,
    required this.ticks,
    required this.dayNames,
  });

  static const Duration span = Duration(hours: 48);

  /// Builds the strip of [outlook], starting at the moment it was made.
  factory OutageTimeline.of(SolarOutlook outlook) {
    final start = (outlook.generatedAt ?? DateTime.now()).toUtc();
    final offset = outlook.generatedOffsetMinutes;
    DateTime at(String date, String? clock) {
      final d = DateTime.tryParse(date);
      final parts = (clock ?? '').split(':');
      final h = parts.length > 1 ? int.tryParse(parts[0]) ?? 0 : 0;
      final m = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
      final local = DateTime.utc(
        d?.year ?? 1970,
        d?.month ?? 1,
        d?.day ?? 1,
        h,
        m,
      );
      return local.subtract(Duration(minutes: offset));
    }

    double f(DateTime moment) =>
        (moment.difference(start).inSeconds / span.inSeconds).clamp(0.0, 1.0);

    final nights = <(double, double)>[];
    final days = outlook.days
        .where((d) => d.sunrise != null && d.sunset != null)
        .toList();
    if (days.isNotEmpty) {
      var previous = start.subtract(const Duration(days: 1));
      for (final day in days) {
        final rise = at(day.date, day.sunrise);
        final set = at(day.date, day.sunset);
        nights.add((f(previous), f(rise)));
        previous = set;
      }
      nights.add((f(previous), 1.0));
    }
    final cleaned = nights.where((n) => n.$2 - n.$1 > 0.002).toList();

    // Local midnights inside the strip.
    final localStart = start.add(Duration(minutes: offset));
    final firstMidnight = DateTime.utc(
      localStart.year,
      localStart.month,
      localStart.day,
    ).add(const Duration(days: 1)).subtract(Duration(minutes: offset));
    final midnights = [
      for (var i = 0; i < 3; i++) firstMidnight.add(Duration(days: i)),
    ].where((m) => m.isBefore(start.add(span))).toList();

    final ticks = <(double, String)>[];
    for (var dayIndex = -1; dayIndex < 3; dayIndex++) {
      final midnight = firstMidnight.add(Duration(days: dayIndex));
      for (final hour in [0, 6, 12, 18]) {
        final moment = midnight.add(Duration(hours: hour));
        if (!moment.isAfter(start) || !moment.isBefore(start.add(span))) {
          continue;
        }
        final fraction = f(moment);
        if (fraction > 0.15 && fraction < 0.95) {
          ticks.add((fraction, '${hour}h'));
        }
      }
    }

    const weekdays = [
      'segunda',
      'terça',
      'quarta',
      'quinta',
      'sexta',
      'sábado',
      'domingo',
    ];
    final edges = [0.0, for (final m in midnights) f(m), 1.0];
    final dayNames = <(double, double, String)>[];
    for (var i = 0; i < edges.length - 1 && i < 3; i++) {
      if (edges[i + 1] - edges[i] >= 0.09) {
        final date = DateTime.utc(
          localStart.year,
          localStart.month,
          localStart.day,
        ).add(Duration(days: i));
        dayNames.add((
          edges[i],
          edges[i + 1],
          switch (i) {
            0 => 'hoje',
            1 => 'amanhã',
            _ => weekdays[date.weekday - 1],
          },
        ));
      }
    }
    return OutageTimeline(
      start: start,
      offsetMinutes: offset,
      nights: cleaned,
      ticks: ticks,
      dayNames: dayNames,
    );
  }

  final DateTime start;
  final int offsetMinutes;
  final List<(double from, double to)> nights;
  final List<(double at, String text)> ticks;
  final List<(double from, double to, String name)> dayNames;

  double fractionOf(DateTime moment) =>
      (moment.toUtc().difference(start).inSeconds / span.inSeconds).clamp(
        0.0,
        1.0,
      );

  /// "21:58", "21:42 de amanhã", "10:00 de sábado".
  String whenLabel(DateTime moment) {
    final local = moment.toUtc().add(Duration(minutes: offsetMinutes));
    final base = start.add(Duration(minutes: offsetMinutes));
    final clock =
        '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
    final diff = DateTime.utc(
      local.year,
      local.month,
      local.day,
    ).difference(DateTime.utc(base.year, base.month, base.day)).inDays;
    if (diff <= 0) {
      return clock;
    }
    if (diff == 1) {
      return '$clock de amanhã';
    }
    const weekdays = [
      'segunda-feira',
      'terça-feira',
      'quarta-feira',
      'quinta-feira',
      'sexta-feira',
      'sábado',
      'domingo',
    ];
    return '$clock de ${weekdays[local.weekday - 1]}';
  }
}

/// How long the energy lasts, drawn over the next 48 hours: colored while
/// there is energy, hatched ("sem energia") afterwards.
class OutageBarPainter extends CustomPainter {
  OutageBarPainter({
    required this.nights,
    required this.fill,
    required this.fillColor,
    required this.trackColor,
    required this.nightColor,
    required this.goneColor,
    required this.markerColor,
    required this.textColor,
    required this.textStyle,
    this.showGoneLabel = true,
  });

  final TextStyle textStyle;
  final List<(double from, double to)> nights;

  /// 0..1: where the energy ends. 1 means it lasts the whole strip.
  final double fill;
  final Color fillColor;
  final Color trackColor;
  final Color nightColor;
  final Color goneColor;
  final Color markerColor;
  final Color textColor;
  final bool showGoneLabel;

  @override
  void paint(Canvas canvas, Size size) {
    final frame = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(10),
    );
    canvas.save();
    canvas.clipRRect(frame);
    canvas.drawRect(Offset.zero & size, Paint()..color = trackColor);
    final end = fill.clamp(0.0, 1.0) * size.width;
    if (fill < 0.995) {
      final gone = Rect.fromLTRB(end, 0, size.width, size.height);
      canvas.save();
      canvas.clipRect(gone);
      canvas.drawRect(gone, Paint()..color = goneColor.withValues(alpha: 0.12));
      final stripe = Paint()
        ..color = goneColor.withValues(alpha: 0.22)
        ..strokeWidth = 4;
      for (
        var x = gone.left - size.height;
        x < gone.right + size.height;
        x += 11
      ) {
        canvas.drawLine(
          Offset(x, size.height),
          Offset(x + size.height, 0),
          stripe,
        );
      }
      canvas.restore();
      if (showGoneLabel && gone.width > 90) {
        final painter = TextPainter(
          text: TextSpan(
            text: 'sem energia',
            style: textStyle.copyWith(
              fontSize: 11.5,
              fontStyle: FontStyle.italic,
              fontWeight: FontWeight.w700,
              color: textColor,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        painter.paint(
          canvas,
          Offset(
            gone.left + (gone.width - painter.width) / 2,
            (size.height - painter.height) / 2,
          ),
        );
      }
    }
    if (end > 0) {
      canvas.drawRect(
        Rect.fromLTWH(0, 0, end, size.height),
        Paint()..color = fillColor,
      );
    }
    for (final (from, to) in nights) {
      canvas.drawRect(
        Rect.fromLTRB(from * size.width, 0, to * size.width, size.height),
        Paint()..color = nightColor,
      );
    }
    canvas.restore();
    if (fill < 0.995 && fill > 0) {
      canvas.drawRect(
        Rect.fromLTWH(end - 1.5, 0, 3, size.height),
        Paint()..color = markerColor,
      );
    }
  }

  @override
  bool shouldRepaint(OutageBarPainter old) =>
      old.fill != fill ||
      old.nights != nights ||
      old.fillColor != fillColor ||
      old.nightColor != nightColor;
}

/// Hour ticks and day names over the 48 h strip.
class OutageAxisPainter extends CustomPainter {
  OutageAxisPainter({
    required this.timeline,
    required this.textColor,
    required this.strongColor,
    required this.textStyle,
  });

  final TextStyle textStyle;
  final OutageTimeline timeline;
  final Color textColor;
  final Color strongColor;

  @override
  void paint(Canvas canvas, Size size) {
    final small = textStyle.copyWith(fontSize: 11, color: textColor);
    paintLabel(
      canvas,
      'agora',
      const Offset(0, 0),
      style: small.copyWith(fontWeight: FontWeight.w700, color: strongColor),
    );
    for (final (fraction, text) in timeline.ticks) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: small),
        textDirection: TextDirection.ltr,
      )..layout();
      final x = fraction * size.width;
      canvas.drawLine(
        Offset(x, 15),
        Offset(x, 19),
        Paint()
          ..color = textColor.withValues(alpha: 0.6)
          ..strokeWidth = 1,
      );
      painter.paint(canvas, Offset(x - painter.width / 2, 0));
    }
    for (final (from, to, name) in timeline.dayNames) {
      final width = (to - from) * size.width;
      paintLabel(
        canvas,
        name,
        Offset(from * size.width, 20),
        style: small.copyWith(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: strongColor,
        ),
        width: width,
        align: from == 0 ? TextAlign.left : TextAlign.center,
      );
    }
  }

  @override
  bool shouldRepaint(OutageAxisPainter old) => old.timeline != timeline;
}
