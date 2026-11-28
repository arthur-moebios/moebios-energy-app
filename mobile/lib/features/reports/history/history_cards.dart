import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../shared/formatters.dart';
import '../common/sun_rest_style.dart';
import '../day/day_style.dart';
import 'history_charts.dart';
import 'history_models.dart';

/// The blocks of the Histórico tab, top to bottom: the highlight (one big
/// number, the sun hours against the rest of the day), the chart with the
/// numbers of the touched bar, the sun at the plant, and the two folded
/// boxes ("De onde vêm esses números" and the table).

TextStyle _body(BuildContext context, {double size = 13.5, Color? color}) =>
    (Theme.of(context).textTheme.bodyMedium ?? const TextStyle()).copyWith(
      fontSize: size,
      color: color ?? SunRestColors.of(context).muted,
    );

/// A message in place of a block: no inverter with battery, no readings.
class HistoryStateCard extends StatelessWidget {
  const HistoryStateCard({
    required this.title,
    required this.text,
    super.key,
    this.onRetry,
  });

  final String title;
  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = SunRestColors.of(context);
    final theme = Theme.of(context);
    return ReportCard(
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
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
            const SizedBox(height: 6),
            Text(text, textAlign: TextAlign.center, style: _body(context)),
            if (onRetry != null) ...[
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: onRetry,
                child: const Text('Tentar de novo'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ hero

/// The inverter, what the number is, the number, one sentence, the split of
/// the sun hours against the rest of the day.
class HistoryHero extends StatelessWidget {
  const HistoryHero({required this.model, super.key});

  final HistoryModel model;

  @override
  Widget build(BuildContext context) {
    final colors = SunRestColors.of(context);
    final theme = Theme.of(context);
    final per = model.isHourly ? '' : ' por dia';
    final total = model.total;
    final sun = model.sun;
    final rest = model.rest;
    final sum = (sun ?? 0) + (rest ?? 0);
    final aria = total == null
        ? 'Sem consumo medido nesse período.'
        : '${model.title}: ${histKwh(total)} quilowatts-hora$per. '
              'Horas de sol, das ${model.sunText}: ${histKwh(sun)}. '
              'Resto do dia: ${histKwh(rest)}.';
    final sunBox = SunRestBox(
      sun: true,
      value: histKwh(sun),
      unit: 'kWh$per',
      lines: ['das ${model.sunText}'],
    );
    final restBox = SunRestBox(
      sun: false,
      value: histKwh(rest),
      unit: 'kWh$per',
      lines: [model.restWords],
    );
    return ReportCard(
      key: const ValueKey('history-hero'),
      child: Semantics(
        container: true,
        label: aria,
        child: ExcludeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (model.who.isNotEmpty) ...[
                Text(
                  model.who,
                  style: _body(
                    context,
                    size: 12.5,
                    color: colors.muted,
                  ).copyWith(fontWeight: FontWeight.w700, height: 1.2),
                ),
                const SizedBox(height: 4),
              ],
              Text(model.title, style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              BigNumber(value: histKwh(total), unit: 'kWh$per', size: 46),
              const SizedBox(height: 8),
              Text(model.sentence, style: _body(context)),
              const SizedBox(height: 16),
              _SplitBar(sun: sun ?? 0, rest: rest ?? 0, total: sum),
              const SizedBox(height: 12),
              LayoutBuilder(
                builder: (context, constraints) => constraints.maxWidth >= 520
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: sunBox),
                          const SizedBox(width: 10),
                          Expanded(child: restBox),
                        ],
                      )
                    : Column(
                        children: [sunBox, const SizedBox(height: 10), restBox],
                      ),
              ),
              if (model.isCycle) ...[
                const SizedBox(height: 10),
                _PanelsBox(kwh: model.panelsTotal),
              ],
              for (final note in model.notes) ...[
                const SizedBox(height: 10),
                Text(note, style: _body(context, size: 12.5)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SplitBar extends StatelessWidget {
  const _SplitBar({required this.sun, required this.rest, required this.total});

  final double sun;
  final double rest;
  final double total;

  @override
  Widget build(BuildContext context) {
    final colors = SunRestColors.of(context);
    final sunFlex = total > 0 ? (sun / total * 1000).round() : 0;
    final restFlex = total > 0 ? (rest / total * 1000).round() : 0;
    return Container(
      height: 16,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: colors.soft,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        children: [
          if (sunFlex > 0)
            Expanded(
              flex: sunFlex,
              child: ColoredBox(
                color: colors.sun,
                child: const SizedBox.expand(),
              ),
            ),
          if (sunFlex > 0 && restFlex > 0) const SizedBox(width: 3),
          if (restFlex > 0)
            Expanded(
              flex: restFlex,
              child: ColoredBox(
                color: colors.rest,
                child: const SizedBox.expand(),
              ),
            ),
        ],
      ),
    );
  }
}

/// What the panels gave in the 16h–16h window.
class _PanelsBox extends StatelessWidget {
  const _PanelsBox({required this.kwh});

  final double kwh;

  @override
  Widget build(BuildContext context) {
    final colors = SunRestColors.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
      decoration: BoxDecoration(
        color: colors.panelsSoft,
        border: Border.all(color: colors.panelsBorder),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              LegendKey.line(colors.panels),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  'Geração das placas nesse período',
                  style: _body(
                    context,
                    color: colors.ink,
                  ).copyWith(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          BigNumber(value: histKwh(kwh), unit: 'kWh', size: 24, unitSize: 12.5),
        ],
      ),
    );
  }
}

// ----------------------------------------------------------------- chart

/// The chart card: the bars, what the colors mean and, under them, the
/// numbers of the bar that was touched.
class HistoryChartCard extends StatelessWidget {
  const HistoryChartCard({
    required this.model,
    required this.selected,
    required this.onSelect,
    super.key,
  });

  final HistoryModel model;
  final int? selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (!model.hasData) {
      return ReportCard(
        key: const ValueKey('history-chart'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(model.chartTitle, style: theme.textTheme.titleMedium),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
              decoration: BoxDecoration(
                color: SunRestColors.of(context).soft,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                children: [
                  Text(
                    'Ainda não há leituras neste período',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Assim que o inversor enviar leituras, o gráfico aparece aqui.',
                    textAlign: TextAlign.center,
                    style: _body(context),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }
    final colors = SunRestColors.of(context);
    final trimmed = model.trimmedKey;
    return ReportCard(
      key: const ValueKey('history-chart'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(model.chartTitle, style: theme.textTheme.titleMedium),
          const SizedBox(height: 3),
          Text(
            '${model.who.isEmpty ? '' : '${model.who} · '}em kWh',
            style: _body(context, size: 12.5),
          ),
          const SizedBox(height: 14),
          HistoryPlot(model: model, selected: selected, onSelect: onSelect),
          const SizedBox(height: 12),
          Wrap(
            spacing: 14,
            runSpacing: 6,
            children: [
              LegendKey(
                swatch: LegendKey.box(colors.sun),
                label: 'Horas de sol · ${model.sunText}',
              ),
              LegendKey(
                swatch: LegendKey.box(colors.rest),
                label: 'Resto do dia',
              ),
              if (model.isCycle)
                LegendKey(
                  swatch: LegendKey.line(colors.panels),
                  label: 'Geração das placas',
                ),
              if (model.byDay && model.averageTotal != null)
                LegendKey(
                  swatch: LegendKey.line(colors.restInk, dashed: true),
                  label: 'Média por dia',
                ),
              if (model.anyIncomplete)
                LegendKey(
                  swatch: LegendKey.box(colors.rest, hatched: true),
                  label: 'Incompleto',
                ),
            ],
          ),
          if (trimmed != null) ...[
            const SizedBox(height: 10),
            Text(
              'Não há leituras antes de ${monthYear(trimmed)}.',
              style: _body(context, size: 12.5),
            ),
          ],
          const SizedBox(height: 12),
          _Readout(model: model, selected: selected),
        ],
      ),
    );
  }
}

/// The bars. Touch or drag along them to pick one; the figures show below.
class HistoryPlot extends StatelessWidget {
  const HistoryPlot({
    required this.model,
    required this.selected,
    required this.onSelect,
    super.key,
  });

  final HistoryModel model;
  final int? selected;
  final ValueChanged<int> onSelect;

  /// The top of the vertical axis: a round number above the tallest bar.
  double get _max {
    final values = <double>[0.1];
    if (model.isHourly) {
      for (final p in model.hours) {
        values.add(p.kwh ?? 0);
        if (model.isCycle) {
          values.add(p.solar ?? 0);
        }
      }
    } else {
      for (final g in model.groups) {
        values.add(g.total ?? 0);
      }
      if (model.byDay && model.averageTotal != null) {
        values.add(model.averageTotal!);
      }
    }
    return niceMax(values.reduce(math.max));
  }

  int get _count => model.isHourly ? model.hours.length : model.groups.length;

  @override
  Widget build(BuildContext context) {
    final colors = SunRestColors.of(context);
    final style = Theme.of(context).textTheme.bodySmall ?? const TextStyle();
    final count = _count;
    final max = _max;
    final CustomPainter painter = model.isHourly
        ? HistoryHoursPainter(
            model: model,
            colors: colors,
            textStyle: style,
            max: max,
            selected: selected,
          )
        : HistoryGroupsPainter(
            model: model,
            colors: colors,
            textStyle: style,
            max: max,
            selected: selected,
          );
    final unit = model.isHourly ? 'hora' : (model.byDay ? 'dia' : 'mês');
    return Semantics(
      container: true,
      label: model.chartSemantics,
      value: selected == null
          ? 'Nenhum $unit escolhido'
          : _readoutSentence(model, selected!),
      increasedValue: 'Próximo $unit',
      decreasedValue: 'Anterior',
      onIncrease: () => onSelect(math.min(count - 1, (selected ?? -1) + 1)),
      onDecrease: () => onSelect(math.max(0, (selected ?? 1) - 1)),
      child: ExcludeSemantics(
        child: SizedBox(
          key: const ValueKey('history-plot'),
          height: historyPlotHeight,
          width: double.infinity,
          child: LayoutBuilder(
            builder: (context, constraints) {
              void pick(Offset at) =>
                  onSelect(historyBucketAt(at.dx, constraints.maxWidth, count));
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => pick(d.localPosition),
                onHorizontalDragStart: (d) => pick(d.localPosition),
                onHorizontalDragUpdate: (d) => pick(d.localPosition),
                child: CustomPaint(painter: painter),
              );
            },
          ),
        ),
      ),
    );
  }
}

String _readoutSentence(HistoryModel model, int index) {
  if (model.isHourly) {
    if (index >= model.hours.length) {
      return '';
    }
    final p = model.hours[index];
    return '${hourSpan(p.hour)}: ${histKwh(p.kwh)} kWh, ${p.sun ? 'horas de sol' : 'resto do dia'}';
  }
  if (index >= model.groups.length) {
    return '';
  }
  final g = model.groups[index];
  return '${model.byDay ? weekdayDate(g.key) : monthYear(g.key)}: '
      '${histKwh(g.total)} kWh';
}

class _Readout extends StatelessWidget {
  const _Readout({required this.model, required this.selected});

  final HistoryModel model;
  final int? selected;

  @override
  Widget build(BuildContext context) {
    final colors = SunRestColors.of(context);
    final theme = Theme.of(context);
    final unit = model.isHourly ? 'hora' : (model.byDay ? 'dia' : 'mês');
    Widget content;
    final index = selected;
    if (model.isHourly && index != null && index < model.hours.length) {
      final p = model.hours[index];
      final when = model.multiDate
          ? '${dayMonth(p.date)} · ${hourSpan(p.hour)}'
          : hourSpan(p.hour);
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                when,
                style: theme.textTheme.titleMedium?.copyWith(fontSize: 17),
              ),
              p.sun
                  ? ReportPill.sun(context, 'Horas de sol')
                  : ReportPill.rest(context, 'Resto do dia'),
              if (p.state != HourState.ok)
                ReportPill.warn(context, p.stateText),
            ],
          ),
          const SizedBox(height: 9),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              ReportChip(
                text: 'Consumo',
                value: '${histKwh(p.kwh)} kWh',
                color: p.sun ? colors.sun : colors.rest,
                ink: p.sun ? colors.sunInk : colors.restInk,
              ),
              if (model.isCycle)
                ReportChip(
                  text: 'Geração das placas',
                  value: '${histKwh(p.solar)} kWh',
                  color: colors.panels,
                  ink: colors.okInk,
                ),
            ],
          ),
        ],
      );
    } else if (!model.isHourly &&
        index != null &&
        index < model.groups.length) {
      final g = model.groups[index];
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                model.byDay ? weekdayDate(g.key) : monthYear(g.key),
                style: theme.textTheme.titleMedium?.copyWith(fontSize: 17),
              ),
              if (g.state != GroupState.ok)
                ReportPill.warn(context, g.stateText),
            ],
          ),
          const SizedBox(height: 9),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              ReportChip(
                text: 'Horas de sol',
                value: '${histKwh(g.sun)} kWh',
                color: colors.sun,
                ink: colors.sunInk,
              ),
              ReportChip(
                text: 'Resto do dia',
                value: '${histKwh(g.rest)} kWh',
                color: colors.rest,
                ink: colors.restInk,
              ),
              ReportChip(text: 'Total', value: '${histKwh(g.total)} kWh'),
            ],
          ),
        ],
      );
    } else {
      content = Text(
        'Toque ou arraste sobre o gráfico para ver os números de cada $unit.',
        style: _body(context, size: 13),
      );
    }
    return Container(
      key: const ValueKey('history-readout'),
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.soft,
        borderRadius: BorderRadius.circular(16),
      ),
      child: content,
    );
  }
}

