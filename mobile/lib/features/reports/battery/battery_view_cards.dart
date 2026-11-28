import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../shared/app_widgets.dart';
import '../day/day_style.dart';
import '../day/day_timeline_charts.dart';
import 'battery_view_charts.dart';
import 'battery_view_models.dart';

/// Hours and minutes as a big number with small units ("15 h 6 min").
List<InlineSpan> durationSpans(int minutes, TextStyle big, TextStyle unit) {
  final hours = minutes ~/ 60;
  final rest = minutes % 60;
  return [
    if (hours > 0) ...[
      TextSpan(text: '$hours', style: big),
      TextSpan(text: ' h ', style: unit),
    ],
    if (rest > 0 || hours == 0) ...[
      TextSpan(text: '$rest', style: big),
      TextSpan(text: ' min', style: unit),
    ],
  ];
}

TextStyle _bigStyle(BuildContext context, {double size = 44}) => TextStyle(
  fontSize: size,
  height: 1.05,
  fontWeight: FontWeight.w500,
  letterSpacing: -1.2,
  color: Theme.of(context).colorScheme.onSurface,
  fontFeatures: const [FontFeature.tabularFigures()],
);

TextStyle _unitStyle(BuildContext context, {double size = 18}) => TextStyle(
  fontSize: size,
  fontWeight: FontWeight.w400,
  color: Theme.of(context).colorScheme.onSurfaceVariant,
);

TextStyle _small(BuildContext context) =>
    Theme.of(context).textTheme.bodySmall ?? const TextStyle();

/// Skeleton, "could not build" or "nothing yet" in place of a block.
class BatteryBlockState extends StatelessWidget {
  const BatteryBlockState({
    required this.status,
    this.message,
    this.onRetry,
    super.key,
    this.minHeight = 160,
  });

  final BlockStatus status;
  final String? message;
  final VoidCallback? onRetry;
  final double minHeight;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    switch (status) {
      case BlockStatus.loading || BlockStatus.ok:
        return Semantics(
          label: 'Carregando',
          child: SizedBox(
            height: minHeight,
            child: Center(
              child: SizedBox(
                width: 26,
                height: 26,
                child: CircularProgressIndicator(
                  strokeWidth: 3,
                  color: scheme.primary,
                ),
              ),
            ),
          ),
        );
      case BlockStatus.unavailable:
        return Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.cloud_off_rounded, color: scheme.error),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Não foi possível montar isto agora',
                      style: theme.textTheme.titleMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      message ?? 'Tente de novo em instantes.',
                      style: theme.textTheme.bodyMedium,
                    ),
                    if (onRetry != null) ...[
                      const SizedBox(height: 10),
                      OutlinedButton(
                        onPressed: onRetry,
                        child: const Text('Tentar de novo'),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      case BlockStatus.empty:
        return Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline_rounded, color: scheme.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  message ?? 'Ainda sem dados.',
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            ],
          ),
        );
    }
  }
}

/// "Atualizado às 14:15" (green) or "Última leitura às 09:40" (amber).
class BatteryLiveChip extends StatelessWidget {
  const BatteryLiveChip({required this.inverter, super.key});

  final BatteryInverter inverter;

  @override
  Widget build(BuildContext context) {
    final label = inverter.lastReadingLabel;
    if (label == null) {
      return const SizedBox.shrink();
    }
    final colors = BatteryColors.of(context);
    final old = inverter.isOld;
    return StatusBadge(
      label: '${old ? 'Última leitura' : 'Atualizado'} às $label',
      color: old ? colors.report.sunInk : colors.report.charging,
    );
  }
}

// -------------------------------------------------------------- now (gauge)

/// "Bateria agora": the level meter, the state in one sentence, the usable
/// energy and what the house is using.
class BatteryNowCard extends StatelessWidget {
  const BatteryNowCard({required this.inverter, super.key});

  final BatteryInverter inverter;

