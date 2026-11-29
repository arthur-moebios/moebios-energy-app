import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../../shared/fit_text.dart';
import '../../../shared/formatters.dart';
import '../../generation/generation_freshness.dart';
import '../history/history_cards.dart';
import '../../live/live_palette.dart';
import 'growatt_report_models.dart';

/// "Geração solar" in Relatórios, for a plant that only generates: the day of
/// sun of the inverter, hour by hour. One number and one sentence for the day
/// ("Em 26/11 as placas geraram 18,6 kWh."), the curve of the panels in the
/// color of the sun with the hours below, and the days before. Whatever is
/// technical is under "Para o instalador", outside this view.
class GenerationDayView extends StatefulWidget {
  const GenerationDayView({
    required this.devices,
    this.freshness = const {},
    this.now,
    super.key,
  });

  final List<GrowattDeviceReport> devices;

  /// The freshness of each device by id (from the overview): tells if the
  /// inverter is silent, so the screen does not look like today's.
  final Map<int, GenerationFreshness> freshness;

  /// Fixed clock for tests.
  final DateTime? now;

  @override
  State<GenerationDayView> createState() => _GenerationDayViewState();
}

/// How many past days are listed.
const int generationVisibleDays = 14;

class _GenerationDayViewState extends State<GenerationDayView> {
  /// The day (yyyy-MM-dd, Brasília) chosen on each device; the last one first.
  final _day = <int?, String>{};

  @override
  Widget build(BuildContext context) => Column(
    key: const ValueKey('generation-day-view'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final device in widget.devices)
        _DeviceDay(
          key: ValueKey('generation-day-${device.id}'),
          device: device,
          freshness: device.id == null ? null : widget.freshness[device.id],
          day: _day[device.id],
          now: widget.now ?? DateTime.now(),
          onDay: (day) => setState(() => _day[device.id] = day),
        ),
    ],
  );
}

/// The Brasília calendar day (yyyy-MM-dd) of an instant.
String brasiliaDayKey(DateTime instant) =>
    DateFormat('yyyy-MM-dd').format(GenerationFreshness.brasilia(instant));

/// "26/11" from a yyyy-MM-dd key.
String dayMonth(String key) => '${key.substring(8, 10)}/${key.substring(5, 7)}';

/// "12:30" in Brasília.
String brasiliaClock(DateTime instant) =>
    DateFormat('HH:mm').format(GenerationFreshness.brasilia(instant));

/// "4,8 kW" or "5 kW".
String kwText(double watts) {
  final kw = watts / 1000;
  final whole = kw == kw.roundToDouble();
  return '${formatValue(kw, decimals: whole ? 0 : 1)} kW';
}

/// The points of a curve by Brasília day, in time order, with no negative
/// power.
Map<String, List<CurvePoint>> curveByDay(List<CurvePoint> curve) {
  final days = <String, List<CurvePoint>>{};
  for (final point in curve) {
    days
        .putIfAbsent(brasiliaDayKey(point.time), () => [])
        .add(CurvePoint(point.time, math.max(0, point.value)));
  }
  for (final list in days.values) {
    list.sort((a, b) => a.time.compareTo(b.time));
  }
  return days;
}

class _DeviceDay extends StatelessWidget {
  const _DeviceDay({
    required this.device,
    required this.freshness,
    required this.day,
    required this.now,
    required this.onDay,
    super.key,
  });

  final GrowattDeviceReport device;
  final GenerationFreshness? freshness;
  final String? day;
  final DateTime now;
  final ValueChanged<String> onDay;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final palette = LivePalette.of(context);
    final source = device.pvCurve.isNotEmpty ? device.pvCurve : device.acCurve;
    final curves = curveByDay(source);
    final days = curves.keys.toList()..sort();
    final label = freshness?.lastReadingLabel;