// ------------------------------------------------------------- the plant

/// "Sol no local da planta": what the registered panels would give there,
/// from the estimate the server sends (never a measurement).
class HistoryPotentialCard extends StatelessWidget {
  const HistoryPotentialCard({required this.data, super.key});

  final Map<String, dynamic> data;

  /// Whether the answer has anything to show here.
  static bool hasContent(Map<String, dynamic> data) {
    final p = asJsonMap(data['solar_potential']);
    return p['installed_kwp'] != null ||
        p['current_month_generation_kwh_per_kwp_day'] != null ||
        asJsonMap(data['solar_recommendation']).isNotEmpty;
  }

  @override
  Widget build(BuildContext context) {
    final p = asJsonMap(data['solar_potential']);
    final theme = Theme.of(context);
    final month = parseNumber(p['month'])?.round();
    final monthText = month == null || month < 1 || month > 12
        ? ''
        : ' em ${_monthNameOf(month)}';
    final cells = <(String, String, String)>[
      if (p['installed_kwp'] != null)
        (
          'Placas cadastradas, potência total',
          formatValue(p['installed_kwp'], decimals: 2),
          'kW',
        ),
      if (p['estimated_generation_kwh_per_day'] != null)
        (
          'Geração média estimada$monthText',
          formatValue(p['estimated_generation_kwh_per_day'], decimals: 2),
          'kWh por dia',
        ),
      if (p['current_month_generation_kwh_per_kwp_day'] != null)
        (
          'Geração estimada por kW de placa$monthText',
          formatValue(
            p['current_month_generation_kwh_per_kwp_day'],
            decimals: 2,
          ),
          'kWh por dia',
        ),
      (
        'Consumo medido nas horas de sol',
        formatValue(p['observed_average_day_consumption_kwh'], decimals: 2),
        'kWh por dia',
      ),
    ];
    final source = p['resource_source'] != null
        ? '${p['resource_source']}, ${p['resource_period']}. '
        : 'Estimativa pelas horas de sol cadastradas. ';
    return ReportCard(
      key: const ValueKey('history-potential'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Sol no local da planta', style: theme.textTheme.titleMedium),
          const SizedBox(height: 10),
          for (final (label, value, unit) in cells) ...[
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
              decoration: BoxDecoration(
                color: SunRestColors.of(context).soft,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: _body(context, size: 12.5)),
                  const SizedBox(height: 5),
                  BigNumber(value: value, unit: unit, size: 22, unitSize: 12.5),
                ],
              ),
            ),
          ],
          Text(
            '$sourceÉ uma estimativa do que as placas gerariam nesse local, não uma medição do inversor.',
            style: _body(context, size: 12.5),
          ),
        ],
      ),
    );
  }
}

