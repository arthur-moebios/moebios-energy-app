import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/app_widgets.dart';
import '../../../shared/formatters.dart';
import '../common/period_summary.dart';

/// Bateria: the battery of the chosen inverter, with the cycle simulation.
class BatteryReport extends StatelessWidget {
  const BatteryReport({
    required this.report,
    required this.inverter,
    required this.inverterName,
    required this.dayStartHour,
    required this.dayEndHour,
    super.key,
  });

  final Map<String, dynamic> report;
  final Map<String, dynamic> inverter;
  final String inverterName;
  final int dayStartHour;
  final int dayEndHour;

  @override
  Widget build(BuildContext context) {
    final autonomy =
        asJsonMaps(report['autonomy'])
            .where((item) => '${item['inverter_id']}' == '${inverter['id']}')
            .firstOrNull ??
        <String, dynamic>{};
    final selectedCycle = asJsonMap(autonomy['selected_cycle']);
    final cycleScenario = asJsonMap(selectedCycle['battery_scenario']);
    final dailyPeriods = asJsonMaps(report['periods']);
    final day = dailyPeriods
        .where((item) => item['period'] == 'day')
        .firstOrNull;
    final night = dailyPeriods
        .where((item) => item['period'] == 'night')
        .firstOrNull;
    final selectedNightKwh =
        parseNumber(selectedCycle['night_consumption_kwh']) ??
        parseNumber(night?['consumption_kwh']);
    final selectedCoverage =
        parseNumber(selectedCycle['night_coverage_percent']) ??
        parseNumber(night?['coverage_percent']);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(inverterName, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 12),
        SectionHeading('Consumo no período escolhido'),
        Row(
          children: [
            Expanded(
              child: PeriodSummary(
                color: AppTheme.orange,
                title: 'HORAS DE SOL',
                label: 'Consumo medido',
                period: day,
                start: dayStartHour,
                end: dayEndHour,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: PeriodSummary(
                color: AppTheme.purple,
                title: 'RESTO DO DIA',
                label: 'Consumo medido',
                period: night,
                start: dayEndHour,
                end: dayStartHour,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const StatusBadge(
                  label: 'Simulação com bateria cheia às 16h',
                  color: AppTheme.purple,
                ),
                const SizedBox(height: 10),
                Text(
                  selectedNightKwh == null
                      ? 'Sem leituras suficientes para simular este período.'
                      : 'Consumo observado: ${formatEnergy(selectedNightKwh)}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  cycleScenario['autonomy_from_full_hours'] == null
                      ? 'A autonomia depende de leituras suficientes, da bateria validada no cadastro e de dados da bateria.'
                      : 'Autonomia estimada: ${formatValue(cycleScenario['autonomy_from_full_hours'], decimals: 1)} h · leituras em ${formatValue(selectedCoverage, decimals: 0)}% do tempo.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
