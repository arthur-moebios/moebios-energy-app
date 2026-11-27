import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'day_style.dart';
import 'day_timeline_charts.dart';
import 'day_timeline_models.dart';

/// Number with a smaller unit after it: "9 h 38 min" -> big "9", small "h"...
List<InlineSpan> _bigAndUnits(String text, TextStyle big, TextStyle unit) {
  final matches = RegExp(r'(\d[\d.,]*)|([^\d\s]+)').allMatches(text).toList();
  final spans = <InlineSpan>[];
  for (var i = 0; i < matches.length; i++) {
    final digits = matches[i].group(1);
    if (digits != null) {
      spans.add(TextSpan(text: digits, style: big));
    } else {
      final last = i == matches.length - 1;
      spans.add(
        TextSpan(
          text: ' ${matches[i].group(2)}${last ? '' : ' '}',
          style: unit,
        ),
      );
    }
  }
  return spans;
}

Color _inkOn(BuildContext context) => Theme.of(context).colorScheme.onSurface;

/// Sentence that tells what a given 5-minute bucket held (also used by the
/// screen reader).
String dayInstantSentence(DayTimeline timeline, DaySeries s, int i) {
  final clock = clockText(s.t[i], timeline.offsetMinutes);
  final now = timeline.nowEpoch;
  if (now != null && s.t[i] > now) {
    return '$clock: esse horário ainda não chegou.';
  }
  if (!s.known(i)) {
    return '$clock: sem leitura neste horário.';
  }
  final parts = <String>[];
  if (s.loadW[i] != null) {
    parts.add('consumo de ${wattsText(s.loadW[i])}');
  }
  if (s.solarW[i] != null && s.solarW[i]! > 5) {
    parts.add('sol gerando ${wattsText(s.solarW[i])}');
  }
  if (s.soc[i] != null) {
    parts.add('bateria em ${percentText(s.soc[i]!)}');
  }
  if (s.mode[i] != null) {
    parts.add(s.mode[i] == 'battery' ? 'casa na bateria' : 'casa na rede');
  }
  if (s.grid[i] != null) {
    parts.add(s.grid[i]! >= 0.5 ? 'rede presente' : 'rede ausente');
  }
  return '$clock: ${parts.join(', ')}.';
}

/// Which bucket to show before the user touches the plot: the latest reading
/// of the running day, or nothing for a finished day.
({int index, String tag})? defaultInstant(DayTimeline timeline, DaySeries s) {
  final now = timeline.nowEpoch;
  if (now == null || s.length == 0) {
    return null;
  }
  final nowIndex = ((now - timeline.startsEpoch) / timeline.bucketSeconds)
      .floor()
      .clamp(0, s.length - 1);
  var index = nowIndex;
  while (index > 0 && !s.known(index)) {
    index--;
  }
  return (index: index, tag: index == nowIndex ? 'agora' : 'última leitura');
}

class DayStatsGrid extends StatelessWidget {
  const DayStatsGrid({required this.inverter, super.key});

  final DayInverter inverter;

