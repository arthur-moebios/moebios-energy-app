import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/app_widgets.dart';
import '../../../shared/formatters.dart';

/// "Placas para este cenário": modules needed for the day's consumption and,
/// optionally, for the battery recharge too.
class SimulationCard extends StatelessWidget {
  const SimulationCard({
    required this.dayKwp,
    required this.rechargeKwp,
    required this.moduleWp,
    required this.onModuleWpChanged,
    super.key,
    this.includeBatteryRecharge = true,
  });

  final double? dayKwp;
  final double? rechargeKwp;
  final int moduleWp;
  final ValueChanged<int> onModuleWpChanged;
  final bool includeBatteryRecharge;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Placas para este cenário',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              DropdownButton<int>(
                value: moduleWp,
                underline: const SizedBox.shrink(),
                items: const [460, 500, 550, 600, 650, 700, 715]
                    .map(
                      (wp) => DropdownMenuItem(value: wp, child: Text('$wp W')),
                    )
                    .toList(),
                onChanged: (value) {
                  if (value != null) {
                    onModuleWpChanged(value);
                  }
                },
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Estimativa do inversor selecionado · placas inteiras',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 14),
          ModuleEstimate(
            label: 'Para o consumo do dia',
            kwp: dayKwp,
            moduleWp: moduleWp,
            color: AppTheme.orange,
          ),
          if (includeBatteryRecharge) ...[
            const SizedBox(height: 10),
            ModuleEstimate(
              label: 'Com recarga da bateria',
              kwp: rechargeKwp,
              moduleWp: moduleWp,
              color: AppTheme.purple,
            ),
          ] else ...[
            const SizedBox(height: 10),
            const StatusBadge(
              label: 'Recarga da bateria fora desta simulação',
              color: AppTheme.purple,
            ),
          ],
          const SizedBox(height: 12),
          const Text(
            'Estimativa: usa o consumo medido, o sol médio do local, os limites de carga cadastrados e o rendimento configurado. Não é previsão do tempo.',
          ),
        ],
      ),
    ),
  );
}

class ModuleEstimate extends StatelessWidget {
  const ModuleEstimate({
    required this.label,
    required this.kwp,
    required this.moduleWp,
    required this.color,
    super.key,
  });

  final String label;
  final double? kwp;
  final int moduleWp;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final quantity = requiredModuleCount(kwp, moduleWp);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(15),
      ),
      child: Row(
        children: [
          Icon(Icons.solar_power_rounded, color: color, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: 3),
                Text(
                  kwp == null
                      ? 'Sem dados suficientes'
                      : '${formatValue(kwp, decimals: 2)} kW de placas',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ],
            ),
          ),
          if (quantity != null)
            Text(
              '$quantity × $moduleWp W',
              textAlign: TextAlign.end,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
        ],
      ),
    );
  }
}
