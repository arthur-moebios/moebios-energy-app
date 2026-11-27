import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../shared/formatters.dart';
import 'live_chart_model.dart';
import 'live_models.dart';
import 'live_palette.dart';

const double _plotHeight = 108;
const double _stripGap = 8;
const double _stripHeight = 10;
const double _chartHeight = _plotHeight + _stripGap + _stripHeight;

String _watts(double? value) =>
    value == null ? '—' : formatValue(value, decimals: 0, suffix: ' W');

/// "Na rede" / "Na bateria" / "Sem rede, na bateria".
String sourceLabel(PowerSource source) => switch (source) {
  PowerSource.grid => 'Na rede',
  PowerSource.battery => 'Na bateria',
  PowerSource.noGrid => 'Sem rede, na bateria',
};

/// The sentence a screen reader says for the chart: the same facts the
/// drawing shows, in plain words.
String lastHourDescription(LiveSeries series, {required int bucketSeconds}) {
  final points = series.points;
  if (points.isEmpty) {
    return 'Última hora: ainda sem dados.';
  }
  final loads = [
    for (final point in points)
      if (point.loadW != null) point.loadW!,
  ];
  final parts = <String>[];
  if (loads.isNotEmpty) {
    final low = loads.reduce(math.min);
    final high = loads.reduce(math.max);
    parts.add(
      'consumo da casa entre ${_watts(low)} e ${_watts(high)}, '
      'agora ${_watts(series.last?.loadW)}',
    );
  }
  if (series.hasSun) {
    final peak = series.points
        .map((point) => point.solarW ?? 0)
        .reduce(math.max);
    parts.add('sol até ${_watts(peak)}, agora ${_watts(series.last?.solarW)}');
  } else {
    parts.add('sem geração de sol');
  }
  final minutes = minutesBySource(points, bucketSeconds);
  final sources = [
    if (minutes[PowerSource.grid]! > 0)
      '${minutes[PowerSource.grid]} min na rede',
    if (minutes[PowerSource.battery]! > 0)
      '${minutes[PowerSource.battery]} min na bateria',
    if (minutes[PowerSource.noGrid]! > 0)
      '${minutes[PowerSource.noGrid]} min sem rede',
  ];
  if (sources.isNotEmpty) {
    parts.add('a casa ficou ${sources.join(', ')}');
  }
  return 'Última hora: ${parts.join('; ')}.';
}

/// "Última hora": the consumption of the house (gray area), the sun (amber
/// line) and, under them, a strip that says where the energy came from at each
/// moment. Touch or drag to read the time and the values of one point.
class LastHourChart extends StatefulWidget {
  const LastHourChart({
    required this.series,
    required this.serverTime,
    this.minutes = 60,
    this.bucketSeconds = 30,
    this.live = true,
    super.key,
  });

  final LiveSeries series;

  /// Epoch seconds of the end of the window (the server clock).
  final double serverTime;
  final int minutes;
  final int bucketSeconds;

  /// False when the inverter is not sending: the "agora" marker is hidden.
  final bool live;

  @override
  State<LastHourChart> createState() => _LastHourChartState();
}

class _LastHourChartState extends State<LastHourChart> {
  double? _cursorT;
  Timer? _hideTimer;

  @override
  void dispose() {
    _hideTimer?.cancel();
    super.dispose();
  }

  double get _tEnd =>
      math.max(widget.serverTime, widget.series.last?.t ?? widget.serverTime);

  void _select(double dx, double width) {
    _hideTimer?.cancel();
    if (width <= 0 || widget.series.points.isEmpty) {
      return;
    }
    final t0 = windowStart(_tEnd, widget.minutes);
    final t = t0 + (dx / width).clamp(0.0, 1.0) * widget.minutes * 60;
    final index = nearestIndex(widget.series.points, t);
    if (index >= 0) {
      setState(() => _cursorT = widget.series.points[index].t);
    }
  }