    final header = Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(device.name, style: theme.textTheme.titleLarge),
    );
    final silent = freshness != null && freshness!.isStale
        ? Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              key: const ValueKey('generation-day-silent'),
              [
                freshness!.headline,
                ?freshness!.detail,
              ].join('. ').replaceAll('..', '.'),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: palette.noGrid,
                fontWeight: FontWeight.w700,
              ),
            ),
          )
        : const SizedBox.shrink();

    if (days.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          silent,
          HistoryStateCard(
            title: 'Ainda não há curva de geração guardada',
            text: label == null
                ? 'Ainda não chegou nenhuma leitura deste inversor.'
                : 'A última leitura chegou em $label.',
          ),
          const SizedBox(height: 16),
        ],
      );
    }

    final chosen = days.contains(day) ? day! : days.last;
    final index = days.indexOf(chosen);
    final points = curves[chosen]!;
    final isToday = chosen == brasiliaDayKey(now);
    final when = isToday ? 'Hoje' : 'Em ${dayMonth(chosen)}';
    final localDay = device.localDays
        .where((row) => brasiliaDayKey(row.date) == chosen)
        .firstOrNull;
    final kwh = localDay?.acKwh;
    final top = points.reduce((a, b) => b.value > a.value ? b : a);
    // From the first sample with power to the last one: on the day of the
    // last reading, to the hour of that reading when the inverter was still
    // generating (the curve is an average of 5 minutes and stops short).
    final generating = points.where((p) => p.value > 0).toList();
    final first = generating.isEmpty ? points.first : generating.first;
    var lastTime = (generating.isEmpty ? points.last : generating.last).time;
    final captured = DateTime.tryParse(
      device.latestEnergy['captured_at']?.toString() ?? '',
    );
    if (captured != null &&
        brasiliaDayKey(captured) == chosen &&
        !captured.isBefore(lastTime) &&
        (parseNumber(device.latestEnergy['ac_power_w']) ?? 0) > 0) {
      lastTime = captured;
    }
    final last = CurvePoint(lastTime, 0);
    // A day with the curve all at zero (or only samples of 0 W) had no
    // generation: no peak, no hours to say.
    final noPower = generating.isEmpty;
    final lead = noPower
        ? 'Ainda sem geração neste dia.'
        : kwh != null
        ? '$when as placas geraram ${formatValue(kwh, decimals: 1)} kWh.'
        : '$when o pico das placas foi de ${kwText(top.value)}.';
    final range =
        'Geraram das ${brasiliaClock(first.time)} às '
        '${brasiliaClock(last.time)}, com pico de ${kwText(top.value)} às '
        '${brasiliaClock(top.time)}.';
    final bigText = kwh != null
        ? formatValue(kwh, decimals: 1)
        : formatValue(top.value / 1000, decimals: 1);
    final bigUnit = kwh != null ? 'kWh' : 'kW';
    final group1 = curveByDay(device.pv1Curve)[chosen] ?? const <CurvePoint>[];
    final group2 = curveByDay(device.pv2Curve)[chosen] ?? const <CurvePoint>[];
    final sunInk = Color.alphaBlend(
      Colors.black.withValues(alpha: 0.28),
      palette.sun,
    );

    final dayRows = <(String, double)>[
      for (final row in device.localDays)
        if (row.acKwh != null) (brasiliaDayKey(row.date), row.acKwh!),
    ]..sort((a, b) => b.$1.compareTo(a.$1));
    final shownRows = dayRows.take(generationVisibleDays).toList();
    final longest = shownRows.fold<double>(
      1,
      (most, row) => math.max(most, row.$2),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        silent,
        _DayNav(
          label: '${dayMonth(chosen)}${isToday ? ' · hoje' : ''}',
          onPrevious: index > 0 ? () => onDay(days[index - 1]) : null,
          onNext: index < days.length - 1 ? () => onDay(days[index + 1]) : null,
          single: days.length == 1,
        ),
        const SizedBox(height: 10),
        Semantics(
          container: true,
          label: noPower ? lead : '$lead $range',
          child: ExcludeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // The number and its unit stay together and on one line, as
                // big as the screen allows.
                if (!noPower)
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          bigText,
                          key: const ValueKey('generation-day-big'),
                          style: theme.textTheme.displaySmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: sunInk,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          bigUnit,
                          style: theme.textTheme.titleLarge?.copyWith(
                            color: sunInk,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 4),
                Text(
                  lead,
                  key: const ValueKey('generation-day-lead'),
                  style: theme.textTheme.titleMedium,
                ),
                if (!noPower) ...[
                  const SizedBox(height: 2),
                  Text(
                    range,
                    key: const ValueKey('generation-day-range'),
                    style: theme.textTheme.bodyMedium?.copyWith(color: muted),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        GenerationCurveChart(
          key: const ValueKey('generation-day-chart'),
          series: [GenerationSeries(points, palette.sun)],
          day: chosen,
          height: 200,
          area: true,
          peak: !noPower,
          semantics: noPower
              ? 'Sem geração das placas em ${dayMonth(chosen)}.'
              : 'Potência das placas em ${dayMonth(chosen)}, das '
                    '${brasiliaClock(first.time)} às ${brasiliaClock(last.time)}, '
                    'com pico de ${kwText(top.value)}.',
        ),
        if (group1.isNotEmpty || group2.isNotEmpty)
          Theme(
            data: theme.copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              key: ValueKey('generation-groups-${device.id}'),
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(bottom: 8),
              title: Text(
                'Ver por grupo de placas',
                style: theme.textTheme.titleSmall,
              ),
              children: [
                GenerationCurveChart(
                  series: [
                    if (group1.isNotEmpty)
                      GenerationSeries(group1, palette.sun),
                    if (group2.isNotEmpty) GenerationSeries(group2, sunInk),
                  ],
                  day: chosen,
                  height: 150,
                  area: false,
                  peak: false,
                  semantics: 'Potência de cada grupo de placas',
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 16,
                  runSpacing: 4,
                  children: [
                    if (group1.isNotEmpty)
                      _Legend(color: palette.sun, text: 'Grupo de placas 1'),
                    if (group2.isNotEmpty)
                      _Legend(color: sunInk, text: 'Grupo de placas 2'),
                  ],
                ),
              ],
            ),
          ),
        if (shownRows.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(
            'Energia gerada por dia',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          for (final row in shownRows)
            _DayBar(
              key: ValueKey('generation-bar-${row.$1}'),
              day: row.$1,
              kwh: row.$2,
              fraction: row.$2 / longest,
              chosen: row.$1 == chosen,
              color: palette.sun,
            ),
          const SizedBox(height: 6),
          Text(
            'Só os dias em que o inversor mandou leitura aparecem. A barra '
            'mostra a energia que o inversor entregou no dia.',
            style: theme.textTheme.bodySmall?.copyWith(color: muted),
          ),
        ],
        const SizedBox(height: 16),
      ],
    );
  }
}

