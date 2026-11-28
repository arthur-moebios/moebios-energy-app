import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../common/sun_rest_style.dart';
import 'history_models.dart';

/// Height of the whole plot, axis labels included.
const historyPlotHeight = 246.0;

/// Left margin of the plot (the numbers of the vertical axis).
const historyPlotLeft = 34.0;

const _plotTop = 12.0;
const _axisHeight = 34.0;

/// Index of the bar under [dx] (a position inside the plot widget).
int historyBucketAt(double dx, double width, int count) {
  final inner = width - historyPlotLeft;
  if (inner <= 0 || count <= 0) {
    return 0;
  }
  return ((dx - historyPlotLeft) / inner * count).floor().clamp(0, count - 1);
}

void _label(
  Canvas canvas,
  String text,
  Offset at,
  TextStyle style, {
  TextAlign align = TextAlign.center,
  double maxWidth = 200,
  bool ellipsis = false,
}) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
    textAlign: align,
    maxLines: 1,
    ellipsis: ellipsis ? '…' : null,
  )..layout(maxWidth: maxWidth);
  final dx = switch (align) {
    TextAlign.right || TextAlign.end => at.dx - painter.width,
    TextAlign.center => at.dx - painter.width / 2,
    _ => at.dx,
  };
  painter.paint(canvas, Offset(dx, at.dy));
}

/// Where the pill of [_tip] goes: [text] centered on [x], its bottom edge at
/// [bottom].
Rect _tipRect(Size size, TextPainter painter, double x, double bottom) {
  final width = painter.width + 18;
  final height = painter.height + 9;
  final left = (x - width / 2)
      .clamp(historyPlotLeft, math.max(historyPlotLeft, size.width - width))
      .toDouble();
  return Rect.fromLTWH(left, math.max(0.0, bottom - height), width, height);
}

TextPainter _tipText(String text, TextStyle style, Color ink) => TextPainter(
  text: TextSpan(
    text: text,
    style: style.copyWith(
      color: ink,
      fontSize: 12.5,
      fontWeight: FontWeight.w700,
      height: 1.1,
    ),
  ),
  textDirection: TextDirection.ltr,
)..layout();

/// A dark pill with the figures of the bar that was touched.
void _tip(Canvas canvas, Size size, TextPainter painter, Rect box, Color fill) {
  canvas.drawRRect(
    RRect.fromRectAndRadius(box, const Radius.circular(99)),
    Paint()..color = fill,
  );
  painter.paint(canvas, Offset(box.left + 9, box.top + 4.5));
}

/// A bar that is not final: pale and hatched.
void _hatch(Canvas canvas, RRect bar, Color stripe) {
  canvas.save();
  canvas.clipRRect(bar);
  final paint = Paint()
    ..color = stripe
    ..strokeWidth = 1.6;
  final rect = bar.outerRect;
  for (var x = rect.left - rect.height; x < rect.right; x += 6) {
    canvas.drawLine(
      Offset(x, rect.bottom),
      Offset(x + rect.height, rect.top),
      paint,
    );
  }
  canvas.restore();
}

RRect _bar(Rect rect, {double top = 4, double bottom = 0}) =>
    RRect.fromRectAndCorners(
      rect,
      topLeft: Radius.circular(math.min(top, rect.width / 2)),
      topRight: Radius.circular(math.min(top, rect.width / 2)),
      bottomLeft: Radius.circular(bottom),
      bottomRight: Radius.circular(bottom),
    );

void _drawBar(
  Canvas canvas,
  Rect rect,
  Color color,
  Color surface, {
  required bool incomplete,
  double top = 4,
}) {
  if (rect.height <= 0) {
    return;
  }
  final bar = _bar(rect, top: top);
  canvas.drawRRect(
    bar,
    Paint()..color = incomplete ? color.withValues(alpha: 0.42) : color,
  );
  if (incomplete) {
    _hatch(canvas, bar, surface.withValues(alpha: 0.7));
  }
}

class _Frame {
  _Frame(Size size, this.max)
    : left = historyPlotLeft,
      top = _plotTop,
      width = size.width - historyPlotLeft,
      height = size.height - _plotTop - _axisHeight;

  final double max;
  final double left;
  final double top;
  final double width;
  final double height;

