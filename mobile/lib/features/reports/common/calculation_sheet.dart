import 'package:flutter/material.dart';

import '../../../shared/formatters.dart';

/// The "memória de cálculo" sheet of Planejamento and Simulações.
Future<void> showCalculation(
  BuildContext context, {
  required String selectedDate,
  required Map<String, dynamic> report,
  required Map<String, dynamic> summary,
  required Map<String, dynamic>? day,
  required Map<String, dynamic>? night,
  required Map<String, dynamic> solarScenario,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (context) {
    final battery = asJsonMap(summary['battery']);
    final solar = asJsonMap(summary['solar']);
    return SafeArea(
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.78,
        maxChildSize: 0.94,
        builder: (context, scrollController) => ListView(
          controller: scrollController,
          padding: const EdgeInsets.fromLTRB(22, 8, 22, 28),
          children: [
            Text(
              'De onde vêm os números',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 6),
            Text(
              '${formatDate(selectedDate)} · ${summary['name'] ?? 'Inversor'}',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 18),
            CalculationLine(label: 'Consumo nas horas de sol', period: day),
            const SizedBox(height: 8),
            CalculationLine(label: 'Consumo no resto do dia', period: night),
            const SizedBox(height: 16),
            Text(
              'Banco de baterias',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            FactLine('Energia nominal', formatEnergy(battery['nominal_kwh'])),
            FactLine(
              'Energia utilizável cadastrada',
              formatEnergy(battery['usable_kwh']),
            ),
            FactLine(
              'Energia para recarga de 10% a 100%',
              formatEnergy(battery['recharge_10_to_100_dc_kwh']),
            ),
            FactLine(
              'Reserva mínima',
              formatValue(
                battery['reserve_soc_percent_used'],
                decimals: 0,
                suffix: '%',
              ),
            ),
            FactLine(
              'Limite de carga do inversor',
              formatValue(
                battery['charge_current_limit_a'],
                decimals: 0,
                suffix: ' A',
              ),
            ),
            FactLine(
              'Potência de carga permitida',
              formatValue(
                battery['charge_power_limit_kw'],
                decimals: 2,
                suffix: ' kW',
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Cenário solar',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            FactLine(
              'Sol médio por dia usado',
              formatValue(
                solar['yield_kwh_per_kwp_day'],
                decimals: 2,
                suffix: ' kWh por kW de placas por dia',
              ),
            ),
            FactLine(
              'Geração por kW de placas nas horas de sol',
              formatValue(
                solarScenario['day_window_yield_kwh_per_kwp'],
                decimals: 2,
                suffix: ' kWh por kW de placas',
              ),
            ),
            FactLine(
              'Consumo nas horas de sol',
              formatEnergy(solarScenario['daylight_consumption_kwh']),
            ),
            FactLine(
              'Origem do perfil solar',
              _solarSource(solar['yield_source']),
            ),
            const SizedBox(height: 16),
            Text(
              'Medição e limitações',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            const Text(
              'O relatório soma a energia lida a cada medição e deixa de fora os intervalos em que o inversor ficou sem enviar leitura.',
            ),
            const SizedBox(height: 8),
            const Text(
              'As placas calculadas são um cenário de dimensionamento. A geração real varia com clima, sombra, orientação, inclinação e instalação elétrica.',
            ),
          ],
        ),
      ),
    );
  },
);

String _solarSource(Object? value) => switch (value?.toString()) {
  'pv_profile' => 'Perfil solar histórico',
  'location_estimate' => 'Estimativa pela localização cadastrada',
  'installed_arrays' => 'Placas cadastradas',
  _ => 'Sem fonte solar suficiente',
};

class CalculationLine extends StatelessWidget {
  const CalculationLine({required this.label, required this.period, super.key});

  final String label;
  final Map<String, dynamic>? period;

  @override
  Widget build(BuildContext context) => FactLine(
    label,
    period == null || parseNumber(period!['consumption_kwh']) == null
        ? 'Sem leitura suficiente'
        : '${formatEnergy(period!['consumption_kwh'])} · leituras em ${formatValue(period!['coverage_percent'], decimals: 0)}% do tempo',
  );
}

class FactLine extends StatelessWidget {
  const FactLine(this.label, this.value, {super.key});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(label, style: Theme.of(context).textTheme.bodyMedium),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
      ],
    ),
  );
}