class _DayNav extends StatelessWidget {
  const _DayNav({
    required this.label,
    required this.onPrevious,
    required this.onNext,
    required this.single,
  });

  final String label;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final bool single;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      if (!single)
        IconButton(
          key: const ValueKey('generation-day-previous'),
          tooltip: 'Dia anterior',
          onPressed: onPrevious,
          icon: const Icon(Icons.chevron_left_rounded),
        ),
      Text(
        label,
        key: const ValueKey('generation-day-label'),
        style: Theme.of(context).textTheme.titleMedium,
      ),
      if (!single)
        IconButton(
          key: const ValueKey('generation-day-next'),
          tooltip: 'Próximo dia',
          onPressed: onNext,
          icon: const Icon(Icons.chevron_right_rounded),
        ),
    ],
  );
}

class _Legend extends StatelessWidget {
  const _Legend({required this.color, required this.text});

  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: 6),
      Text(text, style: Theme.of(context).textTheme.bodySmall),
    ],
  );
}

class _DayBar extends StatelessWidget {
  const _DayBar({
    required this.day,
    required this.kwh,
    required this.fraction,
    required this.chosen,
    required this.color,
    super.key,
  });

  final String day;
  final double kwh;
  final double fraction;
  final bool chosen;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final track = theme.colorScheme.onSurface.withValues(
      alpha: theme.brightness == Brightness.dark ? 0.14 : 0.09,
    );
    return Semantics(
      container: true,
      label: '${dayMonth(day)}: ${formatValue(kwh, decimals: 1)} kWh',
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              SizedBox(
                width: 52,
                child: FitText(
                  dayMonth(day),
                  textAlign: TextAlign.start,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: chosen ? FontWeight.w800 : FontWeight.w500,
                  ),
                ),
              ),
              Expanded(
                child: SizedBox(
                  height: 10,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: Stack(
                      children: [
                        Positioned.fill(child: ColoredBox(color: track)),
                        Positioned.fill(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: FractionallySizedBox(
                              widthFactor: fraction.clamp(0.02, 1.0).toDouble(),
                              heightFactor: 1,
                              child: ColoredBox(
                                color: chosen
                                    ? color
                                    : color.withValues(alpha: 0.55),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 84,
                child: FitText(
                  '${formatValue(kwh, decimals: 1)} kWh',
                  textAlign: TextAlign.end,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One line of the curve chart.
class GenerationSeries {
  const GenerationSeries(this.points, this.color);

  final List<CurvePoint> points;
  final Color color;
}

/// The curve of the panels over a day: area under the line, scale in kW on
/// the left and the hours (06h to 18h) below; the peak is marked.
class GenerationCurveChart extends StatelessWidget {
  const GenerationCurveChart({
    required this.series,
    required this.day,
    required this.height,
    required this.area,
    required this.peak,
    required this.semantics,
    super.key,
  });

  final List<GenerationSeries> series;

  /// yyyy-MM-dd (Brasília) of the day drawn.
  final String day;
  final double height;
  final bool area;
  final bool peak;
  final String semantics;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      image: true,
      label: semantics,
      child: ExcludeSemantics(
        child: SizedBox(
          height: height,
          width: double.infinity,
          child: CustomPaint(
            painter: _CurvePainter(
              series: series,
              day: day,
              area: area,
              peak: peak,
              axis: theme.colorScheme.onSurfaceVariant,
              grid: theme.colorScheme.onSurface.withValues(alpha: 0.12),
              ink: theme.colorScheme.onSurface,
              surface: theme.colorScheme.surface,
              fontFamily: theme.textTheme.bodySmall?.fontFamily,
            ),
          ),
        ),
      ),
    );
  }
}

const List<double> _niceMaxima = [
  500.0,
  1000,
  2000,
  3000,
  4000,
  5000,
  6000,
  8000,
  10000,
  12000,
  15000,
  20000,
  30000,
];

double niceMaximum(double peak) {
  for (final value in _niceMaxima) {
    if (value >= peak * 1.04) {
      return value;
    }
  }
  return ((peak * 1.04 / 5000).ceil() * 5000).toDouble();
}

class _CurvePainter extends CustomPainter {
  _CurvePainter({
    required this.series,
    required this.day,
    required this.area,
    required this.peak,
    required this.axis,
    required this.grid,
    required this.ink,
    required this.surface,
    this.fontFamily,
  });

  final String? fontFamily;
  final List<GenerationSeries> series;
  final String day;
  final bool area;
  final bool peak;
  final Color axis;
  final Color grid;
  final Color ink;
  final Color surface;

  TextPainter _text(
    String text,
    Color color, {
    double size = 10.5,
    FontWeight weight = FontWeight.w500,
  }) => TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        color: color,
        fontSize: size,
        fontWeight: weight,
        fontFamily: fontFamily,
      ),
    ),
    textDirection: TextDirection.ltr,
    textScaler: TextScaler.noScaling,
  )..layout();

  @override
  void paint(Canvas canvas, Size size) {
    const left = 44.0, right = 10.0, top = 22.0, bottom = 24.0;
    final all = [for (final line in series) ...line.points];
    if (all.isEmpty) {
      return;
    }
    final year = int.parse(day.substring(0, 4));
    final month = int.parse(day.substring(5, 7));
    final date = int.parse(day.substring(8, 10));
    // Brasília midnight as an instant (UTC-3).
    final midnight = DateTime.utc(year, month, date, 3).millisecondsSinceEpoch;
    const hour = 3600 * 1000;
    final times = all.map((p) => p.time.millisecondsSinceEpoch);
    final tMin = math.min(times.reduce(math.min), midnight + 6 * hour);
    final tMax = math.max(times.reduce(math.max), midnight + 18 * hour);
    final highest = all.map((p) => p.value).reduce(math.max);
    final yMax = niceMaximum(math.max(highest, 1));
    double x(int t) =>
        left + (t - tMin) / (tMax - tMin) * (size.width - left - right);
    double y(double w) => top + (1 - w / yMax) * (size.height - top - bottom);

    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (final fraction in [0.0, 0.5, 1.0]) {
      final w = yMax * fraction;
      canvas.drawLine(
        Offset(left, y(w)),
        Offset(size.width - right, y(w)),
        gridPaint,
      );
      final label = _text(fraction == 0 ? '0' : kwText(w), axis);
      label.paint(
        canvas,
        Offset(left - 6 - label.width, y(w) - label.height / 2),
      );
    }
    for (final h in [6, 9, 12, 15, 18]) {
      final t = midnight + h * hour;
      if (t < tMin - 1 || t > tMax + 1) {
        continue;
      }
      final label = _text('${h.toString().padLeft(2, '0')}h', axis);
      canvas.drawLine(Offset(x(t), y(0)), Offset(x(t), y(0) + 4), gridPaint);
      label.paint(
        canvas,
        Offset(x(t) - label.width / 2, size.height - label.height - 2),
      );
    }
    for (final line in series) {
      final points = line.points;
      final path = Path();
      for (var i = 0; i < points.length; i++) {
        final p = points[i];
        final dx = x(p.time.millisecondsSinceEpoch);
        final dy = y(p.value);
        i == 0 ? path.moveTo(dx, dy) : path.lineTo(dx, dy);
      }
      if (area) {
        final fill = Path.from(path)
          ..lineTo(x(points.last.time.millisecondsSinceEpoch), y(0))
          ..lineTo(x(points.first.time.millisecondsSinceEpoch), y(0))
          ..close();
        canvas.drawPath(
          fill,
          Paint()..color = line.color.withValues(alpha: 0.26),
        );
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = line.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = area ? 2.2 : 1.8
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round,
      );
    }
    if (peak) {
      final top0 = series.first.points.reduce(
        (a, b) => b.value > a.value ? b : a,
      );
      final px = x(top0.time.millisecondsSinceEpoch);
      final py = y(top0.value);
      canvas.drawCircle(Offset(px, py), 3.6, Paint()..color = surface);
      canvas.drawCircle(
        Offset(px, py),
        3.6,
        Paint()
          ..color = series.first.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
      final label = _text(
        '${kwText(top0.value)} às ${brasiliaClock(top0.time)}',
        ink,
        weight: FontWeight.w700,
      );
      var dx = px - label.width / 2;
      dx = dx.clamp(left, size.width - right - label.width).toDouble();
      label.paint(canvas, Offset(dx, math.max(0, py - 8 - label.height)));
    }
  }

  @override
  bool shouldRepaint(covariant _CurvePainter old) =>
      old.series != series ||
      old.day != day ||
      old.area != area ||
      old.peak != peak ||
      old.axis != axis ||
      old.grid != grid;
}
