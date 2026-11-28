import 'package:flutter/material.dart';

import '../common/sun_rest_style.dart';
import '../day/day_style.dart';
import 'planning_models.dart';

/// The choices of the Planejamento tab, in the words of the website: how many
/// days, which inverter (or the whole plant) and, folded under "Ajustar", the
/// sun hours and the power of one panel.
class PlanningControls extends StatelessWidget {
  const PlanningControls({
    required this.days,
    required this.inverters,
    required this.inverterId,
    required this.dayStartHour,
    required this.dayEndHour,
    required this.panelWatts,
    required this.onDays,
    required this.onInverter,
    required this.onStart,
    required this.onEnd,
    required this.onPanelWatts,
    super.key,
    this.windowsText,
  });

  /// 7, 14 or 30.
  final int days;
  final List<({int id, String name})> inverters;

  /// Null for the whole plant.
  final int? inverterId;
  final int dayStartHour;
  final int dayEndHour;
  final int panelWatts;
  final ValueChanged<int> onDays;
  final ValueChanged<int?> onInverter;
  final ValueChanged<int> onStart;
  final ValueChanged<int> onEnd;
  final ValueChanged<int> onPanelWatts;

  /// The sentence of the hours from the answer that is on the screen; null
  /// while it loads, when the hours being asked for are said instead.
  final String? windowsText;

  /// The value of "Planta inteira" in the list of inverters.
  static const wholePlant = -1;

  static const periods = [7, 14, 30];

  /// The power of one panel the owner can pick (the same list as Simulações).
  static const panelOptions = [460, 500, 550, 600, 650, 700, 715];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = SunRestColors.of(context);
    final whole = inverters.length > 1;
    final names = [for (final item in inverters) item.name];
    final selected = inverterId == null
        ? names.length
        : inverters.indexWhere((item) => item.id == inverterId).clamp(0, 99);
    final options = {...panelOptions, panelWatts}.toList()..sort();
    // The same answer says the hours everywhere on the screen; what is being
    // asked for only speaks while the answer is not here.
    final windows =
        windowsText ??
        windowsSentence(dayStartHour, dayEndHour, dayEndHour, dayStartHour);
    return ReportCard(
      key: const ValueKey('planning-controls'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ReportSegmented(
            key: const ValueKey('planning-days'),
            semanticsLabel: 'Período',
            labels: [for (final d in periods) '$d dias'],
            selected: periods.indexOf(days).clamp(0, periods.length - 1),
            onSelected: (index) => onDays(periods[index]),
          ),
          if (whole) ...[
            const SizedBox(height: 10),
            LayoutBuilder(
              builder: (context, constraints) {
                final labels = [...names, 'Planta inteira'];
                // The buttons when every name fits whole; else the list, as
                // in Histórico: a name is never cut.
                if (ReportSegmented.labelsFit(
                  context,
                  labels,
                  constraints.maxWidth,
                  lastFitsContent: true,
                )) {
                  return ReportSegmented(
                    key: const ValueKey('planning-inverters'),
                    semanticsLabel: 'Inversor',
                    labels: labels,
                    lastFitsContent: true,
                    selected: selected,
                    onSelected: (index) => onInverter(
                      index >= inverters.length ? null : inverters[index].id,
                    ),
                  );
                }
                return DropdownButtonFormField<int>(
                  key: ValueKey(
                    'planning-inverter-${inverterId ?? wholePlant}',
                  ),
                  initialValue: inverterId ?? wholePlant,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Inversor'),
                  items: [
                    for (final item in inverters)
                      DropdownMenuItem(value: item.id, child: Text(item.name)),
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
              },
            ),
          ],
          const SizedBox(height: 10),
          Container(
            decoration: BoxDecoration(
              border: Border.all(color: colors.rule),
              borderRadius: BorderRadius.circular(14),
            ),
            clipBehavior: Clip.antiAlias,
            child: Theme(
              data: theme.copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                key: const ValueKey('planning-adjust'),
                tilePadding: const EdgeInsets.symmetric(horizontal: 14),
                childrenPadding: const EdgeInsets.fromLTRB(14, 2, 14, 14),
                leading: Icon(Icons.tune_rounded, color: colors.muted),
                title: Text(
                  'Ajustar',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                expandedCrossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _labeled(
                          context,
                          'Início das horas de sol',
                          _hours(
                            dayStartHour,
                            List.generate(9, (i) => i + 6),
                            onStart,
                            'planning-start',
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _labeled(
                          context,
                          'Fim das horas de sol',
                          _hours(
                            dayEndHour,
                            List.generate(9, (i) => i + 12),
                            onEnd,
                            'planning-end',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _labeled(
                    context,
                    'Potência de cada placa',
                    DropdownButtonFormField<int>(
                      key: ValueKey('planning-watts-$panelWatts'),
                      initialValue: panelWatts,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        contentPadding: _tightPadding,
                      ),
                      items: [
                        for (final watts in options)
                          DropdownMenuItem(
                            value: watts,
                            child: Text('$watts W'),
                          ),
                      ],
                      onChanged: (value) {
                        if (value != null) {
                          onPanelWatts(value);
                        }
                      },
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Vale também para a aba Simulações.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 12,
                      color: colors.muted,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            windows,
            key: const ValueKey('planning-windows'),
            style: theme.textTheme.bodyMedium?.copyWith(
              fontSize: 13.5,
              color: colors.ink,
            ),
          ),
        ],
      ),
    );
  }

  static const _tightPadding = EdgeInsets.symmetric(
    horizontal: 12,
    vertical: 14,
  );

  /// The question above the field, as on the website.
  Widget _labeled(BuildContext context, String label, Widget field) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: Theme.of(context).textTheme.bodySmall
            ?.copyWith(fontSize: 12.5, color: SunRestColors.of(context).muted),
      ),
      const SizedBox(height: 6),
      field,
    ],
  );

  Widget _hours(
    int value,
    List<int> options,
    ValueChanged<int> onChanged,
    String name,
  ) => DropdownButtonFormField<int>(
    key: ValueKey('$name-$value'),
    initialValue: value,
    isExpanded: true,
    decoration: const InputDecoration(contentPadding: _tightPadding),
    items: [
      for (final hour in options)
        DropdownMenuItem(value: hour, child: Text(hourText(hour))),
    ],
    onChanged: (hour) {
      if (hour != null) {
        onChanged(hour);
      }
    },
  );
}
