import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../shared/app_widgets.dart';
import '../../shared/energy_summary.dart';
import '../../shared/formatters.dart';
import 'system_format.dart';

/// The readings of the moment of one inverter: what the house uses, what the
/// output measures, and (when there is a battery) what it does and how full it
/// is. Nothing here is sent to the equipment.
class LiveEquipmentCard extends StatelessWidget {
  const LiveEquipmentCard({
    required this.inverter,
    required this.title,
    required this.now,
    super.key,
  });

  final Map<String, dynamic> inverter;
  final String title;

  /// The clock of the server, to say how old the reading is.
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final estimate = asJsonMap(inverter['battery_estimate']);
    final live = isLiveInverter(inverter, now);
    final hasBattery = estimate.isNotEmpty || inverter['battery_config'] is Map;
    final batteryFlow = batteryFlowReading(inverter);
    final soc = parseNumber(estimate['soc_percent']);
    final candidate =
        parseNumber(estimate['soc_candidate_percent']) ??
        parseNumber(estimate['soc_main_candidate_percent']);
    final socVerified =
        estimate['soc_candidate_verified'] == true ||
        estimate['soc_source'] == 'verified_bms' ||
        estimate['soc_source'] == 'verified_inverter_register';
    final socLabel = soc != null
        ? '${formatValue(soc, decimals: 0)}% · ${estimate['soc_is_estimate'] == true
              ? 'estimativa'
              : socVerified
              ? 'validada'
              : 'não confirmada'}'
        : candidate != null
        ? '${formatValue(candidate, decimals: 0)}% · em validação'
        : 'Sem indicação confiável';
    final load = parseNumber(inverter['load_percent']);
    final solar = parseNumber(inverter['pv_power']);
    final grid = parseNumber(inverter['grid_voltage']);
    final reading = parseTimestamp(inverter['timestamp']);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Leituras atuais',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: StatusBadge(
                    label: live ? 'Atual' : 'Desatualizado',
                    color: live ? AppTheme.green : AppTheme.orange,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                SmallMetric(
                  'Consumo da casa',
                  formatPower(inverter['ac_output_power']),
                ),
                SmallMetric(
                  'Tensão da saída',
                  formatValue(
                    inverter['ac_output_voltage'],
                    decimals: 1,
                    suffix: ' V',
                  ),
                ),
                if (load != null)
                  SmallMetric(
                    'Uso da capacidade',
                    formatValue(load, decimals: 0, suffix: '%'),
                  ),
                if (solar != null)
                  SmallMetric('Energia das placas', formatPower(solar)),
                if (grid != null && grid > 0)
                  SmallMetric(
                    'Tensão da rede',
                    formatValue(grid, decimals: 1, suffix: ' V'),
                  ),
                if (hasBattery) ...[
                  if (batteryFlow != null) ...[
                    SmallMetric(batteryFlow.label, batteryFlow.value),
                    SmallMetric(batteryFlow.powerLabel, batteryFlow.powerValue),
                  ],
                  SmallMetric('Carga da bateria', socLabel),
                ],
              ],
            ),
            if (inverter['timestamp'] != null) ...[
              const SizedBox(height: 10),
              Text(
                reading == null
                    ? 'Última leitura: horário indisponível'
                    : 'Última leitura: ${sinceText(reading, now)}',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class SmallMetric extends StatelessWidget {
  const SmallMetric(this.label, this.value, {super.key});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minWidth: 120),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerHighest
          .withValues(alpha: 0.55),
      borderRadius: BorderRadius.circular(15),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 3),
        Text(value, style: Theme.of(context).textTheme.titleMedium),
      ],
    ),
  );
}
