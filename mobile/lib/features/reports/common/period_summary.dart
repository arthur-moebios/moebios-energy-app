import 'package:flutter/material.dart';

import '../../../shared/formatters.dart';

class PeriodSummary extends StatelessWidget {
  const PeriodSummary({
    required this.color,
    required this.title,
    required this.label,
    required this.period,
    required this.start,
    required this.end,
    super.key,
  });

  final Color color;
  final String title;
  final String label;
  final Map<String, dynamic>? period;
  final int start;
  final int end;

  @override
  Widget build(BuildContext context) {
    final consumption = period == null
        ? null
        : parseNumber(period!['consumption_kwh']);
    final coverage = period == null
        ? null
        : parseNumber(period!['coverage_percent']);
    final complete = period?['complete'] == true;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              color: color,
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 1,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 9),
          Text(
            consumption == null ? '—' : formatEnergy(consumption),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 4),
          Text(
            '${start.toString().padLeft(2, '0')}h–${end.toString().padLeft(2, '0')}h${end <= start ? ' · +1 dia' : ''}',
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 5),
          Text(
            period == null || coverage == null
                ? 'Sem leituras suficientes'
                : 'Leituras em ${formatValue(coverage, decimals: 0)}% do tempo · ${complete ? 'dados completos' : 'dia incompleto'}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
