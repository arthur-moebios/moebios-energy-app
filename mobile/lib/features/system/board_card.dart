import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../shared/app_widgets.dart';
import '../../shared/formatters.dart';

class DistributionBoardCard extends StatelessWidget {
  const DistributionBoardCard({
    super.key,
    required this.board,
    required this.circuits,
    required this.inverter,
    required this.onTap,
  });

  final Map<String, dynamic> board;
  final List<Map<String, dynamic>> circuits;
  final Map<String, dynamic> inverter;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final voltage = parseNumber(inverter['ac_output_voltage']);
    final title = board['label']?.toString() ?? 'Quadro de distribuição';
    final countLabel = circuits.length == 1
        ? '1 circuito'
        : '${circuits.length} circuitos';

    return Card(
      color: Theme.of(context).colorScheme.surface,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const CircleAvatar(
                    backgroundColor: Color(0xFFFFF1E4),
                    child: Icon(Icons.home_outlined, color: AppTheme.orange),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'Alimentado pela saída do inversor, a que abastece a casa',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right_rounded),
                ],
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  StatusBadge(
                    label: voltage == null
                        ? 'Tensão sem leitura'
                        : '${formatValue(voltage, decimals: 1)} V medidos',
                    color: voltage == null ? AppTheme.orange : AppTheme.green,
                  ),
                  StatusBadge(label: countLabel, color: AppTheme.purple),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                circuits.isEmpty
                    ? 'Cadastre os circuitos para organizar as cargas deste quadro.'
                    : circuits
                          .map((circuit) {
                            final properties = asJsonMap(circuit['properties']);
                            final number = properties['circuit_number']
                                ?.toString();
                            final name =
                                circuit['label']?.toString() ?? 'Circuito';
                            return number == null ? name : '$number · $name';
                          })
                          .join('  •  '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: onTap,
                icon: const Icon(Icons.tune_rounded),
                label: const Text('Editar circuitos'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(46),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ValidationSummary extends StatelessWidget {
  const ValidationSummary({required this.validation, super.key});

  final Map<String, dynamic> validation;

  @override
  Widget build(BuildContext context) {
    final errors = asJsonMaps(validation['errors']);
    final warnings = asJsonMaps(validation['warnings']);
    final items = [...errors, ...warnings];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              validation['status'] == 'valid'
                  ? 'Verificação automática'
                  : 'O que falta confirmar',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 7),
            if (items.isEmpty)
              const Text(
                'O cadastro elétrico está incompleto. A ausência de alertas não significa que a instalação foi aprovada.',
              ),
            ...items
                .take(5)
                .map(
                  (item) => Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          errors.contains(item)
                              ? Icons.error_outline
                              : Icons.info_outline,
                          color: errors.contains(item)
                              ? Theme.of(context).colorScheme.error
                              : AppTheme.orange,
                          size: 18,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            item['message']?.toString() ??
                                'Revisão técnica necessária.',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}