String _monthNameOf(int month) => const [
  'janeiro',
  'fevereiro',
  'março',
  'abril',
  'maio',
  'junho',
  'julho',
  'agosto',
  'setembro',
  'outubro',
  'novembro',
  'dezembro',
][month - 1];

// ----------------------------------------------------------- folded boxes

/// "De onde vêm esses números".
class HistorySources extends StatelessWidget {
  const HistorySources({required this.model, super.key});

  final HistoryModel model;

  @override
  Widget build(BuildContext context) {
    final coverage = model.coverage;
    return ReportFold(
      key: const ValueKey('history-sources'),
      title: 'De onde vêm esses números',
      children: [
        const ReportOriginNote(
          title: 'Consumo',
          text: 'É a energia que a casa pediu ao inversor, lida várias vezes por minuto e somada ao longo do tempo. Quando o inversor fica mais de 90 segundos sem enviar leitura, esse pedaço não entra na conta: ele nunca é preenchido com zero. Por isso um período com leituras faltando pode mostrar um valor menor que o real.',
        ),
        ReportOriginNote(
          title: 'Horas de sol e resto do dia',
          text:
              'As horas de sol são as ${model.sunText}, que você escolhe na aba Planejamento. O resto do dia são todas as outras horas. ${model.isHourly ? 'Cada barra do gráfico é uma hora.' : 'Cada barra junta as horas de sol de um dia e o resto do dia que vem depois, até as ${model.sunStart}h da manhã seguinte.'}',
        ),
        if (coverage != null)
          ReportOriginNote(
            title: 'Leituras recebidas',
            text:
                'Nesse período, chegaram leituras em ${histWhole(coverage)}% do tempo.${coverage >= 95 ? '' : ' O que faltou ficou de fora da soma.'}',
          ),
        if (model.isCycle)
          const ReportOriginNote(
            title: 'Geração das placas',
            text: 'É a energia que entrou pelas placas no inversor, hora a hora. Não é o mesmo que a economia na conta de luz.',
          ),
        if (model.ids.length > 1)
          const ReportOriginNote(
            title: 'Planta inteira',
            text: 'Soma os inversores da planta. Para ver cada inversor separado, escolha o inversor no alto da tela.',
          ),
        const ReportOriginNote(
          title: 'Horário',
          text: 'Todas as horas são de Brasília.',
        ),
      ],
    );
  }
}