  void _hideLater() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(milliseconds: 2500), () {
      if (mounted) {
        setState(() => _cursorT = null);
      }
    });
  }

  LivePoint? get _cursorPoint {
    final cursor = _cursorT;
    if (cursor == null) {
      return null;
    }
    final points = widget.series.points;
    final index = nearestIndex(points, cursor);
    return index < 0 ? null : points[index];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = LivePalette.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final series = widget.series;
    final points = series.points;
    final yMax = niceMax(math.max(series.peakW, 250));
    final tEnd = _tEnd;
    final cursor = _cursorPoint;
    final labelStyle = theme.textTheme.bodySmall?.copyWith(color: muted);

    return Semantics(
      container: true,
      label: lastHourDescription(series, bucketSeconds: widget.bucketSeconds),
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Última hora',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                _LegendSwatch(color: palette.home, label: 'Consumo'),
                if (series.hasSun) ...[
                  const SizedBox(width: 14),
                  _LegendSwatch(color: palette.sun, label: 'Sol', line: true),
                ],
              ],
            ),
            const SizedBox(height: 10),
            if (points.isEmpty)
              SizedBox(
                height: 64,
                child: Center(
                  child: Text(
                    'Ainda sem dados da última hora.',
                    style: labelStyle,
                  ),
                ),
              )
            else
              LayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.maxWidth;
                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (details) {
                      _select(details.localPosition.dx, width);
                      _hideLater();
                    },
                    onHorizontalDragStart: (details) =>
                        _select(details.localPosition.dx, width),
                    onHorizontalDragUpdate: (details) =>
                        _select(details.localPosition.dx, width),
                    onHorizontalDragEnd: (_) => _hideLater(),
                    onHorizontalDragCancel: _hideLater,
                    child: SizedBox(
                      key: const ValueKey('live-chart-area'),
                      height: _chartHeight,
                      width: width,
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: CustomPaint(
                              painter: _ChartPainter(
                                points: points,
                                tEnd: tEnd,
                                minutes: widget.minutes,
                                bucketSeconds: widget.bucketSeconds,
                                yMax: yMax,
                                palette: palette,
                                hasSun: series.hasSun,
                                showNow: widget.live,
                                cursorT: cursor?.t,
                                gridColor: theme.colorScheme.onSurface
                                    .withValues(alpha: 0.1),
                                trackColor: theme.colorScheme.onSurface
                                    .withValues(alpha: 0.06),
                                labelColor: muted,
                                labelStyle: (labelStyle ?? const TextStyle())
                                    .copyWith(fontSize: 11, color: muted),
                                haloColor:
                                    theme.cardTheme.color ??
                                    theme.colorScheme.surface,
                              ),
                            ),
                          ),
                          if (cursor != null)
                            Positioned.fill(
                              child: IgnorePointer(
                                child: Align(
                                  alignment: Alignment(
                                    2 *
                                            (((cursor.t -
                                                        windowStart(
                                                          tEnd,
                                                          widget.minutes,
                                                        )) /
                                                    (widget.minutes * 60))
                                                .clamp(0.0, 1.0)) -
                                        1,
                                    -1,
                                  ),
                                  child: _Tip(point: cursor, palette: palette),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'há ${widget.minutes} min',
                    style: labelStyle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Expanded(
                  child: Text(
                    'há ${widget.minutes ~/ 2} min',
                    style: labelStyle,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Expanded(
                  child: Text(
                    'agora',
                    style: labelStyle,
                    textAlign: TextAlign.end,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 16,
              runSpacing: 4,
              children: [
                _SourceKey(
                  source: PowerSource.grid,
                  label: 'na rede',
                  palette: palette,
                ),
                _SourceKey(
                  source: PowerSource.battery,
                  label: 'na bateria',
                  palette: palette,
                ),
                _SourceKey(
                  source: PowerSource.noGrid,
                  label: 'sem rede',
                  palette: palette,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Tip extends StatelessWidget {
  const _Tip({required this.point, required this.palette});

  final LivePoint point;
  final LivePalette palette;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final percent = point.batteryPercent;
    final first =
        '${clockBrasilia(point.t)} · ${sourceLabel(point.source)}'
        '${percent == null ? '' : ' · bateria ${formatValue(percent, decimals: 0)}%'}';
    final second =
        'Consumo ${_watts(point.loadW)} · Sol ${_watts(point.solarW)}';
    return Container(
      key: const ValueKey('live-chart-tip'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.colorScheme.outlineVariant),
        boxShadow: const [
          BoxShadow(
            color: Color(0x26000000),
            blurRadius: 6,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            first,
            style: theme.textTheme.bodySmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          Text(second, style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }
}

class _LegendSwatch extends StatelessWidget {
  const _LegendSwatch({
    required this.color,
    required this.label,
    this.line = false,
  });

  final Color color;
  final String label;
  final bool line;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: line ? 16 : 12,
          height: line ? 3 : 12,
          decoration: BoxDecoration(
            color: line ? color : color.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(line ? 2 : 3),
            border: line ? null : Border.all(color: color, width: 1.4),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _SourceKey extends StatelessWidget {
  const _SourceKey({
    required this.source,
    required this.label,
    required this.palette,
  });

  final PowerSource source;
  final String label;
  final LivePalette palette;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: SizedBox(
            width: 16,
            height: 10,
            child: CustomPaint(
              painter: _SwatchPainter(source: source, palette: palette),
            ),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _SwatchPainter extends CustomPainter {
  _SwatchPainter({required this.source, required this.palette});

  final PowerSource source;
  final LivePalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    if (source == PowerSource.noGrid) {
      paintHatchedRect(canvas, rect, palette);
    } else {
      canvas.drawRect(rect, Paint()..color = palette.colorOf(source));
    }
  }

  @override
  bool shouldRepaint(_SwatchPainter oldDelegate) =>
      oldDelegate.source != source || oldDelegate.palette != palette;
}

class _ChartPainter extends CustomPainter {
  _ChartPainter({
    required this.points,
    required this.tEnd,
    required this.minutes,
    required this.bucketSeconds,
    required this.yMax,
    required this.palette,
    required this.hasSun,
    required this.showNow,
    required this.cursorT,
    required this.gridColor,
    required this.trackColor,
    required this.labelColor,
    required this.labelStyle,
    required this.haloColor,
  });

  final List<LivePoint> points;
  final double tEnd;
  final int minutes;
  final int bucketSeconds;
  final double yMax;
  final LivePalette palette;
  final bool hasSun;
  final bool showNow;
  final double? cursorT;
  final Color gridColor;
  final Color trackColor;
  final Color labelColor;
  final TextStyle labelStyle;
  final Color haloColor;

  @override
  void paint(Canvas canvas, Size size) {
    final width = size.width;
    final span = minutes * 60.0;
    final t0 = windowStart(tEnd, minutes);
    final gap = gapSeconds(bucketSeconds);
    double x(double t) => ((t - t0) / span).clamp(0.0, 1.0) * width;
    double y(double value) =>
        _plotHeight - 2 - (value / yMax).clamp(0.0, 1.0) * (_plotHeight - 8);
    final base = _plotHeight - 2;

    // Grid: 0, half and top of the scale, and the quarter hours.
    final grid = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (final fraction in const [0.0, 0.5, 1.0]) {
      final dy = y(yMax * fraction);
      canvas.drawLine(Offset(0, dy), Offset(width, dy), grid);
    }
    for (final quarter in const [0.25, 0.5, 0.75]) {
      canvas.drawLine(
        Offset(width * quarter, 0),
        Offset(width * quarter, _plotHeight),
        grid,
      );
    }
    final label = TextPainter(
      text: TextSpan(text: _watts(yMax), style: labelStyle),
      textDirection: TextDirection.ltr,
    )..layout();
    // The label sits on the top line: a patch of the card color keeps the
    // line from running through the letters.
    canvas.drawRect(
      Rect.fromLTWH(0, 0, label.width + 6, label.height),
      Paint()..color = haloColor,
    );
    label.paint(canvas, const Offset(3, 0));

    final visible = [
      for (final point in points)
        if (point.t >= t0 - bucketSeconds) point,
    ];

    // Consumption: area and line; sun: line. A hole breaks both.
    final area = Path();
    final homeLine = Path();
    final sunLine = Path();
    LivePoint? previous;
    LivePoint? previousHome;
    LivePoint? previousSun;
    double? runStart;
    void closeRun(double lastX) {
      if (runStart != null) {
        area
          ..lineTo(lastX, base)
          ..lineTo(runStart!, base)
          ..close();
        runStart = null;
      }
    }

    for (final point in visible) {
      final px = x(point.t);
      final broken = previous != null && point.t - previous.t > gap;
      if (broken) {
        if (previousHome != null) {
          closeRun(x(previousHome.t));
        }
        previousHome = null;
        previousSun = null;
      }
      final load = point.loadW;
      if (load != null) {
        final py = y(load);
        if (previousHome == null) {
          homeLine.moveTo(px, py);
          area
            ..moveTo(px, base)
            ..lineTo(px, py);
          runStart = px;
        } else {
          homeLine.lineTo(px, py);
          area.lineTo(px, py);
        }
        previousHome = point;
      } else if (previousHome != null) {
        closeRun(x(previousHome.t));
        previousHome = null;
      }
      final solar = point.solarW;
      if (solar != null) {
        final py = y(solar);
        if (previousSun == null) {
          sunLine.moveTo(px, py);
        } else {
          sunLine.lineTo(px, py);
        }
        previousSun = point;
      } else {
        previousSun = null;
      }
      previous = point;
    }
    if (previousHome != null) {
      closeRun(x(previousHome.t));
    }
    canvas.drawPath(
      area,
      Paint()
        ..color = palette.home.withValues(alpha: 0.2)
        ..style = PaintingStyle.fill,
    );
    canvas.drawPath(
      homeLine,
      Paint()
        ..color = palette.home
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..strokeJoin = StrokeJoin.round,
    );
    if (hasSun) {
      canvas.drawPath(
        sunLine,
        Paint()
          ..color = palette.sun
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2
          ..strokeJoin = StrokeJoin.round,
      );
    }

    // Strip: where the energy came from.
    final stripTop = _plotHeight + _stripGap;
    final strip = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, stripTop, width, _stripHeight),
      const Radius.circular(3),
    );
    canvas.save();
    canvas.clipRRect(strip);
    canvas.drawRRect(strip, Paint()..color = trackColor);
    for (final run in bandRuns(
      visible,
      tEnd: tEnd,
      minutes: minutes,
      bucketSeconds: bucketSeconds,
    )) {
      final rect = Rect.fromLTRB(
        run.start * width,
        stripTop,
        math.max(run.end * width, run.start * width + 1),
        stripTop + _stripHeight,
      );
      if (run.source == PowerSource.noGrid) {
        paintHatchedRect(canvas, rect, palette);
      } else {
        canvas.drawRect(rect, Paint()..color = palette.colorOf(run.source));
      }
    }
    canvas.restore();

    // "Agora" markers.
    final last = visible.isEmpty ? null : visible.last;
    if (showNow && last != null && tEnd - last.t <= gap * 2) {
      void dot(double? value, Color color) {
        if (value == null) {
          return;
        }
        final center = Offset(x(last.t), y(value));
        canvas.drawCircle(
          center,
          8,
          Paint()..color = color.withValues(alpha: 0.25),
        );
        canvas.drawCircle(center, 4.6, Paint()..color = color);
        canvas.drawCircle(
          center,
          4.6,
          Paint()
            ..color = haloColor
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4,
        );
      }

      dot(last.loadW, palette.home);
      if (hasSun) {
        dot(last.solarW, palette.sun);
      }
    }

    // Touched point.
    final cursor = cursorT;
    if (cursor != null) {
      final index = nearestIndex(visible, cursor);
      if (index >= 0) {
        final point = visible[index];
        final px = x(point.t);
        canvas.drawLine(
          Offset(px, 0),
          Offset(px, stripTop + _stripHeight),
          Paint()
            ..color = labelColor
            ..strokeWidth = 1.2,
        );
        void mark(double? value, Color color) {
          if (value == null) {
            return;
          }
          canvas.drawCircle(Offset(px, y(value)), 4, Paint()..color = color);
          canvas.drawCircle(
            Offset(px, y(value)),
            4,
            Paint()
              ..color = haloColor
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.4,
          );
        }

        mark(point.loadW, palette.home);
        if (hasSun) {
          mark(point.solarW, palette.sun);
        }
      }
    }
  }

  @override
  bool shouldRepaint(_ChartPainter old) =>
      !identical(old.points, points) ||
      old.tEnd != tEnd ||
      old.minutes != minutes ||
      old.yMax != yMax ||
      old.palette != palette ||
      old.hasSun != hasSun ||
      old.showNow != showNow ||
      old.cursorT != cursorT ||
      old.gridColor != gridColor ||
      old.labelColor != labelColor;
}