  double get bottom => top + height;

  double y(double value) => bottom - value.clamp(0, max) / max * height;
}

void _paintAxes(
  Canvas canvas,
  Size size,
  _Frame frame,
  SunRestColors colors,
  TextStyle style,
) {
  final rule = Paint()
    ..color = colors.rule
    ..strokeWidth = 1;
  final labelStyle = style.copyWith(fontSize: 11, color: colors.faint);
  for (final value in [frame.max, frame.max / 2, 0.0]) {
    final y = frame.y(value);
    canvas.drawLine(Offset(frame.left, y), Offset(size.width, y), rule);
    _label(
      canvas,
      axisNumber(value),
      Offset(frame.left - 6, y - 7),
      labelStyle,
      align: TextAlign.right,
    );
  }
}

/// Hour by hour columns: the sun hours on a band, every hour one bar, and in
/// the 16h–16h view the line of what the panels gave.
class HistoryHoursPainter extends CustomPainter {
  HistoryHoursPainter({
    required this.model,
    required this.colors,
    required this.textStyle,
    required this.max,
    this.selected,
  });

  final HistoryModel model;
  final SunRestColors colors;
  final TextStyle textStyle;
  final double max;
  final int? selected;

  @override
  void paint(Canvas canvas, Size size) {
    final frame = _Frame(size, max);
    final hours = model.hours;
    final n = hours.length;
    if (n == 0) {
      return;
    }
    final slot = frame.width / n;
    _paintAxes(canvas, size, frame, colors, textStyle);

    // The sun hours: a soft band behind the bars.
    final band = Paint()..color = colors.sun.withValues(alpha: 0.14);
    for (final (i, hour) in hours.indexed) {
      if (hour.sun) {
        canvas.drawRect(
          Rect.fromLTWH(frame.left + i * slot, frame.top, slot, frame.height),
          band,
        );
      }
    }
    final bandStyle = textStyle.copyWith(
      fontSize: 11,
      fontWeight: FontWeight.w700,
      color: colors.sunInk,
    );
    for (final (from, to) in model.sunRuns) {
      final width = (to - from + 1) * slot;
      _label(
        canvas,
        'Horas de sol',
        Offset(frame.left + from * slot + width / 2, frame.top + 3),
        bandStyle,
        maxWidth: math.max(10, width - 4),
        ellipsis: true,
      );
    }

    if (selected != null && selected! >= 0 && selected! < n) {
      final rect = Rect.fromLTWH(
        frame.left + selected! * slot,
        frame.top,
        slot,
        frame.height,
      );
      canvas.drawRect(
        rect,
        Paint()..color = colors.ink.withValues(alpha: 0.08),
      );
      canvas.drawRect(
        rect.deflate(1),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = colors.ink.withValues(alpha: 0.22),
      );
    }

    final barWidth = math.min(26.0, math.max(3.0, slot - 3));
    for (final (i, hour) in hours.indexed) {
      final centre = frame.left + (i + 0.5) * slot;
      if (hour.kwh == null) {
        final dots = Paint()
          ..color = colors.faint
          ..strokeWidth = 2;
        final half = slot * 0.35;
        for (var x = centre - half; x < centre + half; x += 4) {
          canvas.drawLine(
            Offset(x, frame.bottom - 1),
            Offset(math.min(x + 1.5, centre + half), frame.bottom - 1),
            dots,
          );
        }
        continue;
      }
      final top = frame.y(hour.kwh!);
      final rect = Rect.fromLTRB(
        centre - barWidth / 2,
        math.min(top, frame.bottom - 2),
        centre + barWidth / 2,
        frame.bottom,
      );
      _drawBar(
        canvas,
        rect,
        hour.sun ? colors.sun : colors.rest,
        colors.surface,
        incomplete: hour.incomplete,
      );
    }

    if (model.isCycle) {
      _paintPanels(canvas, frame, slot);
    }
    _paintHourLabels(canvas, frame, slot);

    final pick = selected;
    if (pick != null && pick >= 0 && pick < n) {
      final hour = hours[pick];
      final top = hour.kwh == null ? frame.bottom : frame.y(hour.kwh!);
      final text = _tipText(
        '${hour.hour}h · ${hour.kwh == null ? 'sem leitura' : '${histKwh(hour.kwh)} kWh'}',
        textStyle,
        colors.surface,
      );
      final box = _tipRect(
        size,
        text,
        frame.left + (pick + 0.5) * slot,
        math.max(frame.top + 22, top) - 6,
      );
      _tip(canvas, size, text, box, colors.ink);
    }
  }

