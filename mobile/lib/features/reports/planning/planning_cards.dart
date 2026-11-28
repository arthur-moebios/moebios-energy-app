import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../shared/formatters.dart';
import '../common/average_period.dart';
import '../common/sun_rest_style.dart';
import '../day/day_style.dart';
import '../history/history_models.dart';
import 'planning_charts.dart';
import 'planning_models.dart';

/// The blocks of the Planejamento tab, top to bottom: how much the house
/// consumes (the sun hours against the rest of the day, day by day), how many
/// panels would be enough, the table and where the numbers come from.

TextStyle _body(BuildContext context, {double size = 13.5, Color? color}) =>
    (Theme.of(context).textTheme.bodyMedium ?? const TextStyle()).copyWith(
      fontSize: size,
      color: color ?? SunRestColors.of(context).muted,
    );

/// A message in place of a block.
class PlanningStateCard extends StatelessWidget {
  const PlanningStateCard({required this.title, super.key, this.text});

  final String title;
  final String? text;

  @override
  Widget build(BuildContext context) {
    final colors = SunRestColors.of(context);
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
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (text != null) ...[
              const SizedBox(height: 6),
              Text(text!, textAlign: TextAlign.center, style: _body(context)),
            ],
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ chart

/// "Quanto a casa consome": the two averages, the bars of every day and the
/// numbers of the day that was touched.
class PlanningChartCard extends StatelessWidget {
  const PlanningChartCard({
    required this.model,
    required this.selected,
    required this.onSelect,
    required this.onCalculation,
    super.key,
  });

  final PlanningModel model;

  /// yyyy-MM-dd of the picked day.
  final String? selected;
  final ValueChanged<String> onSelect;
  final ValueChanged<String> onCalculation;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = SunRestColors.of(context);
    if (!model.hasDays) {
      return ReportCard(
        key: const ValueKey('planning-chart'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Quanto a casa consome', style: theme.textTheme.titleMedium),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: colors.soft,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Text(
                'Ainda não há leituras para os dias escolhidos',
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium,
              ),
            ),
          ],
        ),
      );
    }
    String days(int count) =>
        'média de $count ${count == 1 ? 'dia completo' : 'dias completos'}';
    const empty = 'Ainda sem dias completos para a média.';
    return ReportCard(
      key: const ValueKey('planning-chart'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Quanto a casa consome', style: theme.textTheme.titleMedium),
          const SizedBox(height: 3),
          Text(
            '${model.who}, por dia · em kWh',
            style: _body(context, size: 12.5),
          ),
          if (model.chartIsTrimmed) ...[
            const SizedBox(height: 3),
            Text(
              'Os gráficos mostram os últimos $planningChartDays dias; as médias usam os últimos ${averagePeriodLabel(model.analysisDays)}.',
              key: const ValueKey('planning-chart-trimmed'),
              style: _body(context, size: 12.5),
            ),
          ],
          const SizedBox(height: 14),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: SunRestBox(
                    sun: true,
                    value: histKwh(model.sun.kwh),
                    unit: 'kWh',
                    valueSize: 28,
                    emptyText: model.sun.days == 0 ? empty : null,
                    lines: [
                      'das ${model.sunText}',
                      if (model.sun.days > 0) days(model.sun.days),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: SunRestBox(
                    sun: false,
                    value: histKwh(model.rest.kwh),
                    unit: 'kWh',
                    valueSize: 28,
                    emptyText: model.rest.days == 0 ? empty : null,
                    lines: [
                      'das ${model.restText} da manhã seguinte',
                      if (model.rest.days > 0) days(model.rest.days),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          PlanningPlot(model: model, selected: selected, onSelect: onSelect),
          const SizedBox(height: 12),
          Wrap(
            spacing: 14,
            runSpacing: 6,
            children: [
              LegendKey(
                swatch: LegendKey.box(colors.sun),
                label: 'Horas de sol',
              ),
              LegendKey(
                swatch: LegendKey.box(colors.rest),
                label: 'Resto do dia',
              ),
              LegendKey(
                swatch: LegendKey.line(colors.restInk, dashed: true),
                label: 'Média dos dias completos',
              ),
              if (model.anyIncomplete)
                LegendKey(
                  swatch: LegendKey.box(colors.rest, hatched: true),
                  label: 'Dia incompleto',
                ),
            ],
          ),
          const SizedBox(height: 12),
          _PlanningReadout(
            model: model,
            selected: selected,
            onCalculation: onCalculation,
          ),
        ],
      ),
    );
  }
}

/// The bars. Touch or drag along them to pick a day.
class PlanningPlot extends StatelessWidget {
  const PlanningPlot({
    required this.model,
    required this.selected,
    required this.onSelect,
    super.key,
  });

  final PlanningModel model;
  final String? selected;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final colors = SunRestColors.of(context);
    final style = Theme.of(context).textTheme.bodySmall ?? const TextStyle();
    final count = model.days.length;
    final index = selected == null
        ? null
        : model.days.indexWhere((day) => day.date == selected);
    final picked = index == null || index < 0 ? null : index;
    final avgSun = histKwh(model.sun.kwh);
    final avgRest = histKwh(model.rest.kwh);
    return Semantics(
      container: true,
      label:
          'Consumo por dia, em kWh, dos últimos $count dias. Média das horas de sol $avgSun kWh; média do resto do dia $avgRest kWh.',
      value: picked == null
          ? 'Nenhum dia escolhido'
          : _sentence(model.days[picked]),
      increasedValue: 'Próximo dia',
      decreasedValue: 'Dia anterior',
      onIncrease: () =>
          onSelect(model.days[math.min(count - 1, (picked ?? -1) + 1)].date),
      onDecrease: () =>
          onSelect(model.days[math.max(0, (picked ?? 1) - 1)].date),
      child: ExcludeSemantics(
        child: SizedBox(
          key: const ValueKey('planning-plot'),
          height: planningPlotHeight,
          width: double.infinity,
          child: LayoutBuilder(
            builder: (context, constraints) {
              void pick(Offset at) => onSelect(
                model
                    .days[planningBucketAt(at.dx, constraints.maxWidth, count)]
                    .date,
              );
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => pick(d.localPosition),
                onHorizontalDragStart: (d) => pick(d.localPosition),
                onHorizontalDragUpdate: (d) => pick(d.localPosition),
                child: CustomPaint(
                  painter: PlanningBarsPainter(
                    model: model,
                    colors: colors,
                    textStyle: style,
                    max: planningAxisMax(model),
                    selected: picked,
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  static String _sentence(PlanningDay day) =>
      '${weekdayDate(day.date)}: horas de sol ${histKwh(day.sun.kwh)} kWh, resto do dia ${histKwh(day.rest.kwh)} kWh';
}

class _PlanningReadout extends StatelessWidget {
  const _PlanningReadout({
    required this.model,
    required this.selected,
    required this.onCalculation,
  });

  final PlanningModel model;
  final String? selected;
  final ValueChanged<String> onCalculation;

  @override
  Widget build(BuildContext context) {
    final colors = SunRestColors.of(context);
    final theme = Theme.of(context);
    final day = model.dayOf(selected);
    Widget content;
    if (day == null) {
      content = Text(
        'Toque ou arraste sobre o gráfico para ver os números de cada dia.',
        style: _body(context, size: 13),
      );
    } else {
      final sunQuality = day.sun.quality;
      final restQuality = day.rest.quality;
      final incomplete = !day.isFinal;
      final why = [
        if (!sunQuality.ok) 'Horas de sol: ${sunQuality.text}',
        if (!restQuality.ok) 'Resto do dia: ${restQuality.text}',
      ].join(' · ');
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                weekdayDate(day.date),
                style: theme.textTheme.titleMedium?.copyWith(fontSize: 17),
              ),
              incomplete
                  ? ReportPill.warn(context, 'dia incompleto')
                  : ReportPill.ok(context, 'dados completos'),
            ],
          ),
          const SizedBox(height: 9),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              ReportChip(
                text: 'Horas de sol',
                value: '${histKwh(day.sun.kwh)} kWh',
                color: colors.sun,
                ink: colors.sunInk,
              ),
              ReportChip(
                text: 'Resto do dia',
                value: '${histKwh(day.rest.kwh)} kWh',
                color: colors.rest,
                ink: colors.restInk,
              ),
            ],
          ),
          if (incomplete) ...[
            const SizedBox(height: 8),
            Text(
              '$why. Fica de fora das médias.',
              style: _body(context, size: 12.5),
            ),
          ],
          if (!model.plant)
            TextButton(
              key: const ValueKey('planning-calc-link'),
              onPressed: () => onCalculation(day.date),
              style: TextButton.styleFrom(
                minimumSize: const Size(44, 44),
                padding: const EdgeInsets.only(right: 8),
                alignment: Alignment.centerLeft,
                foregroundColor: theme.colorScheme.primary,
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Ver cálculos',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                  Icon(Icons.chevron_right_rounded, size: 20),
                ],
              ),
            ),
        ],
      );
    }
    return Container(
      key: const ValueKey('planning-readout'),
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

// ----------------------------------------------------------------- panels

/// A row of panels: filled for the consumption, pale for the battery too.
class PanelRow extends StatelessWidget {
  const PanelRow({required this.need, super.key});

  final PanelNeed need;

  @override
  Widget build(BuildContext context) {
    final colors = SunRestColors.of(context);
    final first = need.forConsumption ?? 0;
    final total = math.max(first, need.withRecharge ?? 0);
    final shown = math.min(total, 14);
    final label = [
      if (need.forConsumption != null) '${need.forConsumption} para o consumo',
      if (need.withRecharge != null)
        '${need.withRecharge} com a recarga da bateria',
    ].join(', ');
    return Semantics(
      container: true,
      label: label,
      child: ExcludeSemantics(
        child: Wrap(
          key: const ValueKey('planning-panel-row'),
          spacing: 7,
          runSpacing: 7,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (var i = 0; i < shown; i++)
              CustomPaint(
                size: const Size(28, 40),
                painter: PanelIconPainter(solid: i < first, colors: colors),
              ),
            if (total > shown)
              Text(
                '+${total - shown}',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: colors.sunInk,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _NeedItem extends StatelessWidget {
  const _NeedItem({
    required this.solid,
    required this.headline,
    required this.text,
  });

  final bool solid;
  final String headline;
  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = SunRestColors.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 16,
          height: 22,
          margin: const EdgeInsets.only(top: 2),
          decoration: BoxDecoration(
            color: solid ? colors.sun : colors.sun.withValues(alpha: 0.18),
            border: Border.all(
              color: solid ? colors.sunInk : colors.sun,
              width: 1.5,
            ),
            borderRadius: BorderRadius.circular(4),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                headline,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontSize: 19,
                  letterSpacing: -0.3,
                  height: 1.25,
                  color: colors.ink,
                ),
              ),
              const SizedBox(height: 2),
              Text(text, style: _body(context, size: 12.5)),
            ],
          ),
        ),
      ],
    );
  }
}

/// The lines that say how many panels: "2 placas de 710 W".
class PanelNeedList extends StatelessWidget {
  const PanelNeedList({
    required this.need,
    required this.panelWatts,
    super.key,
    this.fullText,
  });

  final PanelNeed need;
  final int? panelWatts;

  /// What to say for the case with the battery when it is not "N placas".
  final String? fullText;

  @override
  Widget build(BuildContext context) {
    final of = panelWatts == null ? '' : ' de ${histWhole(panelWatts!)} W';
    final first = need.forConsumption;
    final second = need.withRecharge;
    final full =
        fullText ?? (second == null ? null : '$second ${panelUnit(second)}$of');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (first != null)
          _NeedItem(
            solid: true,
            headline: '$first ${panelUnit(first)}$of',
            text: 'só para o consumo das horas de sol',
          ),
        if (first != null && full != null) const SizedBox(height: 10),
        if (full != null)
          _NeedItem(
            solid: false,
            headline: full,
            text: 'para o consumo e para recarregar a bateria',
          ),
      ],
    );
  }
}

