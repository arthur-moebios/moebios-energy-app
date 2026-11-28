import 'package:flutter/material.dart';

import '../day/day_style.dart';
import 'average_period.dart';
import 'sun_rest_style.dart';

/// "Período da média": the days the averages of the tab are made from, and,
/// right under it, a notice for each inverter that has less history than the
/// period asked for. The same choice serves Simulações, Planejamento and
/// Modos.
class AveragePeriodSelector extends StatelessWidget {
  const AveragePeriodSelector({
    required this.days,
    required this.onChanged,
    super.key,
    this.notices = const [],
  });

  final int days;
  final ValueChanged<int> onChanged;

  /// "Este inversor tem medição desde 12/10: 47 dias. …", one per inverter.
  final List<String> notices;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = SunRestColors.of(context);
    final options = {...averagePeriodOptions, days}.toList()..sort();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Período da média',
          style: theme.textTheme.bodyMedium?.copyWith(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: colors.ink,
          ),
        ),
        const SizedBox(height: 6),
        DropdownButtonFormField<int>(
          key: ValueKey('average-period-$days'),
          initialValue: days,
          isExpanded: true,
          decoration: const InputDecoration(
            contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 14),
          ),
          items: [
            for (final option in options)
              DropdownMenuItem(
                key: ValueKey('average-period-option-$option'),
                value: option,
                child: Text(averagePeriodLabel(option)),
              ),
          ],
          onChanged: (value) {
            if (value != null) {
              onChanged(value);
            }
          },
        ),
        const SizedBox(height: 6),
        Text(
          'Quantos dias entram na média de consumo e de sol.',
          style: theme.textTheme.bodySmall?.copyWith(
            fontSize: 11.5,
            color: colors.muted,
          ),
        ),
        for (final (index, notice) in notices.indexed) ...[
          const SizedBox(height: 8),
          AverageNotice(key: ValueKey('average-notice-$index'), text: notice),
        ],
      ],
    );
  }
}

/// A calm warning: there is less history than the period asked for.
class AverageNotice extends StatelessWidget {
  const AverageNotice({required this.text, super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = SunRestColors.of(context);
    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: colors.warnSoft,
          border: Border.all(color: colors.warnBorder),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.info_outline_rounded, size: 18, color: colors.warn),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(fontSize: 12.5, height: 1.35, color: colors.ink),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Calculando a média de 6 meses…": the controls stay where they are while a
/// long period is worked out.
class AverageCalculating extends StatelessWidget {
  const AverageCalculating({required this.days, super.key});

  final int days;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = SunRestColors.of(context);
    return Semantics(
      container: true,
      liveRegion: true,
      child: ReportCard(
        key: const ValueKey('average-calculating'),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    averagePeriodCalculating(days),
                    style: theme.textTheme.titleSmall,
                  ),
                  if (days > 7) ...[
                    const SizedBox(height: 3),
                    Text(
                      'Períodos mais longos levam alguns segundos.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.muted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