  void _paintPanels(Canvas canvas, _Frame frame, double slot) {
    final line = Paint()
      ..color = colors.panels
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    var path = Path();
    var count = 0;
    void flush() {
      if (count > 1) {
        canvas.drawPath(path, line);
      }
      path = Path();
      count = 0;
    }

    final dots = <Offset>[];
    for (final (i, hour) in model.hours.indexed) {
      final solar = hour.solar;
      if (solar == null) {
        flush();
        continue;
      }
      final at = Offset(frame.left + (i + 0.5) * slot, frame.y(solar));
      dots.add(at);
      count == 0 ? path.moveTo(at.dx, at.dy) : path.lineTo(at.dx, at.dy);
      count++;
    }
    flush();
    for (final at in dots) {
      canvas.drawCircle(at, 3.6, Paint()..color = colors.surface);
      canvas.drawCircle(
        at,
        3.6,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8
          ..color = colors.panels,
      );
    }
  }

  void _paintHourLabels(Canvas canvas, _Frame frame, double slot) {
    final base = textStyle.copyWith(fontSize: 11, color: colors.muted);
    final small = textStyle.copyWith(fontSize: 10.5, color: colors.faint);
    for (final (i, hour) in model.hours.indexed) {
      final isPick = i == selected;
      // The label of the picked hour is bold; the regular ones next to it
      // step aside so they do not run into it.
      final crowded = selected != null && !isPick && (i - selected!).abs() <= 1;
      final shown = isPick || (i % 3 == 0 && !crowded);
      if (!shown) {
        continue;
      }
      final x = frame.left + (i + 0.5) * slot;
      _label(
        canvas,
        '${hour.hour}h',
        Offset(x, frame.bottom + 5),
        isPick
            ? base.copyWith(fontWeight: FontWeight.w800, color: colors.ink)
            : base,
        maxWidth: 40,
      );
      if (model.multiDate && (i == 0 || hour.hour == 0)) {
        _label(
          canvas,
          dayMonth(hour.date),
          Offset(x, frame.bottom + 19),
          small,
          maxWidth: 44,
        );
      }
    }
  }

  @override
  bool shouldRepaint(HistoryHoursPainter old) =>
      old.model != model ||
      old.selected != selected ||
      old.colors != colors ||
      old.max != max;
}

/// Day by day or month by month: every bar is the sun hours with the rest of
/// the day piled on top, and a dashed line marks the average.
class HistoryGroupsPainter extends CustomPainter {
  HistoryGroupsPainter({
    required this.model,
    required this.colors,
    required this.textStyle,
    required this.max,
    this.selected,
  });

  final HistoryModel model;
  final SunRestColors colors;
  final TextStyle textStyle;
  final double max;
  final int? selected;

