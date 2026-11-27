import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'day_style.dart';
import 'day_timeline_models.dart';

/// Draws [text] with its top-left at [at] (or right/center aligned inside
/// [width]) and returns the painted size.
Size paintLabel(
  Canvas canvas,
  String text,
  Offset at, {
  required TextStyle style,
  double? width,
  TextAlign align = TextAlign.left,
}) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
    textAlign: align,
    maxLines: 1,
  )..layout(maxWidth: width ?? double.infinity);
  var dx = at.dx;
  if (width != null && align == TextAlign.center) {
    dx += (width - painter.width) / 2;
  } else if (width != null && align == TextAlign.right) {
    dx += width - painter.width;
  }
  painter.paint(canvas, Offset(dx, at.dy));
  return painter.size;
}

/// Round scale tops of the consumption curve, in watts.
double niceMaxWatts(double peak) {
  const steps = [
    250.0,
    500.0,
    1000.0,
    1500.0,
    2000.0,
    3000.0,
    4000.0,
    5000.0,
    6000.0,
    8000.0,
    10000.0,
    12000.0,
    15000.0,
    20000.0,
  ];
  final wanted = math.max(peak * 1.05, 1.0);
  for (final step in steps) {
    if (step >= wanted) {
      return step;
    }
  }
  return (wanted / 5000).ceil() * 5000.0;
}

/// Index of the bucket under a horizontal position of a plot that is [width]
/// wide and has [count] buckets.
int bucketAt(double dx, double width, int count) {
  if (count <= 0 || width <= 0) {
    return 0;
  }
  return (dx / width * count).floor().clamp(0, count - 1);
}

/// Wraps a plot so a tap or a horizontal drag picks the bucket under the
/// finger. Vertical scrolling stays free.
class DayPlot extends StatelessWidget {
  const DayPlot({
    required this.count,
    required this.onIndex,
    required this.child,
    super.key,
  });

  final int count;
  final ValueChanged<int> onIndex;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (details) => onIndex(
        bucketAt(details.localPosition.dx, constraints.maxWidth, count),
      ),
      onHorizontalDragStart: (details) => onIndex(
        bucketAt(details.localPosition.dx, constraints.maxWidth, count),
      ),
      onHorizontalDragUpdate: (details) => onIndex(
        bucketAt(details.localPosition.dx, constraints.maxWidth, count),
      ),
      child: child,
    ),
  );
}

enum DayTrackKind { mode, grid, sun }

class _Run {
  const _Run(this.from, this.to, this.key);

  final int from;
  final int to;
  final int key;
}

/// Consecutive buckets with the same non-null key.
List<_Run> _runs(int n, int? Function(int index) keyAt) {
  final out = <_Run>[];
  var start = -1;
  var current = -1;
  for (var i = 0; i < n; i++) {
    final key = keyAt(i);
    if (key == null) {
      if (start >= 0) {
        out.add(_Run(start, i, current));
      }
      start = -1;
      continue;
    }
    if (start >= 0 && key == current) {
      continue;
    }
    if (start >= 0) {
      out.add(_Run(start, i, current));
    }
    start = i;
    current = key;
  }
  if (start >= 0) {
    out.add(_Run(start, n, current));
  }
  return out;
}

/// One 24 h strip: who fed the house, whether the grid was there, or how
/// strong the sun was. Left edge is 0h, right edge is 24h.
class DayTrackPainter extends CustomPainter {
  DayTrackPainter({
    required this.kind,
    required this.series,
    required this.palette,
    required this.emptyColor,
    required this.borderColor,
    required this.dark,
    required this.textStyle,
  });