  @override
  Widget build(BuildContext context) {
    final palette = ReportPalette.of(context);
    final totals = inverter.totals;
    if (totals == null) {
      return const SizedBox.shrink();
    }
    final peak = totals.peakLoadW == null
        ? 'Gasto total do dia'
        : 'Pico de ${wattsText(totals.peakLoadW)}'
              '${totals.peakLoadAt == null ? '' : ' às ${totals.peakLoadAt}'}';
    final batteryHint = totals.minutesOnBattery > 0
        ? ((totals.batteryDischargedKwh ?? 0) > 0.01
              ? '${kwhText(totals.batteryDischargedKwh)} saíram da bateria'
              : 'A casa usou a bateria')
        : 'A casa não usou a bateria';
    final cards = [
      _StatCard(
        dot: palette.home,
        label: 'Consumo da casa',
        value: totals.consumptionKwh == null
            ? '—'
            : '${kwhNumber(totals.consumptionKwh!)} kWh',
        hint: peak,
      ),
      _StatCard(
        dot: palette.battery,
        label: 'Na bateria',
        value: durationText(totals.minutesOnBattery),
        hint: batteryHint,
        tint: totals.minutesOnBattery > 0 ? palette.battery : null,
      ),
      _StatCard(
        dot: palette.grid,
        label: 'Na rede',
        value: durationText(totals.minutesOnGrid),
        hint: 'A rede alimentou a casa',
        tint: palette.grid,
      ),
      _StatCard(
        dot: palette.sun,
        label: 'Sol',
        value: totals.generatedSun
            ? '${kwhNumber(totals.solarKwh!)} kWh'
            : 'sem geração',
        hint: totals.generatedSun
            ? 'Gerando por ${durationText(totals.minutesWithSolar)}'
            : 'Nenhuma geração registrada neste dia',
        tint: totals.generatedSun ? palette.sun : null,
        textual: !totals.generatedSun,
      ),
    ];
    return Column(
      children: [
        for (var row = 0; row < cards.length; row += 2) ...[
          if (row > 0) const SizedBox(height: 10),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: cards[row]),
                const SizedBox(width: 10),
                Expanded(child: cards[row + 1]),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.dot,
    required this.label,
    required this.value,
    required this.hint,
    this.tint,
    this.textual = false,
  });

  final Color dot;
  final String label;
  final String value;
  final String hint;
  final Color? tint;
  final bool textual;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final big = TextStyle(
      fontSize: 27,
      height: 1.1,
      fontWeight: FontWeight.w600,
      letterSpacing: -0.8,
      color: scheme.onSurface,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final unit = TextStyle(
      fontSize: 13.5,
      fontWeight: FontWeight.w400,
      color: scheme.onSurfaceVariant,
    );
    return Semantics(
      container: true,
      label: '$label: $value. $hint',
      child: ExcludeSemantics(
        child: Container(
          padding: const EdgeInsets.fromLTRB(13, 14, 12, 13),
          decoration: BoxDecoration(
            color: tint == null
                ? scheme.surface
                : tint!.withValues(alpha: dark ? 0.16 : 0.1),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: tint == null
                  ? scheme.outlineVariant
                  : tint!.withValues(alpha: 0.4),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: dot,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      label,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (textual)
                Text(
                  value,
                  style: big.copyWith(fontSize: 20, letterSpacing: -0.3),
                )
              else
                Text.rich(TextSpan(children: _bigAndUnits(value, big, unit))),
              const SizedBox(height: 8),
              Text(
                hint,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "A rede faltou por 9 h 38 min" with the stretches listed by the server.
class DayGridAlert extends StatelessWidget {
  const DayGridAlert({required this.inverter, super.key});

  final DayInverter inverter;

  /// A blip of a minute or two with nothing listed is not worth an alarm.
  static bool shows(DayInverter inverter) {
    final absent = inverter.totals?.minutesGridAbsent ?? 0;
    return absent > 0 && (inverter.outages.isNotEmpty || absent >= 5);
  }

  @override
  Widget build(BuildContext context) {
    final totals = inverter.totals;
    if (totals == null || !shows(inverter)) {
      return const SizedBox.shrink();
    }
    final palette = ReportPalette.of(context);
    final listed = inverter.outages.fold<int>(0, (sum, o) => sum + o.minutes);
    final labels = inverter.outages.map((o) => o.label).join(' · ');
    final brief = totals.minutesGridAbsent - listed >= 5
        ? (labels.isEmpty
              ? 'Foram quedas rápidas, de poucos minutos.'
              : 'Houve também quedas rápidas, de poucos minutos.')
        : '';
    final detail = [
      if (labels.isNotEmpty) 'Faltou de $labels.',
      if (brief.isNotEmpty) brief,
    ].join(' ');
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: palette.absent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: palette.absent.withValues(alpha: 0.4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.warning_amber_rounded, color: palette.absentInk, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Rede faltou por ${durationText(totals.minutesGridAbsent)}',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: palette.absentInk,
                  ),
                ),
                if (detail.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    detail,
                    style: Theme.of(context).textTheme.bodyMedium
                        ?.copyWith(color: _inkOn(context)),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String dayBatteryNote(DayInverter inverter, {required bool running}) {
  final totals = inverter.totals;
  if (totals == null) {
    return '';
  }
  final parts = <String>[];
  if (totals.socStart != null) {
    parts.add('começou em ${percentText(totals.socStart!)}');
  }
  if (totals.socMin != null &&
      totals.socMinAt != null &&
      (totals.socStart == null || totals.socMin! < totals.socStart!)) {
    parts.add('chegou a ${percentText(totals.socMin!)} às ${totals.socMinAt}');
  }
  if (totals.socEnd != null) {
    parts.add(
      running
          ? 'agora está em ${percentText(totals.socEnd!)}'
          : 'terminou o dia em ${percentText(totals.socEnd!)}',
    );
  }
  return parts.isEmpty ? '' : 'Bateria: ${parts.join(', ')}.';
}

/// Block title + one-line explanation, shared by the cards below.
class DayCardTitle extends StatelessWidget {
  const DayCardTitle({required this.title, this.note, super.key});

  final String title;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: theme.textTheme.titleMedium),
        if (note != null) ...[
          const SizedBox(height: 3),
          Text(
            note!,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({required this.color, required this.label, this.line});

  final Color color;
  final String label;
  final bool? line;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 12,
        height: line == true ? 3 : 12,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(line == true ? 2 : 4),
        ),
      ),
      const SizedBox(width: 6),
      Text(
        label,
        style: Theme.of(context).textTheme.bodySmall
            ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
    ],
  );
}

/// The three 24 h strips: who fed the house, grid present or not, and sun.
class DayTracksCard extends StatelessWidget {
  const DayTracksCard({
    required this.timeline,
    required this.inverter,
    required this.cursor,
    required this.onCursor,
    super.key,
  });

  final DayTimeline timeline;
  final DayInverter inverter;
  final int? cursor;
  final ValueChanged<int> onCursor;

  String _semantics() {
    final modeText = inverter.segments.isEmpty
        ? 'sem leituras'
        : inverter.segments
              .map((s) => '${s.onBattery ? 'bateria' : 'rede'} ${s.label}')
              .join('; ');
    final gridText = inverter.outages.isEmpty
        ? 'sem falta de rede'
        : 'faltou ${inverter.outages.map((o) => o.label).join('; ')}';
    final sunText = inverter.series?.hasSun == true
        ? 'houve geração solar'
        : 'sem geração solar';
    return 'Quem alimentou a casa ao longo do dia: $modeText. '
        'Rede elétrica: $gridText. Sol: $sunText.';
  }

  @override
  Widget build(BuildContext context) {
    final series = inverter.series!;
    final palette = ReportPalette.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final empty = dark
        ? scheme.surfaceContainerHighest.withValues(alpha: 0.5)
        : const Color(0xFFF1F4EE);
    final border = scheme.outlineVariant;
    Widget track(
      DayTrackKind kind,
      String label, {
      String? small,
      String? none,
    }) {
      final blank = switch (kind) {
        DayTrackKind.mode => !series.hasMode,
        DayTrackKind.grid => !series.hasGrid,
        DayTrackKind.sun => !series.hasSun,
      };
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 5),
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: label,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  if (small != null)
                    TextSpan(
                      text: '  $small',
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    ),
                ],
              ),
              style: theme.textTheme.bodySmall?.copyWith(fontSize: 12.5),
            ),
          ),
          SizedBox(
            height: 28,
            width: double.infinity,
            child: blank
                ? DecoratedBox(
                    decoration: BoxDecoration(
                      color: empty,
                      border: Border.all(color: border),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          none ?? 'sem leituras',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                  )
                : CustomPaint(
                    painter: DayTrackPainter(
                      kind: kind,
                      series: series,
                      palette: palette,
                      emptyColor: empty,
                      borderColor: border,
                      dark: dark,
                      textStyle: theme.textTheme.bodySmall ?? const TextStyle(),
                    ),
                  ),
          ),
        ],
      );
    }

    final nowFraction = timeline.nowFraction;
    final cursorFraction = cursor == null
        ? null
        : (cursor! + 0.5) / series.length;
    return ReportCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const DayCardTitle(
            title: 'Quem alimentou a casa',
            note:
                'Do começo ao fim do dia, da esquerda para a direita. '
                'Toque ou arraste para ver cada momento.',
          ),
          Semantics(
            container: true,
            label: _semantics(),
            child: ExcludeSemantics(
              child: DayPlot(
                count: series.length,
                onIndex: onCursor,
                child: Stack(
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        track(DayTrackKind.mode, 'Casa alimentada por'),
                        track(
                          DayTrackKind.grid,
                          'Rede elétrica',
                          none: 'sem leitura da rede',
                        ),
                        track(
                          DayTrackKind.sun,
                          'Sol',
                          small: '· mais forte = mais sol',
                          none: 'sem geração neste dia',
                        ),
                      ],
                    ),
                    Positioned.fill(
                      child: IgnorePointer(
                        child: CustomPaint(
                          painter: DayMarkerPainter(
                            color: scheme.onSurface,
                            cursor: cursorFraction,
                            now: nowFraction,
                            top: 26,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 4),
          _Axis(now: nowFraction),
          Wrap(
            spacing: 14,
            runSpacing: 6,
            children: [
              _LegendItem(color: palette.battery, label: 'Bateria'),
              _LegendItem(color: palette.grid, label: 'Rede'),
              _LegendItem(color: palette.absent, label: 'Rede ausente'),
              _LegendItem(color: palette.sun, label: 'Sol'),
              _LegendItem(color: scheme.outlineVariant, label: 'Sem leitura'),
            ],
          ),
        ],
      ),
    );
  }
}

class _Axis extends StatelessWidget {
  const _Axis({required this.now});

  final double? now;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: SizedBox(
        height: now == null ? 20 : 38,
        width: double.infinity,
        child: CustomPaint(
          painter: DayAxisPainter(
            textStyle:
                Theme.of(context).textTheme.bodySmall ?? const TextStyle(),
            textColor: scheme.onSurfaceVariant,
            pillColor: scheme.onSurface,
            pillTextColor: scheme.surface,
            now: now,
          ),
        ),
      ),
    );
  }
}

/// Consumption, sun and battery along the day, with the chosen moment below.
class DayCurveCard extends StatelessWidget {
  const DayCurveCard({
    required this.timeline,
    required this.inverter,
    required this.cursor,
    required this.onCursor,
    super.key,
  });

  final DayTimeline timeline;
  final DayInverter inverter;
  final int? cursor;
  final ValueChanged<int> onCursor;

  @override
  Widget build(BuildContext context) {
    final series = inverter.series!;
    final palette = ReportPalette.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final maxWatts = niceMaxWatts(series.peakWatts);
    final totals = inverter.totals;
    final shown = cursor ?? defaultInstant(timeline, series)?.index;
    final description = StringBuffer('Curva do dia: ');
    if (totals?.peakLoadW != null) {
      description.write(
        'o consumo da casa chegou a ${wattsText(totals!.peakLoadW)}'
        '${totals.peakLoadAt == null ? '' : ' às ${totals.peakLoadAt}'}. ',
      );
    }
    if (series.hasSoc && totals != null) {
      final soc = dayBatteryNote(inverter, running: timeline.isRunning);
      description.write('$soc ');
    }
    description.write(
      series.hasSun ? 'O sol gerou durante o dia.' : 'Sem geração solar.',
    );
    return ReportCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const DayCardTitle(
            title: 'Consumo, sol e bateria',
            note:
                'Quanto a casa gastou a cada momento, quanto o sol gerou '
                'e quanto a bateria tinha.',
          ),
          const SizedBox(height: 10),
          Semantics(
            container: true,
            label: description.toString().trim(),
            value: shown == null
                ? 'Nenhum horário escolhido'
                : dayInstantSentence(timeline, series, shown),
            increasedValue: 'Horário seguinte',
            decreasedValue: 'Horário anterior',
            onIncrease: () => onCursor(
              math.min(series.length - 1, (cursor ?? series.length ~/ 2) + 1),
            ),
            onDecrease: () =>
                onCursor(math.max(0, (cursor ?? series.length ~/ 2) - 1)),
            child: ExcludeSemantics(
              child: SizedBox(
                height: 200,
                width: double.infinity,
                child: DayPlot(
                  count: series.length,
                  onIndex: onCursor,
                  child: CustomPaint(
                    painter: DayCurvePainter(
                      series: series,
                      palette: palette,
                      maxWatts: maxWatts,
                      gridColor: scheme.outlineVariant,
                      labelColor: scheme.onSurfaceVariant,
                      labelBackground: scheme.surface.withValues(alpha: 0.82),
                      textStyle: theme.textTheme.bodySmall ?? const TextStyle(),
                      cursor: cursor,
                      now: timeline.nowFraction,
                      nowColor: scheme.onSurface,
                      dotRing: scheme.surface,
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 4),
          const _Axis(now: null),
          Wrap(
            spacing: 14,
            runSpacing: 6,
            children: [
              _LegendItem(color: palette.home, label: 'Consumo da casa'),
              if (series.hasSun) _LegendItem(color: palette.sun, label: 'Sol'),
              if (series.hasSoc)
                _LegendItem(
                  color: palette.battery,
                  label: 'Bateria (%), eixo à direita',
                  line: true,
                ),
            ],
          ),
          const SizedBox(height: 12),
          DayInstantBox(timeline: timeline, series: series, index: cursor),
        ],
      ),
    );
  }
}

/// What the chosen moment held: time, consumption, sun, battery, who fed the
/// house and whether the grid was there.
class DayInstantBox extends StatelessWidget {
  const DayInstantBox({
    required this.timeline,
    required this.series,
    required this.index,
    super.key,
  });

  final DayTimeline timeline;
  final DaySeries series;
  final int? index;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final palette = ReportPalette.of(context);
    final dark = theme.brightness == Brightness.dark;
    final fallback = index == null ? defaultInstant(timeline, series) : null;
    final i = index ?? fallback?.index;
    final tag = fallback?.tag;
    Widget content;
    if (i == null) {
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Veja cada momento do dia', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          const ReportChip(text: 'Toque ou arraste sobre o gráfico.'),
        ],
      );
    } else {
      final clock = clockText(series.t[i], timeline.offsetMinutes);
      final title = Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(
            clock,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.4,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          if (tag != null) ...[
            const SizedBox(width: 8),
            Text(
              tag,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      );
      final now = timeline.nowEpoch;
      final chips = <Widget>[];
      if (now != null && series.t[i] > now) {
        chips.add(const ReportChip(text: 'Esse horário ainda não chegou'));
      } else if (!series.known(i)) {
        chips.add(const ReportChip(text: 'Sem leitura neste horário'));
      } else {
        chips.add(
          ReportChip(text: 'Consumo', value: wattsText(series.loadW[i])),
        );
        if (series.hasSun) {
          chips.add(
            ReportChip(
              text: 'Sol',
              value: series.solarW[i] == null
                  ? '—'
                  : wattsText(series.solarW[i]),
              color: palette.sun,
              ink: palette.sunInk,
            ),
          );
        }
        chips.add(
          series.soc[i] == null
              ? const ReportChip(text: 'Bateria sem leitura')
              : ReportChip(
                  text: 'Bateria',
                  value: percentText(series.soc[i]!),
                  color: palette.battery,
                  ink: palette.batteryInk,
                ),
        );
        final flow = series.batteryW[i];
        if (flow != null && flow.abs() >= 50) {
          final discharging = flow > 0;
          chips.add(
            ReportChip(
              text: discharging
                  ? 'Bateria descarregando'
                  : 'Bateria carregando',
              value: wattsText(flow.abs()),
              color: discharging ? palette.battery : palette.charging,
              ink: discharging ? palette.batteryInk : palette.gridInk,
            ),
          );
        }
        if (series.mode[i] != null) {
          final battery = series.mode[i] == 'battery';
          chips.add(
            ReportChip(
              text: battery ? 'Casa na bateria' : 'Casa na rede',
              color: battery ? palette.battery : palette.grid,
              ink: battery ? palette.batteryInk : palette.gridInk,
            ),
          );
        }
        if (series.grid[i] != null) {
          final present = series.grid[i]! >= 0.5;
          chips.add(
            ReportChip(
              text: present ? 'Rede presente' : 'Rede ausente',
              color: present ? palette.grid : palette.absent,
              ink: present ? palette.gridInk : palette.absentInk,
            ),
          );
        }
      }
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          title,
          const SizedBox(height: 9),
          Wrap(spacing: 8, runSpacing: 6, children: chips),
        ],
      );
    }
    return Container(
      key: const ValueKey('day-instant'),
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(
          alpha: dark ? 0.4 : 0.55,
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: content,
    );
  }
}

/// "De onde veio a energia": the house consumption split by who fed it.
class DayOriginCard extends StatelessWidget {
  const DayOriginCard({required this.inverter, super.key});

  final DayInverter inverter;

  @override
  Widget build(BuildContext context) {
    final totals = inverter.totals;
    final palette = ReportPalette.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final parts = <_OriginPart>[
      _OriginPart(
        'Rede',
        inverter.kwhFrom('grid'),
        palette.grid,
        palette.gridInk,
      ),
      _OriginPart(
        'Bateria',
        inverter.kwhFrom('battery'),
        palette.battery,
        palette.batteryInk,
      ),
      if ((inverter.omittedKwh ?? 0) > 0)
        _OriginPart(
          'Trechos curtos',
          inverter.omittedKwh!,
          scheme.outline,
          scheme.onSurfaceVariant,
        ),
    ].where((part) => part.kwh > 0.004).toList();
    final listed = parts.fold<double>(0, (sum, part) => sum + part.kwh);
    final total = math.max(totals?.consumptionKwh ?? listed, listed);
    final sunKwh = totals?.generatedSun == true ? totals!.solarKwh! : 0.0;
    if (listed <= 0 && sunKwh <= 0) {
      return const SizedBox.shrink();
    }
    final percents = _percents(parts, total);
    final summary = [
      for (var i = 0; i < parts.length; i++)
        '${parts[i].label} ${kwhText(parts[i].kwh)}, ${percents[i]}%',
      if (sunKwh > 0) 'O sol gerou ${kwhText(sunKwh)}',
    ].join('; ');
    return ReportCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const DayCardTitle(
            title: 'De onde veio a energia',
            note: 'Do que a casa gastou no dia, quanto veio da rede e quanto da bateria.',
          ),
          const SizedBox(height: 14),
          if (listed > 0)
            Semantics(
              container: true,
              label: 'De onde veio a energia: $summary.',
              child: ExcludeSemantics(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(9),
                      child: SizedBox(
                        height: 22,
                        child: Row(
                          children: [
                            for (final part in parts)
                              Expanded(
                                flex: math.max(
                                  1,
                                  (part.kwh / listed * 1000).round(),
                                ),
                                child: ColoredBox(
                                  color: part.color,
                                  child: const SizedBox.expand(),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    for (var i = 0; i < parts.length; i++)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          children: [
                            Container(
                              width: 12,
                              height: 12,
                              decoration: BoxDecoration(
                                color: parts[i].color,
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                parts[i].label,
                                style: theme.textTheme.bodyMedium,
                              ),
                            ),
                            Text(
                              kwhText(parts[i].kwh),
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            SizedBox(
                              width: 52,
                              child: Text(
                                '${percents[i]}%',
                                textAlign: TextAlign.right,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          if (sunKwh > 0) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Icon(Icons.wb_sunny_rounded, size: 18, color: palette.sun),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'O sol gerou ${kwhText(sunKwh)} neste dia.',
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  /// Whole percents that add up to 100.
  static List<int> _percents(List<_OriginPart> parts, double total) {
    if (parts.isEmpty || total <= 0) {
      return const [];
    }
    final out = [for (final part in parts) (part.kwh / total * 100).round()];
    final diff = 100 - out.fold<int>(0, (a, b) => a + b);
    if (diff != 0 &&
        parts.fold<double>(0, (a, p) => a + p.kwh) / total > 0.97) {
      var biggest = 0;
      for (var i = 1; i < out.length; i++) {
        if (out[i] > out[biggest]) {
          biggest = i;
        }
      }
      out[biggest] += diff;
    }
    return out;
  }
}

class _OriginPart {
  const _OriginPart(this.label, this.kwh, this.color, this.ink);

  final String label;
  final double kwh;
  final Color color;
  final Color ink;
}

/// "O que aconteceu": one line per stretch on the battery or on the grid.
class DaySegmentsCard extends StatelessWidget {
  const DaySegmentsCard({required this.inverter, super.key});

  final DayInverter inverter;

  @override
  Widget build(BuildContext context) {
    if (inverter.segments.isEmpty) {
      return const SizedBox.shrink();
    }
    final palette = ReportPalette.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ReportCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const DayCardTitle(title: 'O que aconteceu'),
          for (var i = 0; i < inverter.segments.length; i++) ...[
            if (i > 0) Divider(height: 24, color: scheme.outlineVariant),
            if (i == 0) const SizedBox(height: 12),
            _SegmentRow(segment: inverter.segments[i], palette: palette),
          ],
          if (inverter.omittedText != null) ...[
            const SizedBox(height: 10),
            Text(
              inverter.omittedText!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
          if (inverter.gaps.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'Sem leituras do equipamento: ${inverter.gaps.join(', ')}.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SegmentRow extends StatelessWidget {
  const _SegmentRow({required this.segment, required this.palette});

  final DaySegment segment;
  final ReportPalette palette;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = segment.onBattery ? palette.battery : palette.grid;
    final ink = segment.onBattery ? palette.batteryInk : palette.gridInk;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(
            segment.onBattery
                ? Icons.battery_5_bar_rounded
                : Icons.cell_tower_rounded,
            size: 21,
            color: ink,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 10,
                crossAxisAlignment: WrapCrossAlignment.end,
                children: [
                  Text(
                    segment.label,
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  Text(
                    '${durationText(segment.minutes)} '
                    '${segment.onBattery ? 'na bateria' : 'na rede'}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 3),
              Text(segment.text, style: theme.textTheme.bodyMedium),
            ],
          ),
        ),
      ],
    );
  }
}

/// Collapsed "Hora a hora" table.
class DayHoursCard extends StatelessWidget {
  const DayHoursCard({required this.inverter, super.key});

  final DayInverter inverter;

  String _source(String? mode) => switch (mode) {
    'battery' => 'Bateria',
    'grid' => 'Rede',
    'mixed' => 'Mista',
    _ => '—',
  };

  String _grid(String? value) => switch (value) {
    'yes' => 'Presente',
    'no' => 'Faltou',
    'partial' => 'Em parte',
    _ => '—',
  };

  @override
  Widget build(BuildContext context) {
    if (inverter.hours.isEmpty) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final palette = ReportPalette.of(context);
    final head = theme.textTheme.bodySmall?.copyWith(
      fontWeight: FontWeight.w700,
      color: scheme.onSurfaceVariant,
      height: 1.25,
    );
    const cell = TextStyle(
      fontSize: 12.5,
      fontFeatures: [FontFeature.tabularFigures()],
    );
    Widget text(String value, {TextStyle? style, TextAlign? align}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 3),
      child: Text(
        value,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: align ?? TextAlign.right,
        style: (style ?? cell),
      ),
    );
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: theme.copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          key: const ValueKey('day-hours'),
          tilePadding: const EdgeInsets.symmetric(horizontal: 16),
          childrenPadding: const EdgeInsets.fromLTRB(10, 0, 10, 14),
          title: Text('Hora a hora', style: theme.textTheme.titleMedium),
          children: [
            Table(
              columnWidths: const {
                0: FlexColumnWidth(1.0),
                1: FlexColumnWidth(1.5),
                2: FlexColumnWidth(1.45),
                3: FlexColumnWidth(1.6),
                4: FlexColumnWidth(1.25),
                5: FlexColumnWidth(1.35),
              },
              children: [
                TableRow(
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 3,
                        vertical: 6,
                      ),
                      child: Text('Hora', style: head),
                    ),
                    for (final title in [
                      'Consumo\n(kWh)',
                      'Fonte',
                      'Rede',
                      'Sol\n(kWh)',
                      'Bateria\n(%)',
                    ])
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 3,
                          vertical: 6,
                        ),
                        child: Text(
                          title,
                          style: head,
                          textAlign: TextAlign.right,
                        ),
                      ),
                  ],
                ),
                for (final hour in inverter.hours)
                  TableRow(
                    decoration: BoxDecoration(
                      color: hour.mode == 'battery'
                          ? palette.battery.withValues(alpha: 0.1)
                          : null,
                      border: Border(
                        top: BorderSide(color: scheme.outlineVariant),
                      ),
                    ),
                    children: [
                      text(hour.label, align: TextAlign.left),
                      text(
                        hour.consumptionKwh == null
                            ? '—'
                            : kwhNumber(hour.consumptionKwh!),
                      ),
                      text(_source(hour.mode)),
                      text(
                        _grid(hour.gridAvailable),
                        style: cell.copyWith(
                          color:
                              hour.gridAvailable == 'no' ||
                                  hour.gridAvailable == 'partial'
                              ? palette.absentInk
                              : null,
                          fontWeight: hour.gridAvailable == 'no'
                              ? FontWeight.w700
                              : null,
                        ),
                      ),
                      text(
                        hour.hadSolar && (hour.solarKwh ?? 0) >= 0.005
                            ? kwhNumber(hour.solarKwh!)
                            : '—',
                      ),
                      text(
                        hour.socEnd == null ? '—' : percentText(hour.socEnd!),
                      ),
                    ],
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Plain-language reading guide of the day (collapsed).
class DayNumbersOrigin extends StatelessWidget {
  const DayNumbersOrigin({required this.timeline, super.key});

  final DayTimeline timeline;

  @override
  Widget build(BuildContext context) {
    final minutes = (timeline.bucketSeconds / 60).round();
    return ReportOrigin(
      children: [
        ReportOriginNote(
          title: 'O gráfico',
          text:
              'Cada ponto é uma média de $minutes minutos das leituras do '
              'inversor. Quando o equipamento não enviou leitura, o espaço '
              'fica em branco: não é tratado como consumo zero.',
        ),
        const ReportOriginNote(
          title: 'Quem alimenta a casa',
          text:
              'Bateria ou rede, conforme o jeito em que o inversor estava '
              'trabalhando. Por isso a casa pode continuar na bateria mesmo '
              'com a rede presente.',
        ),
        const ReportOriginNote(
          title: 'Rede e sol',
          text:
              'A rede conta como presente quando chegava energia da '
              'companhia na maior parte do intervalo. O sol conta como '
              'gerando quando os painéis passam de 5 W.',
        ),
      ],
    );
  }
}