  @override
  void paint(Canvas canvas, Size size) {
    final frame = _Frame(size, max);
    final groups = model.groups;
    final n = groups.length;
    if (n == 0) {
      return;
    }
    final slot = frame.width / n;
    _paintAxes(canvas, size, frame, colors, textStyle);

    if (selected != null && selected! >= 0 && selected! < n) {
      final rect = Rect.fromLTWH(
        frame.left + selected! * slot,
        frame.top,
        slot,
        frame.height,
      );
      canvas.drawRect(
        rect,
        Paint()..color = colors.ink.withValues(alpha: 0.08),
      );
      canvas.drawRect(
        rect.deflate(1),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = colors.ink.withValues(alpha: 0.22),
      );
    }

    final barWidth = math.min(48.0, slot * 0.78);
    for (final (i, group) in groups.indexed) {
      final centre = frame.left + (i + 0.5) * slot;
      final sun = group.sun ?? 0;
      final rest = group.rest ?? 0;
      final left = centre - barWidth / 2;
      final right = centre + barWidth / 2;
      // The sun hours at the bottom, the rest of the day piled on top.
      final sunTop = sun > 0
          ? math.min(frame.y(sun), frame.bottom - 2)
          : frame.bottom;
      final restHeight = rest > 0
          ? math.max(2.0, rest / max * frame.height)
          : 0.0;
      if (sun > 0) {
        _drawBar(
          canvas,
          Rect.fromLTRB(left, sunTop, right, frame.bottom),
          colors.sun,
          colors.surface,
          incomplete: group.incomplete,
          top: rest > 0 ? 0 : 4,
        );
      }
      if (rest > 0) {
        _drawBar(
          canvas,
          Rect.fromLTRB(left, sunTop - restHeight, right, sunTop),
          colors.rest,
          colors.surface,
          incomplete: group.incomplete,
        );
      }
    }

    // The pill of the picked bar, worked out first: the label of the average
    // steps aside when the two would sit on top of each other.
    final pick = selected;
    TextPainter? tipText;
    Rect? tipBox;
    if (pick != null && pick >= 0 && pick < n) {
      final total = groups[pick].total;
      final top = total == null ? frame.bottom : frame.y(total);
      tipText = _tipText(
        total == null ? 'sem leitura' : '${histKwh(total)} kWh',
        textStyle,
        colors.surface,
      );
      tipBox = _tipRect(
        size,
        tipText,
        frame.left + (pick + 0.5) * slot,
        math.max(frame.top + 22, top) - 6,
      );
    }

    final average = model.byDay ? model.averageTotal : null;
    if (average != null) {
      final y = frame.y(average);
      final dash = Paint()
        ..color = colors.restInk
        ..strokeWidth = 1.5;
      for (var x = frame.left; x < size.width; x += 8) {
        canvas.drawLine(
          Offset(x, y),
          Offset(math.min(x + 4.5, size.width), y),
          dash,
        );
      }
      final painter = TextPainter(
        text: TextSpan(
          text: 'média ${histKwh(average)}',
          style: textStyle.copyWith(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: colors.restInk,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final box = Rect.fromLTWH(
        size.width - painter.width - 12,
        y - painter.height - 6,
        painter.width + 12,
        painter.height + 2,
      );
      if (tipBox == null || !tipBox.inflate(2).overlaps(box)) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(box, const Radius.circular(99)),
          Paint()..color = colors.surface.withValues(alpha: 0.92),
        );
        painter.paint(canvas, Offset(box.left + 6, box.top + 1));
      }
    }

    _paintGroupLabels(canvas, frame, slot);

    if (tipText != null && tipBox != null) {
      _tip(canvas, size, tipText, tipBox, colors.ink);
    }
  }

  void _paintGroupLabels(Canvas canvas, _Frame frame, double slot) {
    final base = textStyle.copyWith(fontSize: 11, color: colors.muted);
    final small = textStyle.copyWith(fontSize: 10.5, color: colors.faint);
    // Twelve months do not all fit on a small phone: every other one then.
    final step = model.byDay ? 1 : (slot >= 24 ? 1 : 2);
    for (final (i, group) in model.groups.indexed) {
      final isPick = i == selected;
      final crowded =
          selected != null &&
          !isPick &&
          (i - selected!).abs() <= 1 &&
          slot < 30;
      if ((i % step != 0 && !isPick) || crowded) {
        continue;
      }
      final x = frame.left + (i + 0.5) * slot;
      final style = isPick
          ? base.copyWith(fontWeight: FontWeight.w800, color: colors.ink)
          : base;
      if (model.byDay) {
        final p = dayParts(group.key);
        _label(canvas, p.weekday, Offset(x, frame.bottom + 5), style);
        _label(
          canvas,
          p.day.toString().padLeft(2, '0'),
          Offset(x, frame.bottom + 19),
          isPick ? style : small,
        );
      } else {
        final year = group.key.substring(0, 4);
        final month = int.parse(group.key.substring(5, 7));
        _label(
          canvas,
          monthAbbreviation(group.key),
          Offset(x, frame.bottom + 5),
          style,
          maxWidth: 40,
        );
        if (i == 0 || month == 1) {
          _label(
            canvas,
            year.substring(2),
            Offset(x, frame.bottom + 19),
            small,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(HistoryGroupsPainter old) =>
      old.model != model ||
      old.selected != selected ||
      old.colors != colors ||
      old.max != max;
}