/// "Quantas placas dariam conta?" for the picked day.
class PlanningPanelsCard extends StatelessWidget {
  const PlanningPanelsCard({
    required this.model,
    required this.selected,
    super.key,
  });

  final PlanningModel model;
  final String? selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = SunRestColors.of(context);
    Widget head = Text(
      'Quantas placas dariam conta?',
      style: theme.textTheme.titleMedium,
    );
    Widget state(String text) => Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: colors.soft,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(text, textAlign: TextAlign.center, style: _body(context)),
    );
    final day = model.dayOf(selected);
    Widget body;
    if (model.plant) {
      body = state(
        'O cálculo de placas é feito inversor por inversor, cada um com a sua bateria. Escolha um inversor acima para ver.',
      );
    } else if (day == null) {
      body = state('Ainda não há dias com leituras para calcular.');
    } else {
      final need = model.needOf(day);
      final sub =
          'Para ${weekdayDate(day.date)} · placas de ${model.panelWattsText}';
      if (need.isEmpty) {
        body = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 3),
            Text(sub, style: _body(context, size: 12.5)),
            state('Ainda sem dados suficientes para esse dia.'),
          ],
        );
      } else {
        body = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 3),
            Text(sub, style: _body(context, size: 12.5)),
            const SizedBox(height: 14),
            PanelRow(need: need),
            const SizedBox(height: 14),
            PanelNeedList(need: need, panelWatts: model.panelWatts),
            if (need.withRecharge == null) ...[
              const SizedBox(height: 10),
              Text(
                day.scenario['daylight_load_coverage_complete'] == true
                    ? 'Ainda sem dados suficientes para estimar a recarga da bateria.'
                    : 'Aguardando leituras completas das horas de sol para estimar a recarga da bateria.',
                style: _body(context, size: 12.5),
              ),
            ],
          ],
        );
      }
    }
    return ReportCard(
      key: const ValueKey('planning-panels'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [head, body],
      ),
    );
  }
}