/// "Ver todas as horas em tabela" (or days, or months).
class HistoryTable extends StatelessWidget {
  const HistoryTable({required this.model, super.key});

  final HistoryModel model;

  @override
  Widget build(BuildContext context) {
    final colors = SunRestColors.of(context);
    final hourly = model.isHourly;
    final showPanels = hourly && model.hasPanels;
    final title = hourly
        ? 'Ver todas as horas em tabela'
        : model.byDay
        ? 'Ver todos os dias em tabela'
        : 'Ver todos os meses em tabela';
    final heads = hourly
        ? [
            ('Hora', null),
            ('Consumo', 'kWh'),
            if (showPanels) ('Geração das placas', 'kWh'),
          ]
        : [
            (model.byDay ? 'Dia' : 'Mês', null),
            ('Horas de sol', 'kWh'),
            ('Resto do dia', 'kWh'),
            ('Total', 'kWh'),
          ];
    final rows = <List<String>>[];
    final notes = <String>[];
    final tags = <String>[];
    if (hourly) {
      for (final p in model.hours.reversed) {
        final when =
            (model.multiDate ? '${dayMonth(p.date)} · ' : '') +
            hourSpan(p.hour);
        rows.add([
          when,
          p.kwh == null ? '—' : histKwh(p.kwh),
          if (showPanels) p.solar == null ? '—' : histKwh(p.solar),
        ]);
        tags.add(p.sun ? 'Horas de sol' : 'Resto do dia');
        notes.add(p.stateText);
      }
    } else {
      for (final g in model.groups.reversed) {
        rows.add([
          model.byDay
              ? '${dayParts(g.key).weekday} ${dayMonth(g.key)}'
              : '${monthAbbreviation(g.key)} de ${g.key.substring(0, 4)}',
          g.sun == null ? '—' : histKwh(g.sun),
          g.rest == null ? '—' : histKwh(g.rest),
          g.total == null ? '—' : histKwh(g.total),
        ]);
        tags.add('');
        notes.add(g.stateText);
      }
    }
    final style = _body(context, size: 13.5, color: colors.ink);
    return ReportFold(
      key: const ValueKey('history-table'),
      title: title,
      childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final (i, head) in heads.indexed)
                Expanded(
                  flex: i == 0 ? (hourly ? 5 : 3) : 3,
                  child: Padding(
                    padding: EdgeInsets.only(left: i == 0 ? 0 : 6),
                    child: Column(
                      crossAxisAlignment: i == 0
                          ? CrossAxisAlignment.start
                          : CrossAxisAlignment.end,
                      children: [
                        Text(
                          head.$1,
                          textAlign: i == 0 ? TextAlign.start : TextAlign.end,
                          style: _body(
                            context,
                            size: 12,
                            color: colors.muted,
                          ).copyWith(fontWeight: FontWeight.w700, height: 1.2),
                        ),
                        if (head.$2 != null)
                          Text(
                            head.$2!,
                            style: _body(
                              context,
                              size: 11,
                              color: colors.muted,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        for (final (r, row) in rows.indexed)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 9),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: colors.rule)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (i, cell) in row.indexed)
                  Expanded(
                    flex: i == 0 ? (hourly ? 5 : 3) : 3,
                    child: i == 0
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                cell,
                                style: style.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (tags[r].isNotEmpty)
                                Text(
                                  tags[r],
                                  style: _body(
                                    context,
                                    size: 11.5,
                                    color: colors.muted,
                                  ),
                                ),
                              if (notes[r].isNotEmpty)
                                Text(
                                  notes[r],
                                  style: _body(
                                    context,
                                    size: 11.5,
                                    color: colors.warn,
                                  ),
                                ),
                            ],
                          )
                        : Padding(
                            padding: const EdgeInsets.only(left: 6),
                            child: Text(
                              cell,
                              textAlign: TextAlign.end,
                              style: style,
                            ),
                          ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