  @override
  Widget build(BuildContext context) {
    final now = inverter.now;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    if (inverter.state == 'stale' ||
        inverter.state == 'no_data' ||
        inverter.state == 'no_soc' ||
        now == null) {
      final noReading =
          inverter.state == 'stale' || inverter.state == 'no_data';
      return ReportCard(
        key: const ValueKey('battery-now'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Bateria agora', style: theme.textTheme.titleMedium),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  noReading
                      ? Icons.sensors_off_rounded
                      : Icons.battery_unknown_rounded,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        noReading
                            ? 'Sem leitura de agora'
                            : 'Nível ainda não confirmado',
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        inverter.message ?? 'Assim que o inversor enviar uma leitura nova, a tela mostra a carga.',
                        style: theme.textTheme.bodyMedium,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }
    final colors = BatteryColors.of(context);
    final reserve = inverter.reserve?.percent;
    final percent = now.percent.clamp(0.0, 100.0);
    final disable = MediaQuery.disableAnimationsOf(context);
    final (chipColor, chipInk) = switch (now.state) {
      'feeding_house' => (colors.report.battery, colors.report.batteryInk),
      'charging' => (colors.report.charging, colors.report.gridInk),
      'full_idle' => (colors.report.grid, colors.report.gridInk),
      _ => (scheme.outline, scheme.onSurface),
    };
    final facts = <Widget>[
      if (now.storedKwh != null)
        _Fact(
          label: 'Energia utilizável',
          value: kwhNumber(now.storedKwh!),
          unit: 'kWh',
          hint: [
            if (now.capacityKwh != null)
              'de ${kwhNumber(now.capacityKwh!)} kWh no total',
            if (now.houseKwh != null)
              '~${kwhNumber(now.houseKwh!)} kWh chegam à casa, já sem as perdas',
          ].join('; '),
        ),
      if (now.loadW != null)
        _Fact(
          label: 'Consumo da casa agora',
          value: wholeText(now.loadW!),
          unit: 'W',
          hint: 'média dos últimos 10 min',
        ),
    ];
    return ReportCard(
      key: const ValueKey('battery-now'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Bateria agora', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          Semantics(
            container: true,
            label:
                'Bateria com nível de ${wholeText(percent)}%'
                '${reserve == null ? '' : '; reserva de ${wholeText(reserve)}%'}. '
                '${now.stateLabel}. ${now.detail}',
            child: ExcludeSemantics(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 340),
                  child: TweenAnimationBuilder<double>(
                    key: ValueKey('gauge-${inverter.id}'),
                    tween: Tween(begin: disable ? 1 : 0, end: 1),
                    duration: disable
                        ? Duration.zero
                        : const Duration(milliseconds: 1000),
                    curve: Curves.easeOutCubic,
                    builder: (context, progress, child) => AspectRatio(
                      aspectRatio: 240 / 142,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Positioned.fill(
                            child: CustomPaint(
                              painter: BatteryGaugePainter(
                                percent: percent,
                                reserve: reserve,
                                progress: progress,
                                fillColor: colors.levelColor(now.level),
                                trackColor: colors.track,
                                hatchColor: colors.hatch,
                                tickColor: colors.line,
                                textStyle: _small(context),
                                labelColor: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                          Align(
                            alignment: const Alignment(0, 0.42),
                            child: Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(
                                    text: wholeText(
                                      (percent * progress).round(),
                                    ),
                                    style: _bigStyle(context, size: 52),
                                  ),
                                  TextSpan(
                                    text: '%',
                                    style: _unitStyle(context, size: 20),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Center(
            child: ReportChip(
              text: now.stateLabel,
              color: chipColor,
              ink: chipInk,
            ),
          ),
          const SizedBox(height: 8),
          Center(
            child: Text(
              now.detail,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          if (facts.isNotEmpty) ...[
            const SizedBox(height: 14),
            LayoutBuilder(
              builder: (context, constraints) {
                final wide = constraints.maxWidth >= 270;
                return Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final fact in facts)
                      SizedBox(
                        width: wide
                            ? (constraints.maxWidth - 10) / 2
                            : constraints.maxWidth,
                        child: fact,
                      ),
                  ],
                );
              },
            ),
          ],
          if (inverter.reserve?.text != null) ...[
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 18,
                  height: 12,
                  margin: const EdgeInsets.only(top: 3),
                  decoration: BoxDecoration(
                    color: colors.hatch.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    inverter.reserve!.text!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact({
    required this.label,
    required this.value,
    required this.unit,
    required this.hint,
  });

  final String label;
  final String value;
  final String unit;
  final String hint;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.bodyMedium),
          const SizedBox(height: 6),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(text: value, style: _bigStyle(context, size: 30)),
                TextSpan(text: ' $unit', style: _unitStyle(context, size: 14)),
              ],
            ),
          ),
          if (hint.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              hint,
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

// -------------------------------------------------------- outage projection

/// "Se a rede cair agora" / "A rede está fora desde 14:22": how long the
/// battery lasts, the curve, what costs battery.
class BatteryOutageCard extends StatelessWidget {
  const BatteryOutageCard({
    required this.inverter,
    required this.nowEpoch,
    required this.offsetMinutes,
    required this.cursor,
    required this.onCursor,
    super.key,
  });

  final BatteryInverter inverter;
  final int nowEpoch;
  final int offsetMinutes;
  final double? cursor;
  final ValueChanged<double> onCursor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final o = inverter.outage;
    final chart = o.chart;
    if (o.status != BlockStatus.ok || chart == null || o.main == null) {
      final old = inverter.state == 'stale' || inverter.state == 'no_data';
      return ReportCard(
        key: const ValueKey('battery-outage'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Se a rede cair agora', style: theme.textTheme.titleMedium),
            if (o.status == BlockStatus.ok || o.status == BlockStatus.empty)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  old
                      ? 'Sem leitura nova do inversor, não dá para projetar a bateria.'
                      : (o.message ?? 'Sem projeção agora.'),
                  style: theme.textTheme.bodyMedium,
                ),
              )
            else
              BatteryBlockState(
                status: o.status,
                message: o.message,
                minHeight: 200,
              ),
          ],
        ),
      );
    }
    final colors = BatteryColors.of(context);
    final main = o.main!;
    final focusCurrent = o.focus == 'current' && o.current != null;
    final big = _bigStyle(context);
    final unit = _unitStyle(context);
    final Widget heroNumber;
    if (main.beyondHorizon) {
      heroNumber = Text.rich(
        TextSpan(
          children: [
            TextSpan(text: 'Mais de ${chart.horizonHours}', style: big),
            TextSpan(text: ' h', style: unit),
          ],
        ),
      );
    } else if ((main.minutes ?? 0) > 0) {
      heroNumber = Text.rich(
        TextSpan(children: durationSpans(main.minutes!, big, unit)),
      );
    } else {
      heroNumber = Text(main.durationLabel, style: big.copyWith(fontSize: 26));
    }
    final until = !main.beyondHorizon && main.runsOutLabel != null
        ? 'até ~${main.runsOutLabel}'
        : null;
    final basis = focusCurrent
        ? 'no consumo de agora'
        : 'no consumo normal destas horas';
    final normal = o.normal;
    final sub = StringBuffer('$basis (${wattsText(main.loadW)})');
    if (focusCurrent && normal != null) {
      if (normal.beyondHorizon) {
        sub.write(' · no normal destas horas passa de ${chart.horizonHours} h');
      } else {
        sub.write(
          ' · no normal destas horas: ${normal.durationLabel}'
          '${normal.runsOutLabel == null ? '' : ' até ~${normal.runsOutLabel}'}',
        );
      }
    }
    final summaryParts = [
      for (final curve in chart.curves)
        '${curve.isNormal ? 'No consumo normal' : 'No consumo de agora'}: '
            '${curve.beyondHorizon || curve.endsAt == null ? 'passa de ${chart.horizonHours} horas' : 'acaba às ${clockText(curve.endsAt!, offsetMinutes)}'}',
    ];
    final fraction = cursor;
    final instantTime = fraction == null
        ? null
        : (chart.from + fraction * (chart.to - chart.from)).round();
    return ReportCard(
      key: const ValueKey('battery-outage'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            o.title ?? 'Se a rede cair agora',
            style: theme.textTheme.titleMedium,
          ),
          if (o.gridDown) ...[
            const SizedBox(height: 3),
            Text(
              'Veja até quando a bateria segura a casa se continuar assim.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
          const SizedBox(height: 12),
          Text(
            o.gridDown ? 'A bateria segura a casa por mais' : 'A bateria dura',
            style: theme.textTheme.bodyLarge?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 2),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: 10,
            children: [
              heroNumber,
              if (until != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 5),
                  child: Text(
                    until,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            sub.toString(),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 14),
          Semantics(
            container: true,
            label: 'Nível da bateria projetado. ${summaryParts.join('. ')}.',
            value: instantTime == null
                ? 'Nenhum horário escolhido'
                : _outageInstantSentence(
                    chart,
                    instantTime,
                    nowEpoch,
                    offsetMinutes,
                  ),
            increasedValue: 'Mais tarde',
            decreasedValue: 'Mais cedo',
            onIncrease: () => onCursor(math.min(1, (cursor ?? 0) + 1 / 48)),
            onDecrease: () => onCursor(math.max(0, (cursor ?? 0) - 1 / 48)),
            child: ExcludeSemantics(
              child: SizedBox(
                height: 230 + BatteryOutagePainter.tagBand,
                width: double.infinity,
                child: DayPlot(
                  count: 1000,
                  onIndex: (index) => onCursor((index + 0.5) / 1000),
                  child: CustomPaint(
                    painter: BatteryOutagePainter(
                      chart: chart,
                      colors: colors,
                      textStyle: _small(context),
                      gridColor: scheme.outlineVariant,
                      labelColor: scheme.onSurfaceVariant,
                      surface: scheme.surface,
                      offsetMinutes: offsetMinutes,
                      cursor: cursor,
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 4),
          BatteryTimeAxis(
            from: chart.from,
            to: chart.to,
            maxLabels: 7,
            offsetMinutes: offsetMinutes,
          ),
          Wrap(
            spacing: 14,
            runSpacing: 6,
            children: [
              for (final curve in chart.curves)
                _LegendLine(
                  color: curve.isNormal ? colors.lineAlt : colors.line,
                  dashed: curve.isNormal,
                  label:
                      '${curve.isNormal ? 'Consumo normal destas horas · média de' : 'Consumo de agora ·'} ${wattsText(curve.loadW).replaceAll(' ', '\u00A0')}',
                ),
              if (chart.past.length > 1)
                _LegendLine(
                  color: colors.past,
                  label: 'Nível medido até agora',
                ),
              if (chart.night.isNotEmpty)
                _LegendBox(
                  color: scheme.onSurface.withValues(alpha: 0.12),
                  label: 'Noite',
                ),
              if (chart.sun.available && chart.sun.bands.isNotEmpty)
                _LegendBox(
                  color: colors.report.sun.withValues(alpha: 0.35),
                  border: colors.report.sun,
                  label: 'Sol das placas, se ligadas',
                ),
            ],
          ),
          const SizedBox(height: 12),
          _InstantBox(
            key: const ValueKey('battery-outage-instant'),
            child: instantTime == null
                ? const _InstantHint(
                    title: 'Veja o nível da bateria em cada hora',
                  )
                : _OutageInstant(
                    chart: chart,
                    t: instantTime,
                    nowEpoch: nowEpoch,
                    offsetMinutes: offsetMinutes,
                    colors: colors,
                  ),
          ),
          if (chart.sun.text != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.report.sun.withValues(alpha: 0.13),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: colors.report.sun.withValues(alpha: 0.4),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.wb_sunny_rounded,
                    size: 18,
                    color: colors.report.sunInk,
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      chart.sun.text!,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (o.bars.isNotEmpty) ...[
            const SizedBox(height: 16),
            _ConsumptionBars(block: o),
          ],
          ..._tips(context, o),
        ],
      ),
    );
  }

  List<Widget> _tips(BuildContext context, OutageBlock o) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final appliances = o.tips.where((t) => t.kind == 'appliance').toList();
    final infos = o.tips.where((t) => t.kind == 'info').toList();
    return [
      if (appliances.isNotEmpty) ...[
        const SizedBox(height: 18),
        Text(
          'O que mais gasta a bateria',
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        for (final tip in appliances)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _TipCard(tip: tip),
          ),
      ],
      for (final info in infos) ...[
        const SizedBox(height: 10),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              Icons.info_outline_rounded,
              size: 18,
              color: scheme.onSurfaceVariant,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                info.label,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ],
    ];
  }
}

String _outageInstantSentence(
  OutageChart chart,
  int t,
  int nowEpoch,
  int offset,
) {
  final parts = <String>[dayClockText(t, nowEpoch, offset)];
  final past = valueAt(chart.past, t.toDouble());
  if (past != null) {
    parts.add('medido ${wholeText(past)}%');
  }
  if (t >= chart.now - 60) {
    for (final curve in chart.curves) {
      final v = valueAt(curve.points, t.toDouble());
      parts.add(
        '${curve.isNormal ? 'consumo normal' : 'consumo de agora'}: '
        '${v == null ? 'bateria no limite da reserva' : '${wholeText(v)}%'}',
      );
    }
  }
  return parts.join(', ');
}

class _OutageInstant extends StatelessWidget {
  const _OutageInstant({
    required this.chart,
    required this.t,
    required this.nowEpoch,
    required this.offsetMinutes,
    required this.colors,
  });

  final OutageChart chart;
  final int t;
  final int nowEpoch;
  final int offsetMinutes;
  final BatteryColors colors;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final relative = t >= chart.now
        ? 'daqui a ${durationText((t - chart.now) / 60)}'
        : t < chart.now - 60
        ? 'há ${durationText((chart.now - t) / 60)}'
        : 'agora';
    final chips = <Widget>[];
    final past = valueAt(chart.past, t.toDouble());
    if (past != null) {
      chips.add(ReportChip(text: 'Medido:', value: '${wholeText(past)}%'));
    }
    if (t >= chart.now - 60) {
      for (final curve in chart.curves) {
        final v = valueAt(curve.points, t.toDouble());
        final name = curve.isNormal ? 'Consumo normal' : 'Consumo de agora';
        chips.add(
          v == null
              ? ReportChip(text: '$name: bateria no limite da reserva')
              : ReportChip(text: '$name:', value: '${wholeText(v)}%'),
        );
      }
    }
    final inSun =
        chart.sun.available &&
        chart.sun.bands.any((band) => t >= band.$1 && t <= band.$2);
    if (inSun) {
      chips.add(
        ReportChip(
          text: 'Sol, se as placas estiverem ligadas',
          color: colors.report.sun,
          ink: colors.report.sunInk,
        ),
      );
    }
    final inNight = chart.night.any((band) => t >= band.$1 && t <= band.$2);
    if (inNight && !inSun) {
      chips.add(const ReportChip(text: 'Noite'));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.end,
          spacing: 8,
          children: [
            Text(
              dayClockText(t, nowEpoch, offsetMinutes),
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.4,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: Text(
                relative,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 6, children: chips),
      ],
    );
  }
}

class _ConsumptionBars extends StatelessWidget {
  const _ConsumptionBars({required this.block});

  final OutageBlock block;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = BatteryColors.of(context);
    final maxWatts = block.bars.fold<double>(1, (m, b) => math.max(m, b.watts));
    OutageBar? current;
    OutageBar? normal;
    for (final bar in block.bars) {
      if (bar.key == 'current') {
        current = bar;
      } else if (bar.key == 'normal') {
        normal = bar;
      }
    }
    var note = '';
    if (current != null && normal != null && normal.watts >= 30) {
      final r = current.watts / normal.watts;
      note = r >= 1.5
          ? 'Agora a casa gasta ${oneDecimalText(r)} vezes o normal desta hora; por isso a bateria dura menos.'
          : r <= 0.67
          ? 'Agora a casa gasta menos que o normal desta hora; a bateria rende mais.'
          : 'Agora a casa gasta perto do normal desta hora.';
    }
    final cur = block.current;
    final nor = block.normal;
    if (cur != null &&
        nor != null &&
        cur.loadW > 0 &&
        (nor.loadW - cur.loadW).abs() / cur.loadW >= 0.15) {
      note += nor.loadW > cur.loadW
          ? ' Nas próximas horas a casa costuma gastar mais (média de ${wattsText(nor.loadW)}), então no consumo normal a bateria acaba antes.'
          : ' Nas próximas horas a casa costuma gastar menos (média de ${wattsText(nor.loadW)}), então no consumo normal a bateria dura mais.';
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Consumo da casa: agora × normal',
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        for (final bar in block.bars)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Semantics(
              container: true,
              label: '${bar.label}: ${wattsText(bar.watts)}',
              child: ExcludeSemantics(
                child: Row(
                  children: [
                    SizedBox(
                      width: 104,
                      child: Text(
                        bar.label,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Stack(
                        children: [
                          Container(
                            height: 12,
                            decoration: BoxDecoration(
                              color: scheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(6),
                            ),
                          ),
                          FractionallySizedBox(
                            widthFactor: (bar.watts / maxWatts).clamp(0.0, 1.0),
                            child: Container(
                              height: 12,
                              decoration: BoxDecoration(
                                color: bar.key == 'normal'
                                    ? colors.lineAlt
                                    : colors.line,
                                borderRadius: BorderRadius.circular(6),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 62,
                      child: Text(
                        wattsText(bar.watts),
                        textAlign: TextAlign.right,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        if (note.isNotEmpty)
          Text(
            note.trim(),
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
      ],
    );
  }
}

class _TipCard extends StatelessWidget {
  const _TipCard({required this.tip});

  final BatteryTip tip;

  static const _icons = {
    'shower': Icons.shower_rounded,
    'iron': Icons.iron_rounded,
    'oven': Icons.microwave_rounded,
    'heater': Icons.whatshot_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = BatteryColors.of(context);
    return Semantics(
      container: true,
      label:
          '${tip.label}: ${tip.minutes ?? ''} minutos, cerca de ${kwhText(tip.kwh)}'
          '${tip.batteryPercent == null ? '' : ', tira ${tip.batteryPercent}% da bateria'}',
      child: ExcludeSemantics(
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 14, 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: scheme.outlineVariant),
          ),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: colors.report.battery.withValues(alpha: 0.13),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(
                  _icons[tip.key] ?? Icons.bolt_rounded,
                  size: 20,
                  color: colors.report.batteryInk,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tip.label,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${tip.minutes ?? ''} min ≈ ${kwhNumber(tip.kwh ?? 0)} kWh',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (tip.batteryPercent != null) ...[
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '−${tip.batteryPercent}%',
                      style: TextStyle(
                        fontSize: 22,
                        height: 1.1,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.5,
                        color: colors.report.batteryInk,
                      ),
                    ),
                    Text(
                      'da bateria',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ history

/// "Como a bateria se comportou": the charge over 24 h, 3 days or 7 days.
class BatteryHistoryCard extends StatelessWidget {
  const BatteryHistoryCard({
    required this.inverter,
    required this.rangeKey,
    required this.onRange,
    required this.nowEpoch,
    required this.offsetMinutes,
    required this.cursor,
    required this.onCursor,
    super.key,
  });

  final BatteryInverter inverter;
  final String? rangeKey;
  final ValueChanged<String> onRange;
  final int nowEpoch;
  final int offsetMinutes;
  final double? cursor;
  final ValueChanged<double> onCursor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final h = inverter.history;
    if (h.status != BlockStatus.ok || h.rangeFor(rangeKey) == null) {
      return ReportCard(
        key: const ValueKey('battery-history'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Como a bateria se comportou',
              style: theme.textTheme.titleMedium,
            ),
            BatteryBlockState(
              status: h.status == BlockStatus.ok ? BlockStatus.empty : h.status,
              message: h.message,
              minHeight: 200,
            ),
          ],
        ),
      );
    }
    final colors = BatteryColors.of(context);
    final r = h.rangeFor(rangeKey)!;
    final selected = h.ranges.indexOf(r);
    final t = cursor == null ? null : r.from + cursor! * (r.to - r.from);
    final best = t == null ? null : nearestPoint(r, t);
    return ReportCard(
      key: const ValueKey('battery-history'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Como a bateria se comportou',
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 12),
          ReportSegmented(
            semanticsLabel: 'Período',
            labels: [
              for (final range in h.ranges)
                range.label.replaceAll('horas', 'h'),
            ],
            selected: selected,
            onSelected: (index) => onRange(h.ranges[index].key),
          ),
          const SizedBox(height: 14),
          Semantics(
            container: true,
            label: 'Nível da bateria ${r.label}. ${r.summary}',
            value: t == null
                ? 'Nenhum momento escolhido'
                : _historyInstantSentence(
                    r,
                    t.round(),
                    best,
                    nowEpoch,
                    offsetMinutes,
                  ),
            increasedValue: 'Mais tarde',
            decreasedValue: 'Mais cedo',
            onIncrease: () => onCursor(math.min(1, (cursor ?? 0.5) + 1 / 60)),
            onDecrease: () => onCursor(math.max(0, (cursor ?? 0.5) - 1 / 60)),
            child: ExcludeSemantics(
              child: SizedBox(
                height: 200,
                width: double.infinity,
                child: DayPlot(
                  count: 1000,
                  onIndex: (index) => onCursor((index + 0.5) / 1000),
                  child: CustomPaint(
                    painter: BatteryHistoryPainter(
                      range: r,
                      colors: colors,
                      textStyle: _small(context),
                      gridColor: scheme.outlineVariant,
                      labelColor: scheme.onSurfaceVariant,
                      surface: scheme.surface,
                      offsetMinutes: offsetMinutes,
                      cursor: cursor,
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 4),
          BatteryTimeAxis(
            from: r.from,
            to: r.to,
            maxLabels: 6,
            offsetMinutes: offsetMinutes,
          ),
          const SizedBox(height: 6),
          ExcludeSemantics(
            child: Column(
              children: [
                _Strip(
                  range: r,
                  spans: r.gridOut,
                  color: colors.report.absent,
                  hatched: true,
                  trackColor: colors.track,
                ),
                const SizedBox(height: 3),
                _Strip(
                  range: r,
                  spans: r.battery,
                  color: colors.report.battery,
                  trackColor: colors.track,
                ),
                const SizedBox(height: 3),
                _Strip(
                  range: r,
                  spans: r.charging,
                  color: colors.report.charging,
                  trackColor: colors.track,
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 14,
            runSpacing: 6,
            children: [
              _LegendBox(color: colors.report.absent, label: 'Rede fora'),
              _LegendBox(
                color: colors.report.battery,
                label: 'Casa na bateria',
              ),
              _LegendBox(color: colors.report.charging, label: 'Carregando'),
              _LegendLine(color: colors.line, label: 'Nível da bateria'),
            ],
          ),
          const SizedBox(height: 12),
          _InstantBox(
            key: const ValueKey('battery-history-instant'),
            child: t == null
                ? const _InstantHint(
                    title: 'Veja o nível da bateria em cada momento',
                  )
                : _HistoryInstant(
                    range: r,
                    t: t.round(),
                    best: best,
                    nowEpoch: nowEpoch,
                    offsetMinutes: offsetMinutes,
                    colors: colors,
                  ),
          ),
          const SizedBox(height: 12),
          Text(r.summary, style: theme.textTheme.bodyMedium),
        ],
      ),
    );
  }
}

class _Strip extends StatelessWidget {
  const _Strip({
    required this.range,
    required this.spans,
    required this.color,
    required this.trackColor,
    this.hatched = false,
  });

  final HistoryRange range;
  final List<EpochSpan> spans;
  final Color color;
  final Color trackColor;
  final bool hatched;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 12,
    width: double.infinity,
    child: CustomPaint(
      painter: BandStripPainter(
        from: range.from,
        to: range.to,
        spans: spans,
        color: color,
        trackColor: trackColor,
        hatched: hatched,
      ),
    ),
  );
}

String _historyInstantSentence(
  HistoryRange r,
  int t,
  LevelPoint? best,
  int nowEpoch,
  int offset,
) {
  final parts = <String>[dayClockText(t, nowEpoch, offset)];
  parts.add(
    best == null
        ? 'sem leitura do nível neste horário'
        : 'bateria ${wholeText(best.$2!)}%',
  );
  if (r.gridOut.any((s) => t >= s.$1 && t < s.$2)) {
    parts.add('rede fora');
  }
  if (r.battery.any((s) => t >= s.$1 && t < s.$2)) {
    parts.add('casa na bateria');
  }
  if (r.charging.any((s) => t >= s.$1 && t < s.$2)) {
    parts.add('carregando');
  }
  return parts.join(', ');
}

class _HistoryInstant extends StatelessWidget {
  const _HistoryInstant({
    required this.range,
    required this.t,
    required this.best,
    required this.nowEpoch,
    required this.offsetMinutes,
    required this.colors,
  });

  final HistoryRange range;
  final int t;
  final LevelPoint? best;
  final int nowEpoch;
  final int offsetMinutes;
  final BatteryColors colors;

  @override
  Widget build(BuildContext context) {
    bool inside(List<EpochSpan> spans) =>
        spans.any((s) => t >= s.$1 && t < s.$2);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          dayClockText(t, nowEpoch, offsetMinutes),
          style: const TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.4,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            best == null
                ? const ReportChip(text: 'Sem leitura do nível neste horário')
                : ReportChip(
                    text: 'Bateria',
                    value: '${wholeText(best!.$2!)}%',
                  ),
            if (inside(range.gridOut))
              ReportChip(
                text: 'Rede fora',
                color: colors.report.absent,
                ink: colors.report.absentInk,
              ),
            if (inside(range.battery))
              ReportChip(
                text: 'Casa na bateria',
                color: colors.report.battery,
                ink: colors.report.batteryInk,
              ),
            if (inside(range.charging))
              ReportChip(
                text: 'Carregando',
                color: colors.report.charging,
                ink: colors.report.gridInk,
              ),
          ],
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------ outages

/// "Quedas de rede (30 dias)": a strip of days, then each outage.
class BatteryOutagesCard extends StatelessWidget {
  const BatteryOutagesCard({
    required this.inverter,
    required this.selectedDay,
    required this.onDay,
    required this.onOpenDay,
    super.key,
  });

  final BatteryInverter inverter;
  final String? selectedDay;
  final ValueChanged<String> onDay;

  /// Opens that day in "Meu dia".
  final ValueChanged<String> onOpenDay;

  static const _levelNames = [
    'sem queda',
    'até 15 min',
    'até 1 h',
    'até 4 h',
    'mais de 4 h',
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = BatteryColors.of(context);
    final q = inverter.outages;
    if (q.status != BlockStatus.ok || q.strip.isEmpty) {
      return ReportCard(
        key: const ValueKey('battery-outages'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Quedas de rede (30 dias)',
              style: theme.textTheme.titleMedium,
            ),
            BatteryBlockState(
              status: q.status == BlockStatus.ok ? BlockStatus.empty : q.status,
              message: q.message,
              minHeight: 140,
            ),
          ],
        ),
      );
    }
    final levelColors = [
      scheme.surfaceContainerHighest,
      const Color(0xFFDD9A8E),
      const Color(0xFFCC7060),
      const Color(0xFFB24334),
      const Color(0xFF7F1D12),
    ];
    OutageDay? chosen;
    for (final day in q.strip) {
      if (day.date == selectedDay) {
        chosen = day;
      }
    }
    final longest = q.list.fold<int>(
      1,
      (m, o) => math.max(m, o.durationSeconds),
    );
    return ReportCard(
      key: const ValueKey('battery-outages'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Quedas de rede (30 dias)', style: theme.textTheme.titleMedium),
          const SizedBox(height: 6),
          Text(q.summary, style: theme.textTheme.bodyMedium),
          const SizedBox(height: 14),
          Semantics(
            container: true,
            label: 'Quedas de rede por dia, dos últimos 30 dias',
            child: Row(
              children: [
                for (var i = 0; i < q.strip.length; i++) ...[
                  if (i > 0) const SizedBox(width: 2),
                  Expanded(
                    child: _DayCell(
                      day: q.strip[i],
                      color: levelColors[q.strip[i].level],
                      border: q.strip[i].level == 0
                          ? scheme.outlineVariant
                          : levelColors[q.strip[i].level],
                      selected: q.strip[i].date == selectedDay,
                      ring: scheme.onSurface,
                      onTap: () => onDay(q.strip[i].date),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 4),
          ExcludeSemantics(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(q.strip.first.label, style: _axisStyle(context)),
                if (q.strip.length > 14)
                  Text(q.strip[14].label, style: _axisStyle(context)),
                Text('hoje', style: _axisStyle(context)),
              ],
            ),
          ),
          const SizedBox(height: 8),
          ExcludeSemantics(
            child: Wrap(
              spacing: 12,
              runSpacing: 6,
              children: [
                for (var i = 0; i < _levelNames.length; i++)
                  _LegendBox(color: levelColors[i], label: _levelNames[i]),
              ],
            ),
          ),
          if (chosen != null) ...[
            const SizedBox(height: 10),
            Container(
              key: const ValueKey('battery-day-info'),
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: '${chosen.weekday} ${chosen.label}',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        TextSpan(
                          text: chosen.seconds > 0
                              ? ': rede fora por ${chosen.durationLabel}.'
                              : ': a rede não caiu.',
                        ),
                      ],
                    ),
                    style: theme.textTheme.bodyMedium,
                  ),
                  if (chosen.seconds > 0)
                    TextButton(
                      onPressed: () => onOpenDay(chosen!.date),
                      child: const Text('Ver esse dia ›'),
                    ),
                ],
              ),
            ),
          ],
          if (q.list.isEmpty) ...[
            const SizedBox(height: 12),
            Text(
              'A rede não caiu por 3 min ou mais neste período.',
              style: theme.textTheme.bodyMedium,
            ),
          ] else
            for (final outage in q.list) ...[
              Divider(height: 28, color: scheme.outlineVariant),
              _OutageRow(
                outage: outage,
                longest: longest,
                colors: colors,
                onOpen: () => onOpenDay(outage.date),
              ),
            ],
          if (q.more > 0) ...[
            const SizedBox(height: 10),
            Text(
              'E mais ${q.more} ${q.more == 1 ? 'queda' : 'quedas'} antes dessas.',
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

TextStyle _axisStyle(BuildContext context) => _small(
  context,
).copyWith(fontSize: 11, color: Theme.of(context).colorScheme.onSurfaceVariant);

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.day,
    required this.color,
    required this.border,
    required this.selected,
    required this.ring,
    required this.onTap,
  });

  final OutageDay day;
  final Color color;
  final Color border;
  final bool selected;
  final Color ring;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    label:
        '${day.label}: ${day.seconds > 0 ? 'rede fora por ${day.durationLabel}' : 'sem queda'}',
    excludeSemantics: true,
    onTap: onTap,
    child: GestureDetector(
      key: ValueKey('battery-day-${day.date}'),
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        // A taller touch area than the 30 px cell the eye sees.
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Container(
          height: 30,
          decoration: BoxDecoration(
            color: color,
            border: Border.all(color: border),
            borderRadius: BorderRadius.circular(4),
            boxShadow: selected
                ? [BoxShadow(color: ring, spreadRadius: 2)]
                : null,
          ),
        ),
      ),
    ),
  );
}

class _OutageRow extends StatelessWidget {
  const _OutageRow({
    required this.outage,
    required this.longest,
    required this.colors,
    required this.onOpen,
  });

  final GridOutage outage;
  final int longest;
  final BatteryColors colors;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final note = outage.held == true
        ? 'A bateria segurou a casa'
        : outage.held == false
        ? 'A bateria chegou perto do fim'
        : '';
    final start = outage.startPercent;
    final end = outage.endPercent;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                '${outage.startedLabel} – ${outage.ongoing ? 'agora' : (outage.endedLabel ?? '')}',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '${outage.durationLabel}${outage.ongoing ? ' e continua' : ''}',
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: colors.report.absentInk,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Semantics(
          container: true,
          label: 'Duração: ${outage.durationLabel}',
          child: ExcludeSemantics(
            child: Stack(
              children: [
                Container(
                  height: 8,
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                FractionallySizedBox(
                  widthFactor: (outage.durationSeconds / longest).clamp(
                    0.02,
                    1.0,
                  ),
                  child: Container(
                    height: 8,
                    decoration: BoxDecoration(
                      color: colors.report.absent,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (start != null && end != null) ...[
          const SizedBox(height: 8),
          Semantics(
            container: true,
            label: 'Bateria de ${wholeText(start)}% a ${wholeText(end)}%',
            child: ExcludeSemantics(
              child: Row(
                children: [
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final lo = end.clamp(0.0, 100.0);
                        final hi = start.clamp(0.0, 100.0);
                        final left =
                            math.min(lo, 98.5) / 100 * constraints.maxWidth;
                        final width = math.min(
                          math.max(1.5, hi - lo) / 100 * constraints.maxWidth,
                          constraints.maxWidth - left,
                        );
                        return Stack(
                          children: [
                            Container(
                              height: 10,
                              decoration: BoxDecoration(
                                color: colors.track,
                                borderRadius: BorderRadius.circular(5),
                              ),
                            ),
                            Positioned(
                              left: left,
                              width: width,
                              top: 0,
                              bottom: 0,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: colors.lineAlt,
                                  borderRadius: BorderRadius.circular(5),
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    'de ${wholeText(start)}% a ${wholeText(end)}%',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 4),
        Row(
          children: [
            Expanded(
              child: Text(
                note,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
            TextButton(onPressed: onOpen, child: const Text('Ver esse dia ›')),
          ],
        ),
      ],
    );
  }
}

// -------------------------------------------------------------------- night

/// "Desde as 16h de ontem": the consumption of the period without sun, hour
/// by hour, and how long a full battery would have lasted.
class BatteryNightCard extends StatelessWidget {
  const BatteryNightCard({
    required this.inverter,
    required this.nowEpoch,
    required this.offsetMinutes,
    required this.cursor,
    required this.onCursor,
    required this.onPrevious,
    required this.onNext,
    super.key,
    this.busy = false,
  });

  final BatteryInverter inverter;
  final int nowEpoch;
  final int offsetMinutes;
  final int? cursor;
  final ValueChanged<int> onCursor;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final n = inverter.night;
    final title = n.title ?? 'Consumo do período sem sol';
    final nav = n.status != BlockStatus.loading && n.previousDate != null
        ? Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton.outlined(
                key: const ValueKey('battery-night-previous'),
                tooltip: 'Período anterior',
                onPressed: busy ? null : onPrevious,
                icon: const Icon(Icons.chevron_left_rounded),
              ),
              const SizedBox(width: 6),
              IconButton.outlined(
                key: const ValueKey('battery-night-next'),
                tooltip: 'Próximo período',
                onPressed: busy || n.nextDate == null ? null : onNext,
                icon: const Icon(Icons.chevron_right_rounded),
              ),
            ],
          )
        : null;
    final head = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: theme.textTheme.titleMedium),
              const SizedBox(height: 3),
              Text(
                'Consumo da casa hora a hora'
                '${n.toHour == null ? '' : ', até as ${n.toHour}h'}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        ?nav,
      ],
    );
    if (n.status != BlockStatus.ok) {
      return ReportCard(
        key: const ValueKey('battery-night'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            head,
            BatteryBlockState(
              status: n.status,
              message: n.message ?? 'Sem leituras neste período',
              minHeight: 200,
            ),
          ],
        ),
      );
    }
    final colors = BatteryColors.of(context);
    final full = n.fullBattery;
    final big = _bigStyle(context, size: 40);
    final unit = _unitStyle(context);
    Widget hero = const SizedBox.shrink();
    if (full != null && full.available && full.minutes != null) {
      hero = Padding(
        padding: const EdgeInsets.only(top: 12, bottom: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.end,
              spacing: 10,
              children: [
                Text.rich(
                  TextSpan(children: durationSpans(full.minutes!, big, unit)),
                ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 5),
                  child: Text(
                    full.heldAll
                        ? 'uma bateria cheia teria segurado o período todo'
                        : 'é quanto uma bateria cheia teria durado',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              full.heldAll
                  ? 'Ainda sobrariam ~${full.remainingLabel ?? ''} de bateria.'
                  : 'Ela acabaria às ${full.endsClock ?? ''}.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      );
    } else if (full != null && full.message != null) {
      hero = Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Text(
          full.message!,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
      );
    }
    NightHour? picked;
    if (cursor != null) {
      for (final hour in n.hours) {
        if (((hour.startEpoch - n.startEpoch) / 3600).round() == cursor) {
          picked = hour;
        }
      }
    }
    final total = n.totalHours;
    final labelStyle = _small(context)
        .copyWith(fontSize: 10.5, color: scheme.onSurfaceVariant);
    return Opacity(
      opacity: busy ? 0.55 : 1,
      child: ReportCard(
        key: const ValueKey('battery-night'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            head,
            hero,
            const SizedBox(height: 6),
            Semantics(
              container: true,
              label:
                  'Consumo da casa por hora desde as ${n.fromHour ?? ''} horas. '
                  'Total ${kwhText(n.consumptionKwh)}.',
              value: cursor == null
                  ? 'Nenhuma hora escolhida'
                  : _nightSentence(n, picked, cursor!, nowEpoch, offsetMinutes),
              increasedValue: 'Próxima hora',
              decreasedValue: 'Hora anterior',
              onIncrease: () =>
                  onCursor(math.min(total - 1, (cursor ?? -1) + 1)),
              onDecrease: () => onCursor(math.max(0, (cursor ?? 1) - 1)),
              child: ExcludeSemantics(
                child: SizedBox(
                  height: 160 + NightBarsPainter.topPad,
                  width: double.infinity,
                  child: LayoutBuilder(
                    builder: (context, constraints) => GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapDown: (d) => onCursor(
                        bucketAt(
                          d.localPosition.dx,
                          constraints.maxWidth,
                          total,
                        ),
                      ),
                      onHorizontalDragStart: (d) => onCursor(
                        bucketAt(
                          d.localPosition.dx,
                          constraints.maxWidth,
                          total,
                        ),
                      ),
                      onHorizontalDragUpdate: (d) => onCursor(
                        bucketAt(
                          d.localPosition.dx,
                          constraints.maxWidth,
                          total,
                        ),
                      ),
                      child: CustomPaint(
                        painter: NightBarsPainter(
                          night: n,
                          colors: colors,
                          textStyle: _small(context),
                          surface: scheme.surface,
                          markColor: scheme.onSurface,
                          offsetMinutes: offsetMinutes,
                          selected: cursor,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 4),
            ExcludeSemantics(
              child: Row(
                children: [
                  for (var k = 0; k < total; k++) ...[
                    if (k > 0) const SizedBox(width: NightBarsPainter.gap),
                    Expanded(
                      child: k % 3 == 0
                          ? SizedBox(
                              height: 16,
                              child: OverflowBox(
                                minWidth: 0,
                                maxWidth: 60,
                                alignment: Alignment.topCenter,
                                child: Text(
                                  '${_hourOf(n, k, offsetMinutes)}h',
                                  textAlign: TextAlign.center,
                                  maxLines: 1,
                                  style: labelStyle,
                                ),
                              ),
                            )
                          : const SizedBox.shrink(),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 14,
              runSpacing: 6,
              children: [
                _LegendBox(
                  color: colors.report.battery,
                  label: 'Veio da bateria',
                ),
                _LegendBox(color: colors.report.grid, label: 'Veio da rede'),
              ],
            ),
            const SizedBox(height: 12),
            _InstantBox(
              key: const ValueKey('battery-night-instant'),
              child: cursor == null
                  ? const _InstantHint(title: 'Veja cada hora')
                  : _NightInstant(
                      night: n,
                      hour: picked,
                      index: cursor!,
                      nowEpoch: nowEpoch,
                      offsetMinutes: offsetMinutes,
                      colors: colors,
                    ),
            ),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, constraints) {
                final three = n.coveragePercent < 95;
                final count = constraints.maxWidth >= 420 && three
                    ? 3
                    : (constraints.maxWidth >= 270 ? 2 : 1);
                final width = (constraints.maxWidth - 10 * (count - 1)) / count;
                return Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    SizedBox(
                      width: width,
                      child: _Fact(
                        label: 'Consumo da casa',
                        value: kwhNumber(n.consumptionKwh),
                        unit: 'kWh',
                        hint: n.averageW == null
                            ? ''
                            : 'média de ${wattsText(n.averageW)}',
                      ),
                    ),
                    SizedBox(
                      width: width,
                      child: _Fact(
                        label: 'Veio da bateria',
                        value: kwhNumber(n.batteryKwh),
                        unit: 'kWh',
                        hint: 'o resto veio da rede',
                      ),
                    ),
                    if (three)
                      SizedBox(
                        width: width,
                        child: _Fact(
                          label: 'Leituras recebidas',
                          value: wholeText(n.coveragePercent),
                          unit: '%',
                          hint: 'o consumo real pode ser maior',
                        ),
                      ),
                  ],
                );
              },
            ),
            if (n.message != null) ...[
              const SizedBox(height: 8),
              Text(
                n.message!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

int _hourOf(NightBlock n, int k, int offset) {
  for (final hour in n.hours) {
    if (((hour.startEpoch - n.startEpoch) / 3600).round() == k) {
      return hour.hour;
    }
  }
  final p = DateTime.fromMillisecondsSinceEpoch(
    (n.startEpoch + k * 3600) * 1000,
    isUtc: true,
  ).add(Duration(minutes: offset));
  return p.hour;
}

String _nightSentence(
  NightBlock n,
  NightHour? hour,
  int index,
  int nowEpoch,
  int offset,
) {
  final t = n.startEpoch + index * 3600;
  if (hour == null) {
    return '${dayClockText(t, nowEpoch, offset)}: essa hora ainda não chegou';
  }
  return 'Das ${hour.hour}h às ${(hour.hour + 1) % 24}h: ${kwhText(hour.kwh)}, '
      'da bateria ${kwhText(hour.batteryKwh)}, da rede ${kwhText(hour.gridKwh)}';
}

class _NightInstant extends StatelessWidget {
  const _NightInstant({
    required this.night,
    required this.hour,
    required this.index,
    required this.nowEpoch,
    required this.offsetMinutes,
    required this.colors,
  });

  final NightBlock night;
  final NightHour? hour;
  final int index;
  final int nowEpoch;
  final int offsetMinutes;
  final BatteryColors colors;

  @override
  Widget build(BuildContext context) {
    final t = night.startEpoch + index * 3600;
    final h = hour;
    if (h == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            dayClockText(t, nowEpoch, offsetMinutes),
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          const ReportChip(text: 'Essa hora ainda não chegou'),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Das ${h.hour}h às ${(h.hour + 1) % 24}h',
          style: const TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.4,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            ReportChip(text: '', value: kwhText(h.kwh)),
            if (h.batteryKwh > 0.005)
              ReportChip(
                text: 'Da bateria',
                value: kwhText(h.batteryKwh),
                color: colors.report.battery,
                ink: colors.report.batteryInk,
              ),
            if (h.gridKwh > 0.005)
              ReportChip(
                text: 'Da rede',
                value: kwhText(h.gridKwh),
                color: colors.report.grid,
                ink: colors.report.gridInk,
              ),
          ],
        ),
      ],
    );
  }
}

// ----------------------------------------------------------------- sources

/// "De onde vêm esses números", folded.
class BatterySources extends StatelessWidget {
  const BatterySources({required this.inverter, super.key});

  final BatteryInverter inverter;

  @override
  Widget build(BuildContext context) {
    if (inverter.sources.isEmpty) {
      return const SizedBox.shrink();
    }
    return ReportOrigin(
      children: [
        for (final item in inverter.sources)
          ReportOriginNote(title: item.title, text: item.text),
      ],
    );
  }
}

// ----------------------------------------------------------------- shared bits

class BatteryTimeAxis extends StatelessWidget {
  const BatteryTimeAxis({
    required this.from,
    required this.to,
    required this.maxLabels,
    required this.offsetMinutes,
    super.key,
  });

  final int from;
  final int to;
  final int maxLabels;
  final int offsetMinutes;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox(
      height: 20,
      width: double.infinity,
      child: CustomPaint(
        painter: TimeAxisPainter(
          from: from,
          to: to,
          maxLabels: maxLabels,
          offsetMinutes: offsetMinutes,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
          textStyle: _small(context),
        ),
      ),
    ),
  );
}

class _InstantBox extends StatelessWidget {
  const _InstantBox({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(
          alpha: theme.brightness == Brightness.dark ? 0.4 : 0.55,
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: child,
    );
  }
}

class _InstantHint extends StatelessWidget {
  const _InstantHint({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title, style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 8),
      const ReportChip(text: 'Toque ou arraste sobre o gráfico.'),
    ],
  );
}

class _LegendBox extends StatelessWidget {
  const _LegendBox({required this.color, required this.label, this.border});

  final Color color;
  final String label;
  final Color? border;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 12,
        height: 12,
        decoration: BoxDecoration(
          color: color,
          border: border == null ? null : Border.all(color: border!),
          borderRadius: BorderRadius.circular(4),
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

class _LegendLine extends StatelessWidget {
  const _LegendLine({
    required this.color,
    required this.label,
    this.dashed = false,
  });

  final Color color;
  final String label;
  final bool dashed;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      SizedBox(
        width: 18,
        height: 3,
        child: dashed
            ? Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (var i = 0; i < 3; i++)
                    Container(width: 4, height: 3, color: color),
                ],
              )
            : DecoratedBox(
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
      ),
      const SizedBox(width: 6),
      Flexible(
        child: Text(
          label,
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ),
    ],
  );
}
