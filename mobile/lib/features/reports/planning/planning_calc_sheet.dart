import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../shared/formatters.dart';
import '../common/sun_rest_style.dart';
import '../history/history_models.dart';
import 'planning_cards.dart';
import 'planning_models.dart';

/// "Ver cálculos": how the numbers of one day of one inverter were reached,
/// from the consumption measured to the panels and the battery recharge.
Future<void> showPlanningCalculation(
  BuildContext context, {
  required PlanningModel model,
  required PlanningDay day,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (context) => SafeArea(
    child: DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.86,
      maxChildSize: 0.96,
      builder: (context, controller) =>
          PlanningCalculation(model: model, day: day, controller: controller),
    ),
  ),
);

final _one = NumberFormat.decimalPatternDigits(
  locale: 'pt_BR',
  decimalDigits: 1,
);

/// The content of the sheet.
class PlanningCalculation extends StatelessWidget {
  const PlanningCalculation({
    required this.model,
    required this.day,
    super.key,
    this.controller,
  });

  final PlanningModel model;
  final PlanningDay day;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = SunRestColors.of(context);
    final scenario = day.scenario;
    final battery = model.battery;
    final solar = model.solar;
    final need = model.needOf(day);
    final watts = model.panelWatts;
    final of = ' de ${histWhole(watts)} W';
    final fullText = scenario['daylight_load_coverage_complete'] == true
        ? (need.withRecharge == null
              ? 'Não foi possível concluir a conta com as leituras e os limites disponíveis'
              : '${need.withRecharge} ${panelUnit(need.withRecharge!)}$of${scenario['charge_current_limit_known'] == true ? '' : ' (mínimo de energia; o limite máximo de carga não está documentado)'}')
        : 'Faltam leituras completas nas horas de sol para simular o consumo e a recarga em sequência';
    final kwpDay = parseNumber(scenario['day_window_minimum_kwp']);
    final kwpFull = parseNumber(scenario['minimum_kwp_with_battery_recharge']);
    final source = solar['yield_source']?.toString() ?? 'tabela histórica';
    final period = solar['profile_period'];
    final solarLine = scenario['solar_profile_available'] == true
        ? 'Sol médio do local ($source${period == null ? '' : ', $period'}): ${formatValue(scenario['daylight_yield_kwh_per_kwp'], decimals: 2)} kWh por kW de placas nas horas de luz.'
        : 'Sem a tabela de sol médio para o local deste inversor.';
    final operational = battery['topology_operational'] == true;
    final chargeEfficiency = parseNumber(battery['battery_charge_efficiency']);
    final efficiency = operational
        ? 'Ao entregar a energia da bateria para a casa sobra ${histWhole((parseNumber(battery['dc_ac_efficiency']) ?? 0) * 100)}%; ao carregar a bateria, ${chargeEfficiency == null ? 'o rendimento não está cadastrado e foi tratado como perfeito' : 'sobra ${histWhole(chargeEfficiency * 100)}%'}. O carregador solar não tem rendimento documentado e foi tratado como perfeito.'
        : 'Sem cálculo de rendimento.';
    final title = planningLongDay(day.date);
    return ListView(
      controller: controller,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'CÁLCULOS DO DIA',
                    style: theme.textTheme.labelSmall?.copyWith(
                      letterSpacing: 1.6,
                      fontWeight: FontWeight.w700,
                      color: colors.muted,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    title,
                    key: const ValueKey('planning-calc-title'),
                    style: theme.textTheme.titleLarge?.copyWith(fontSize: 21),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    model.inverter?['name']?.toString() ?? '',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.muted,
                    ),
                  ),
                ],
              ),
            ),
            OutlinedButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Fechar'),
            ),
          ],
        ),
        const SizedBox(height: 18),
        _heading(context, 'Consumo medido'),
        _Part(
          sun: true,
          name: 'Horas de sol',
          range: 'das ${model.sunText}',
          part: day.sun,
        ),
        _Part(
          sun: false,
          name: 'Resto do dia',
          range: 'das ${model.restText} da manhã seguinte',
          part: day.rest,
        ),
        const SizedBox(height: 18),
        _heading(context, 'Placas para esse dia'),
        PanelRow(need: need),
        const SizedBox(height: 12),
        PanelNeedList(need: need, panelWatts: watts, fullText: fullText),
        const SizedBox(height: 18),
        _heading(context, 'Bateria e recarga'),
        if (operational)
          ..._facts(context, day, battery, scenario)
        else
          _Fact(
            label: 'Bateria',
            value: 'Sem cadastro validado da bateria; a recarga não foi calculada e nenhuma capacidade foi presumida.',
          ),
        const SizedBox(height: 18),
        ReportFold(
          key: const ValueKey('planning-calc-method'),
          title: 'Como foi calculado',
          children: [
            Text(
              'A conta junta o consumo medido do dia com o sol médio do local e a posição das placas cadastrada. O sol atende primeiro o consumo e o que sobra recarrega a bateria, que começa na reserva e respeita o limite de carga. Não é previsão do tempo nem projeto elétrico final.',
              style: _para(context),
            ),
            const SizedBox(height: 9),
            Text(
              'Potência de placas: ${kwpDay == null ? 'sem valor para o consumo' : '${formatValue(kwpDay, decimals: 2)} kW de placas só para o consumo'}${kwpFull == null ? '' : ' · ${formatValue(kwpFull, decimals: 2)} kW de placas com a recarga'}. Dividida pela potência de cada placa e arredondada para cima.',
              style: _para(context),
            ),
            const SizedBox(height: 9),
            Text(solarLine, style: _para(context)),
            const SizedBox(height: 9),
            Text(
              '$efficiency Por isso o número de placas é um mínimo.',
              style: _para(context),
            ),
          ],
        ),
      ],
    );
  }

  TextStyle _para(BuildContext context) =>
      (Theme.of(context).textTheme.bodyMedium ?? const TextStyle()).copyWith(
        fontSize: 13,
        height: 1.55,
        color: SunRestColors.of(context).restInk,
      );

  Widget _heading(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(text, style: Theme.of(context).textTheme.titleMedium),
  );

  List<Widget> _facts(
    BuildContext context,
    PlanningDay day,
    Map<String, dynamic> battery,
    Map<String, dynamic> scenario,
  ) {
    final rest = day.rest.kwh;
    final usable = parseNumber(battery['usable_kwh']);
    final within = rest != null && usable != null
        ? (rest <= usable
              ? 'dentro da energia que a bateria entrega'
              : 'acima da energia que a bateria entrega')
        : '';
    final reserveRaw =
        scenario['battery_reserve_soc_percent'] ??
        battery['reserve_soc_percent_used'];
    final reserve = parseNumber(reserveRaw);
    final operator = parseNumber(battery['operator_soc_percent']);
    final limit = parseNumber(scenario['charge_current_limit_a']);
    final sources = [
      for (final item
          in (scenario['charge_current_limit_sources'] as List? ?? const []))
        plainLimitSource('$item'),
    ].join(' + ');
    final effective = parseNumber(battery['effective_capacity_kwh']);
    final pv = parseNumber(scenario['required_battery_recharge_pv_kwh']);
    return [
      _Fact(
        label: 'Bateria cadastrada',
        value:
            '${parseNumber(battery['quantity'])?.round() ?? '—'} × ${battery['model'] ?? '—'} · ${histKwh(parseNumber(battery['nominal_kwh']))} kWh no total',
      ),
      _Fact(
        label: 'Energia que ela entrega',
        value:
            '${histKwh(usable)} kWh${effective == null ? '' : ' (${histKwh(effective)} kWh efetivos estimados)'}',
      ),
      _Fact(
        label: 'Reserva usada na conta',
        value: reserve == null
            ? 'não informada'
            : '${reserve == reserve.roundToDouble() ? histWhole(reserve) : _one.format(reserve)}% (a recarga vai até 100%)',
      ),
      _Fact(
        label: 'Energia para recarregar',
        value:
            '${histKwh(parseNumber(scenario['required_battery_recharge_dc_kwh']))} kWh na bateria${pv == null ? '' : ' · ${histKwh(pv)} kWh vindos das placas'}',
      ),
      _Fact(
        label: 'Nível informado no cadastro',
        value: operator == null
            ? 'não cadastrado'
            : '${histWhole(operator)}% (informado à mão, não medido)',
      ),
      _Fact(
        label: 'Resto do dia × bateria',
        value:
            '${histKwh(rest)} kWh gastos para ${histKwh(usable)} kWh disponíveis${within.isEmpty ? '' : ' · $within'}',
      ),
      _Fact(
        label: 'Limite de carga considerado',
        value: limit == null
            ? 'não informado'
            : '${_one.format(limit)} A (cerca de ${histKwh(parseNumber(scenario['charge_power_limit_kw']))} kW) · ${sources.isEmpty ? 'sem limite documentado' : sources}',
      ),
    ];
  }
}