// ----------------------------------------------------------- folded boxes

/// "Ver dia a dia": every day with its numbers and the panels. A row opens
/// the calculations of that day.
class PlanningTable extends StatelessWidget {
  const PlanningTable({
    required this.model,
    required this.onCalculation,
    super.key,
  });

  final PlanningModel model;
  final ValueChanged<String> onCalculation;

  static const _flexes = [4, 4, 4, 4];

  @override
  Widget build(BuildContext context) {
    final colors = SunRestColors.of(context);
    final head = _body(
      context,
      size: 12,
      color: colors.muted,
    ).copyWith(fontWeight: FontWeight.w700, height: 1.2);
    final unit = _body(context, size: 11, color: colors.muted);
    Widget header(int i, String title, String? sub) => Expanded(
      flex: _flexes[i],
      child: Column(
        crossAxisAlignment: i == 0
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.end,
        children: [
          Text(
            title,
            style: head,
            textAlign: i == 0 ? TextAlign.start : TextAlign.end,
          ),
          if (sub != null)
            Text(
              sub,
              style: unit,
              textAlign: i == 0 ? TextAlign.start : TextAlign.end,
            ),
        ],
      ),
    );
    final cell = _body(context, size: 13.5, color: colors.ink);
    Widget number(int i, String text, bool done) => Expanded(
      flex: _flexes[i],
      child: Text(
        text,
        textAlign: TextAlign.end,
        style: cell.copyWith(color: done ? colors.ink : colors.muted),
      ),
    );
    return ReportFold(
      key: const ValueKey('planning-table'),
      title: 'Ver dia a dia',
      childrenPadding: const EdgeInsets.fromLTRB(14, 0, 8, 12),
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              header(0, 'Dia', null),
              header(1, 'Horas de sol', 'kWh'),
              header(2, 'Resto do dia', 'kWh'),
              header(3, 'Placas', 'consumo · recarga'),
              const SizedBox(width: 32),
            ],
          ),
        ),
        for (final day in model.days.reversed)
          Semantics(
            button: !model.plant,
            label: model.plant ? null : 'Ver cálculos de ${longDate(day.date)}',
            excludeSemantics: !model.plant,
            child: InkWell(
              key: model.plant ? null : ValueKey('planning-calc-${day.date}'),
              onTap: model.plant ? null : () => onCalculation(day.date),
              child: Container(
                constraints: const BoxConstraints(minHeight: 48),
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: colors.rule)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      flex: _flexes[0],
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              planningShortDay(day.date),
                              style: cell.copyWith(
                                fontWeight: FontWeight.w700,
                                color: day.isFinal ? colors.ink : colors.muted,
                              ),
                            ),
                            if (!day.isFinal)
                              Text(
                                'incompleto',
                                style: _body(
                                  context,
                                  size: 10.5,
                                  color: colors.warn,
                                ).copyWith(fontWeight: FontWeight.w700),
                              ),
                          ],
                        ),
                      ),
                    ),
                    number(1, histKwh(day.sun.kwh), day.isFinal),
                    number(2, histKwh(day.rest.kwh), day.isFinal),
                    number(3, _panels(day), day.isFinal),
                    SizedBox(
                      width: 32,
                      child: model.plant
                          ? null
                          : Icon(
                              Icons.chevron_right_rounded,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  String _panels(PlanningDay day) {
    if (model.plant) {
      return '—';
    }
    final need = model.needOf(day);
    if (need.isEmpty) {
      return '—';
    }
    return '${need.forConsumption ?? '—'} · ${need.withRecharge ?? '—'}';
  }
}

/// "De onde vêm esses números".
class PlanningSources extends StatelessWidget {
  const PlanningSources({
    required this.model,
    required this.selected,
    super.key,
  });

  final PlanningModel model;
  final String? selected;

  @override
  Widget build(BuildContext context) {
    final days = model.analysisDays;
    final first = model.firstDate;
    final last = model.lastDate;
    final day = model.dayOf(selected);
    final scenario = day?.scenario ?? const <String, dynamic>{};
    final solar = model.solar;
    final watts = model.panelWatts;
    final kwpDay = parseNumber(scenario['day_window_minimum_kwp']);
    final kwpFull = parseNumber(scenario['minimum_kwp_with_battery_recharge']);
    final profile = solar['profile_period'];
    final source =
        solar['yield_source']?.toString() ?? 'tabela de sol histórica';
    final dayNote = [
      if (kwpDay != null)
        '${formatValue(kwpDay, decimals: 2)} kW de placas só para o consumo',
      if (kwpFull != null)
        '${formatValue(kwpFull, decimals: 2)} kW de placas com a recarga',
    ];
    return ReportFold(
      key: const ValueKey('planning-sources'),
      title: 'De onde vêm esses números',
      children: [
        ReportOriginNote(
          title: 'Período',
          text:
              'Últimos ${averagePeriodLabel(days)}${first == null ? '' : ' (de ${planningShortDay(first)} a ${planningShortDay(last!)})'}. Cada dia vai das ${hourText(model.sunStart)} até as ${hourText(model.sunStart)} da manhã seguinte: primeiro as horas de sol, depois o resto do dia.',
        ),
        const ReportOriginNote(
          title: 'Quais dias entram nas médias',
          text: 'Só entram os dias que já terminaram e em que chegaram leituras em pelo menos 95% do tempo. Dias incompletos aparecem esmaecidos e ficam de fora das médias.',
        ),
        const ReportOriginNote(
          title: 'Consumo',
          text: 'É a energia que a casa pediu ao inversor, medida a cada leitura. Cada inversor usa só os próprios dados; somente "Planta inteira" soma os inversores, e só no consumo.',
        ),
        if (!model.plant) ...[
          ReportOriginNote(
            title: 'Placas',
            text:
                'Juntamos o consumo medido do dia com o sol médio do local ($source${profile == null ? '' : ', $profile'}). A potência necessária é dividida pela potência de cada placa ($watts W, escolhida em "Ajustar") e arredondada para cima.${dayNote.isEmpty ? '' : ' No dia escolhido: ${dayNote.join(' e ')}.'}',
          ),
          const ReportOriginNote(
            title: 'Recarga da bateria',
            text: 'O sol atende primeiro o consumo e o que sobra recarrega a bateria, que começa na reserva e respeita o limite de carga cadastrado. Só vale para inversores com a bateria validada no cadastro.',
          ),
          const ReportOriginNote(
            title: 'É um mínimo',
            text: 'O carregador solar foi tratado como perfeito e a conta não é previsão do tempo; por isso o número de placas é o mínimo possível, não uma garantia.',
          ),
        ],
      ],
    );
  }
}
