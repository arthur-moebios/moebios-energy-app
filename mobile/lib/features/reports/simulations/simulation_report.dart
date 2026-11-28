import 'package:flutter/material.dart';

import '../../../shared/app_widgets.dart';
import '../../../shared/formatters.dart';
import '../common/calculation_sheet.dart';
import '../common/hourly_grid.dart';
import '../common/module_estimate.dart';
import '../common/period_summary.dart';
import '../../../core/theme/app_theme.dart';

/// Simulações: the day's scenario with the panels it would take.
class SimulationReport extends StatelessWidget {
  const SimulationReport({
    required this.report,
    required this.summary,
    required this.inverterName,
    required this.selectedDate,
    required this.day,
    required this.night,
    required this.dayKwp,
    required this.rechargeKwp,
    required this.solarScenario,
    required this.hourly,
    required this.dayStartHour,
    required this.dayEndHour,
    required this.moduleWp,
    required this.onModuleWpChanged,
    required this.includeBatteryRecharge,
    required this.onIncludeBatteryRechargeChanged,
    super.key,
  });

  final Map<String, dynamic> report;
  final Map<String, dynamic> summary;
  final String inverterName;
  final String selectedDate;
  final Map<String, dynamic>? day;
  final Map<String, dynamic>? night;
  final double? dayKwp;
  final double? rechargeKwp;
  final Map<String, dynamic> solarScenario;
  final List<Map<String, dynamic>> hourly;
  final int dayStartHour;
  final int dayEndHour;
  final int moduleWp;
  final ValueChanged<int> onModuleWpChanged;
  final bool includeBatteryRecharge;
  final ValueChanged<bool> onIncludeBatteryRechargeChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(inverterName, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 4),
        Text(
          'Cenário baseado no dia ${formatDate(selectedDate)} e nas leituras deste inversor.',
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 12),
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
        const SizedBox(height: 12),
        Card(
          child: SwitchListTile.adaptive(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 4,
            ),
            value: includeBatteryRecharge,
            onChanged: onIncludeBatteryRechargeChanged,
            title: const Text('Incluir recarga da bateria'),
            subtitle: const Text(
              'Considerar a energia necessária para recarregar o banco de 10% a 100%.',
            ),
            secondary: const Icon(Icons.battery_charging_full_rounded),
          ),
        ),
        const SizedBox(height: 10),
        SimulationCard(
          dayKwp: dayKwp,
          rechargeKwp: rechargeKwp,
          moduleWp: moduleWp,
          onModuleWpChanged: onModuleWpChanged,
          includeBatteryRecharge: includeBatteryRecharge,
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () => showCalculation(
            context,
            selectedDate: selectedDate,
            report: report,
            summary: summary,
            day: day,
            night: night,
            solarScenario: solarScenario,
          ),
          icon: const Icon(Icons.functions_rounded),
          label: const Text('Abrir memória de cálculo'),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(50),
          ),
        ),
        if (hourly.isNotEmpty) ...[
          const SizedBox(height: 16),
          SectionHeading('Consumo observado, hora a hora'),
          HourlyGrid(
            hourly: hourly,
            dayStartHour: dayStartHour,
            dayEndHour: dayEndHour,
          ),
        ],
        const SizedBox(height: 8),
        Text(
          'Simulação informativa: usa as leituras históricas e o sol médio do local cadastrado. Não é previsão do tempo nem confirmação de compatibilidade elétrica das placas.',
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }
}
