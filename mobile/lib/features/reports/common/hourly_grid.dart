import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/formatters.dart';

/// Hour-by-hour consumption tiles: the hours inside the solar window in
/// orange, the others in purple.
class HourlyGrid extends StatelessWidget {
  const HourlyGrid({
    required this.hourly,
    required this.dayStartHour,
    required this.dayEndHour,
    super.key,
  });

  final List<Map<String, dynamic>> hourly;
  final int dayStartHour;
  final int dayEndHour;

  @override
  Widget build(BuildContext context) {
    final values = hourly
        .map((entry) => parseNumber(entry['consumption_kwh']) ?? 0)
        .toList();
    final maxValue = values.fold<double>(0, math.max);
    return LayoutBuilder(
      builder: (context, constraints) {
        const spacing = 8.0;
        final columns = constraints.maxWidth > 650 ? 3 : 2;
        final width =
            (constraints.maxWidth - spacing * (columns - 1)) / columns;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: hourly.map((entry) {
            final date = DateTime.tryParse(entry['start']?.toString() ?? '')
                ?.toLocal();
            final hour =
                date?.hour ??
                int.tryParse(
                  entry['label']?.toString().split(':').first ?? '',
                ) ??
                -1;
            final isDay = hour >= dayStartHour && hour < dayEndHour;
            final color = isDay ? AppTheme.orange : AppTheme.purple;
            final consumption = parseNumber(entry['consumption_kwh']);
            final solar = parseNumber(entry['solar_kwh']);
            final coverage = parseNumber(entry['coverage_percent']);
            final ratio = consumption == null || maxValue <= 0
                ? 0.0
                : (consumption / maxValue).clamp(0.0, 1.0);
            return SizedBox(
              width: width,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.075),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            entry['label']?.toString() ?? '—',
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                        Text(
                          consumption == null
                              ? '— kWh'
                              : formatEnergy(consumption),
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: color,
                              ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: LinearProgressIndicator(
                        value: ratio,
                        minHeight: 5,
                        color: color,
                        backgroundColor: color.withValues(alpha: 0.12),
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      'Placas ${solar == null ? '—' : formatEnergy(solar)} · ${coverage == null ? 'sem leituras' : 'leituras em ${formatValue(coverage, decimals: 0)}%'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(fontSize: 10),
                    ),
                  ],
                ),
              ),
            );
          }).toList(),
        );
      },
    );
  }
}