class _Part extends StatelessWidget {
  const _Part({
    required this.sun,
    required this.name,
    required this.range,
    required this.part,
  });

  final bool sun;
  final String name;
  final String range;
  final PlanningPart part;

  @override
  Widget build(BuildContext context) {
    final colors = SunRestColors.of(context);
    final theme = Theme.of(context);
    final quality = part.quality;
    final accent = sun ? colors.sun : colors.rest;
    final edge = sun ? colors.sunBorder : colors.restBorder;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        border: Border.all(color: edge),
        borderRadius: BorderRadius.circular(14),
      ),
      clipBehavior: Clip.antiAlias,
      child: Container(
        padding: const EdgeInsets.fromLTRB(13, 11, 13, 11),
        decoration: BoxDecoration(
          color: sun ? colors.sunSoft : colors.restSoft,
          border: Border(left: BorderSide(color: accent, width: 4)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: colors.ink,
                        ),
                      ),
                      Text(
                        range,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 12,
                          color: colors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                BigNumber(
                  value: histKwh(part.kwh),
                  unit: 'kWh',
                  size: 22,
                  unitSize: 13,
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              quality.ok
                  ? 'dados completos'
                  : 'dia incompleto: ${quality.text}',
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 12.5,
                fontWeight: quality.ok ? FontWeight.w400 : FontWeight.w700,
                color: quality.ok ? colors.muted : colors.warn,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final colors = SunRestColors.of(context);
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: colors.soft,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              fontSize: 12,
              color: colors.muted,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: colors.ink,
            ),
          ),
        ],
      ),
    );
  }
}
