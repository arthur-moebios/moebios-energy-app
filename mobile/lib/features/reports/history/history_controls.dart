import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../common/sun_rest_style.dart';
import '../day/day_style.dart';

/// The choices of the Histórico tab, in the words of the website: the period,
/// the day and how to follow it (only for one chosen day) and the inverter.
class HistoryControls extends StatelessWidget {
  const HistoryControls({
    required this.scale,
    required this.date,
    required this.dateMode,
    required this.inverters,
    required this.inverterId,
    required this.onScale,
    required this.onChooseDate,
    required this.onDateMode,
    required this.onInverter,
    super.key,
    this.updatedText,
  });

  /// hour, date, day, month or year.
  final String scale;
  final DateTime date;

  /// day, battery_cycle or battery_night.
  final String dateMode;
  final List<({int id, String name})> inverters;

  /// Null for the whole plant.
  final int? inverterId;
  final ValueChanged<String> onScale;
  final VoidCallback onChooseDate;
  final ValueChanged<String> onDateMode;
  final ValueChanged<int?> onInverter;

  /// "Atualizado às 19:43 · horário de Brasília" once the answer is here.
  final String? updatedText;

  static const periods = [
    ('hour', 'Últimas 24 horas, hora a hora'),
    ('date', 'Um dia à escolha, hora a hora'),
    ('day', 'Últimos 7 dias, dia a dia'),
    ('month', 'Último ano, mês a mês'),
    ('year', 'Este ano, até agora'),
  ];

  static const modes = [
    ('day', 'Dia inteiro · 0h às 24h'),
    (
      'battery_cycle',
      'Das 16h às 16h do dia seguinte, com a geração das placas',
    ),
    ('battery_night', 'Das 16h às 10h do dia seguinte'),
  ];

  /// The value of "Planta inteira" in the picker.
  static const wholePlant = -1;

  /// The two fields that share a row are a little tighter.
  static const _tightPadding = EdgeInsets.symmetric(
    horizontal: 12,
    vertical: 14,
  );

  /// Whether the longest inverter name fits whole in a field [width] wide.
  bool _nameFits(BuildContext context, double width) {
    final style = Theme.of(context).textTheme.titleMedium ?? const TextStyle();
    var longest = 0.0;
    for (final item in inverters) {
      final painter = TextPainter(
        text: TextSpan(text: item.name, style: style),
        textDirection: TextDirection.ltr,
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      longest = longest < painter.width ? painter.width : longest;
    }
    // 12 of padding on each side and the arrow of the list.
    return longest + 24 + 36 <= width;
  }

  @override
  Widget build(BuildContext context) {
    final colors = SunRestColors.of(context);
    final theme = Theme.of(context);
    final oneDay = scale == 'date';
    final dayField = InkWell(
      key: const ValueKey('history-day'),
      borderRadius: BorderRadius.circular(16),
      onTap: onChooseDate,
      child: InputDecorator(
        decoration: const InputDecoration(
          labelText: 'Dia',
          contentPadding: _tightPadding,
          suffixIcon: Icon(Icons.calendar_month_outlined, size: 20),
          suffixIconConstraints: BoxConstraints(minWidth: 40, minHeight: 36),
        ),
        child: Text(
          DateFormat('dd/MM/yyyy').format(date),
          style: theme.textTheme.bodyLarge,
        ),
      ),
    );
    final inverterField = DropdownButtonFormField<int>(
      key: ValueKey('history-inverter-${inverterId ?? wholePlant}'),
      initialValue: inverterId ?? wholePlant,
      isExpanded: true,
      decoration: const InputDecoration(
        labelText: 'Inversor',
        contentPadding: _tightPadding,
      ),
      items: [
        for (final item in inverters)
          DropdownMenuItem(value: item.id, child: Text(item.name)),
        if (inverters.length > 1)
          const DropdownMenuItem(
            value: wholePlant,
            child: Text('Planta inteira'),
          ),
      ],
      onChanged: (value) {
        if (value != null) {
          onInverter(value == wholePlant ? null : value);
        }
      },
    );
    return ReportCard(
      key: const ValueKey('history-controls'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DropdownButtonFormField<String>(
            key: ValueKey('history-scale-$scale'),
            initialValue: scale,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Período'),
            selectedItemBuilder: (context) => [
              for (final (_, label) in periods)
                Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
            ],
            items: [
              for (final (value, label) in periods)
                DropdownMenuItem(value: value, child: Text(label)),
            ],
            onChanged: (value) {
              if (value != null) {
                onScale(value);
              }
            },
          ),
          const SizedBox(height: 12),
          if (oneDay)
            LayoutBuilder(
              builder: (context, constraints) {
                // Side by side while the longest name fits whole in its half;
                // else the inverter gets a row of its own: a name is never cut.
                final half = (constraints.maxWidth - 10) / 2;
                if (_nameFits(context, half)) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: dayField),
                      const SizedBox(width: 10),
                      Expanded(child: inverterField),
                    ],
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    dayField,
                    const SizedBox(height: 12),
                    inverterField,
                  ],
                );
              },
            )
          else
            inverterField,
          if (oneDay) ...[
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              key: ValueKey('history-mode-$dateMode'),
              initialValue: dateMode,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Como quer acompanhar?',
              ),
              selectedItemBuilder: (context) => [
                for (final (_, label) in modes)
                  Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
              ],
              items: [
                for (final (value, label) in modes)
                  DropdownMenuItem(
                    value: value,
                    child: Text(label, style: const TextStyle(height: 1.25)),
                  ),
              ],
              onChanged: (value) {
                if (value != null) {
                  onDateMode(value);
                }
              },
            ),
          ],
          if (updatedText != null) ...[
            const SizedBox(height: 12),
            Text(
              updatedText!,
              key: const ValueKey('history-updated'),
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 12.5,
                color: colors.muted,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