  final TextStyle textStyle;
  final DayTrackKind kind;
  final DaySeries series;
  final ReportPalette palette;
  final Color emptyColor;
  final Color borderColor;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final frame = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(8),
    );
    canvas.save();
    canvas.clipRRect(frame);
    canvas.drawRect(Offset.zero & size, Paint()..color = emptyColor);
    final n = series.length;
    if (n > 0) {
      switch (kind) {
        case DayTrackKind.mode:
          _paintMode(canvas, size, n);
        case DayTrackKind.grid:
          _paintGrid(canvas, size, n);
        case DayTrackKind.sun:
          _paintSun(canvas, size, n);
      }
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

  Rect _rect(_Run run, Size size, int n) => Rect.fromLTRB(
    run.from / n * size.width,
    0,
    run.to / n * size.width,
    size.height,
  );

  void _label(Canvas canvas, Rect rect, String text, Color color) {
    if (rect.width < 52) {
      return;
    }
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: textStyle.copyWith(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.2,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    if (painter.width + 8 > rect.width) {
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

  void _paintMode(Canvas canvas, Size size, int n) {
    final runs = _runs(n, (i) {
      final mode = series.mode[i];
      return mode == null ? null : (mode == 'battery' ? 1 : 0);
    });
    for (final run in runs) {
      final rect = _rect(run, size, n);
      final battery = run.key == 1;
      canvas.drawRect(
        rect,
        Paint()..color = battery ? palette.battery : palette.grid,
      );
      _label(canvas, rect, battery ? 'Bateria' : 'Rede', Colors.white);
    }
  }

  void _paintGrid(Canvas canvas, Size size, int n) {
    final runs = _runs(n, (i) {
      final value = series.grid[i];
      return value == null ? null : (value >= 0.5 ? 1 : 0);
    });
    for (final run in runs) {
      final rect = _rect(run, size, n);
      if (run.key == 1) {
        canvas.drawRect(
          rect,
          Paint()..color = palette.grid.withValues(alpha: dark ? 0.26 : 0.2),
        );
        _label(canvas, rect, 'Presente', palette.gridInk);
      } else {
        _hatch(canvas, rect.width < 3 ? rect.inflate(1.5) : rect);
        _label(canvas, rect, 'Faltou', Colors.white);
      }
    }
  }

  /// Diagonal stripes, so "no grid" does not depend on color alone.
  void _hatch(Canvas canvas, Rect rect) {
    canvas.save();
    canvas.clipRect(rect);
    canvas.drawRect(rect, Paint()..color = palette.absent);
    final stripe = Paint()
      ..color = const Color(0xFF5C1A12).withValues(alpha: 0.7)
      ..strokeWidth = 4;
    for (
      var x = rect.left - rect.height;
      x < rect.right + rect.height;
      x += 11
    ) {
      canvas.drawLine(
        Offset(x, rect.bottom),
        Offset(x + rect.height, rect.top),
        stripe,
      );
    }
    canvas.restore();
  }

  void _paintSun(Canvas canvas, Size size, int n) {
    final peak = series.peakSolar;
    if (peak <= 0) {
      return;
    }
    for (var i = 0; i < n; i++) {
      final watts = series.solarW[i];
      if (watts == null || watts <= 5) {
        continue;
      }
      final alpha = 0.22 + 0.78 * math.min(1.0, watts / peak);
      canvas.drawRect(
        Rect.fromLTRB(
          i / n * size.width,
          0,
          (i + 1) / n * size.width + 0.5,
          size.height,
        ),
        Paint()..color = palette.sun.withValues(alpha: alpha),
      );
    }
  }

  @override
  bool shouldRepaint(DayTrackPainter old) =>
      old.series != series ||
      old.kind != kind ||
      old.palette != palette ||
      old.textStyle != textStyle ||
      old.dark != dark;
}

extension on DaySeries {
  double get peakSolar {
    var peak = 0.0;
    for (final value in solarW) {
      if (value != null && value > peak) {
        peak = value;
      }
    }
    return peak;
  }
}

/// Cursor and "now" lines drawn over the strips or the curve.
class DayMarkerPainter extends CustomPainter {
  DayMarkerPainter({required this.color, this.cursor, this.now, this.top = 0});

  final Color color;

  /// 0..1 along the day.
  final double? cursor;
  final double? now;
  final double top;

  @override
  void paint(Canvas canvas, Size size) {
    final nowX = now;
    if (nowX != null) {
      canvas.drawLine(
        Offset(nowX * size.width, 0),
        Offset(nowX * size.width, size.height),
        Paint()
          ..color = color
          ..strokeWidth = 2,
      );
    }
    final cursorX = cursor;
    if (cursorX != null) {
      canvas.drawLine(
        Offset(cursorX * size.width, top),
        Offset(cursorX * size.width, size.height),
        Paint()
          ..color = color.withValues(alpha: 0.6)
          ..strokeWidth = 2,
      );
    }
  }

  @override
  bool shouldRepaint(DayMarkerPainter old) =>
      old.cursor != cursor || old.now != now || old.color != color;
}

/// "0h 6h 12h 18h 24h" under a plot, and a pill "agora" where the running day
/// is now.
class DayAxisPainter extends CustomPainter {
  DayAxisPainter({
    required this.textColor,
    required this.pillColor,
    required this.pillTextColor,
    required this.textStyle,
    this.now,
  });

  final TextStyle textStyle;
  final Color textColor;
  final Color pillColor;
  final Color pillTextColor;
  final double? now;

  @override
  void paint(Canvas canvas, Size size) {
    final style = textStyle.copyWith(
      fontSize: 11,
      color: textColor,
      height: 1.2,
    );
    const marks = [
      (0.0, '0h'),
      (0.25, '6h'),
      (0.5, '12h'),
      (0.75, '18h'),
      (1.0, '24h'),
    ];
    for (final (fraction, text) in marks) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: TextDirection.ltr,
      )..layout();
      final dx = fraction == 0
          ? 0.0
          : fraction == 1
          ? size.width - painter.width
          : fraction * size.width - painter.width / 2;
      painter.paint(canvas, Offset(dx, 2));
    }
    final nowFraction = now;
    if (nowFraction != null) {
      final painter = TextPainter(
        text: TextSpan(
          text: 'agora',
          style: textStyle.copyWith(
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            color: pillTextColor,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final width = painter.width + 16;
      final left = (nowFraction * size.width - width / 2)
          .clamp(0.0, math.max(0.0, size.width - width))
          .toDouble();
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(left, 17, width, 17),
          const Radius.circular(99),
        ),
        Paint()..color = pillColor,
      );
      painter.paint(canvas, Offset(left + 8, 17 + (17 - painter.height) / 2));
    }
  }

  @override
  bool shouldRepaint(DayAxisPainter old) =>
      old.now != now ||
      old.textColor != textColor ||
      old.textStyle != textStyle;
}

/// Consumption (slate area), sun (gold) and battery level (red, right axis)
/// along the 24 hours.
class DayCurvePainter extends CustomPainter {
  DayCurvePainter({
    required this.series,
    required this.palette,
    required this.maxWatts,
    required this.gridColor,
    required this.labelColor,
    required this.labelBackground,
    required this.textStyle,
    this.cursor,
    this.now,
    this.nowColor = Colors.black,
    this.dotRing = Colors.white,
  });

  final DaySeries series;
  final TextStyle textStyle;
  final ReportPalette palette;
  final double maxWatts;
  final Color gridColor;
  final Color labelColor;
  final Color labelBackground;
  final Color nowColor;
  final Color dotRing;
  final int? cursor;
  final double? now;

  static const double _top = 10;
  static const double _bottom = 4;

  double _x(int i, Size size) => (i + 0.5) / series.length * size.width;

  double _y(double watts, Size size) =>
      size.height -
      _bottom -
      math.min(watts, maxWatts) / maxWatts * (size.height - _top - _bottom);

  double _ySoc(double percent, Size size) =>
      size.height -
      _bottom -
      percent.clamp(0.0, 100.0) / 100 * (size.height - _top - _bottom);

  List<List<Offset>> _paths(
    List<double?> values,
    double Function(double) toY,
    Size size,
  ) {
    final out = <List<Offset>>[];
    var current = <Offset>[];
    for (var i = 0; i < values.length; i++) {
      final value = values[i];
      if (value == null) {
        if (current.isNotEmpty) {
          out.add(current);
        }
        current = <Offset>[];
        continue;
      }
      current.add(Offset(_x(i, size), toY(value)));
    }
    if (current.isNotEmpty) {
      out.add(current);
    }
    return out.where((run) => run.length >= 2).toList();
  }

  Path _line(List<Offset> points) {
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (final point in points.skip(1)) {
      path.lineTo(point.dx, point.dy);
    }
    return path;
  }

  Path _area(List<Offset> points, double base) => _line(points)
    ..lineTo(points.last.dx, base)
    ..lineTo(points.first.dx, base)
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    if (series.length < 2) {
      return;
    }
    final base = _y(0, size);
    final grid = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (final watts in [0.0, maxWatts / 2, maxWatts]) {
      final y = _y(watts, size);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    for (final fraction in [0.25, 0.5, 0.75]) {
      canvas.drawLine(
        Offset(fraction * size.width, 0),
        Offset(fraction * size.width, size.height),
        grid,
      );
    }

    final load = _paths(series.loadW, (v) => _y(v, size), size);
    final sun = series.hasSun
        ? _paths(series.solarW, (v) => _y(v, size), size)
        : const <List<Offset>>[];
    final soc = _paths(series.soc, (v) => _ySoc(v, size), size);

    for (final run in load) {
      canvas.drawPath(
        _area(run, base),
        Paint()..color = palette.home.withValues(alpha: 0.22),
      );
    }
    for (final run in sun) {
      canvas.drawPath(
        _area(run, base),
        Paint()..color = palette.sun.withValues(alpha: 0.3),
      );
    }
    Paint stroke(Color color, double width) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round
      ..strokeWidth = width
      ..color = color;
    for (final run in load) {
      canvas.drawPath(_line(run), stroke(palette.home, 1.8));
    }
    for (final run in sun) {
      canvas.drawPath(_line(run), stroke(palette.sun, 2));
    }
    for (final run in soc) {
      canvas.drawPath(_line(run), stroke(palette.battery, 2.2));
    }

    final nowX = now;
    if (nowX != null) {
      canvas.drawLine(
        Offset(nowX * size.width, 0),
        Offset(nowX * size.width, size.height),
        Paint()
          ..color = nowColor
          ..strokeWidth = 2,
      );
    }

    _paintAxisLabels(canvas, size, soc.isNotEmpty);

    final index = cursor;
    if (index != null && index >= 0 && index < series.length) {
      final x = _x(index, size);
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, size.height),
        Paint()
          ..color = nowColor.withValues(alpha: 0.6)
          ..strokeWidth = 2,
      );
      final watts = series.loadW[index];
      if (watts != null) {
        _dot(canvas, Offset(x, _y(watts, size)), palette.home);
      }
      final level = series.soc[index];
      if (level != null) {
        _dot(canvas, Offset(x, _ySoc(level, size)), palette.battery);
      }
    }
  }

  void _dot(Canvas canvas, Offset at, Color color) {
    canvas.drawCircle(at, 6.5, Paint()..color = dotRing);
    canvas.drawCircle(at, 4.5, Paint()..color = color);
  }

  void _pill(
    Canvas canvas,
    String text,
    double y,
    Color color, {
    required bool right,
    required double width,
  }) {
    final style = textStyle.copyWith(fontSize: 10.5, color: color, height: 1.1);
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    final left = right ? width - painter.width - 6 : 0.0;
    final rect = Rect.fromLTWH(left, y, painter.width + 6, painter.height + 3);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(4)),
      Paint()..color = labelBackground,
    );
    painter.paint(canvas, Offset(left + 3, y + 1.5));
  }

  void _paintAxisLabels(Canvas canvas, Size size, bool withSoc) {
    final levels = [(maxWatts, 2.0), (maxWatts / 2, -7.0), (0.0, -17.0)];
    for (final (watts, shift) in levels) {
      _pill(
        canvas,
        '${wholeText(watts)} W',
        _y(watts, size) + shift,
        labelColor,
        right: false,
        width: size.width,
      );
    }
    if (withSoc) {
      final percents = [(100.0, 2.0), (50.0, -7.0), (0.0, -17.0)];
      for (final (percent, shift) in percents) {
        _pill(
          canvas,
          '${percent.round()}%',
          _ySoc(percent, size) + shift,
          palette.batteryInk,
          right: true,
          width: size.width,
        );
      }
    }
  }

  @override
  bool shouldRepaint(DayCurvePainter old) =>
      old.series != series ||
      old.cursor != cursor ||
      old.now != now ||
      old.maxWatts != maxWatts ||
      old.palette != palette ||
      old.textStyle != textStyle ||
      old.gridColor != gridColor;
}
