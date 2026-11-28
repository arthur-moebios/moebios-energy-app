import 'package:flutter/material.dart';

import '../day/day_style.dart';

/// Which inverter (or, when asked, the whole plant): buttons while every name
/// fits whole in them, else the "Inversor" list. A name is never cut.
class InverterPicker extends StatelessWidget {
  const InverterPicker({
    required this.inverters,
    required this.inverterId,
    required this.onChanged,
    required this.keyPrefix,
    super.key,
    this.wholeOption = false,
    this.semanticsLabel = 'Inversor',
  });

  final List<({int id, String name})> inverters;

  /// The chosen inverter; null is the whole plant (only with [wholeOption]).
  final int? inverterId;
  final ValueChanged<int?> onChanged;

  /// "planning" gives the keys `planning-inverters` (buttons) and
  /// `planning-inverter-<id>` (list).
  final String keyPrefix;

  /// Adds "Planta inteira" after the inverters.
  final bool wholeOption;
  final String semanticsLabel;

  /// The value of "Planta inteira" in the list.
  static const wholePlant = -1;

  @override
  Widget build(BuildContext context) {
    final names = [for (final item in inverters) item.name];
    final labels = [...names, if (wholeOption) 'Planta inteira'];
    return LayoutBuilder(
      builder: (context, constraints) {
        if (ReportSegmented.labelsFit(
          context,
          labels,
          constraints.maxWidth,
          lastFitsContent: wholeOption,
        )) {
          final selected = inverterId == null
              ? names.length
              : inverters
                    .indexWhere((item) => item.id == inverterId)
                    .clamp(0, inverters.length - 1);
          return ReportSegmented(
            key: ValueKey('$keyPrefix-inverters'),
            semanticsLabel: semanticsLabel,
            labels: labels,
            lastFitsContent: wholeOption,
            selected: selected,
            onSelected: (index) => onChanged(
              index >= inverters.length ? null : inverters[index].id,
            ),
          );
        }
        final current =
            inverterId ?? (wholeOption ? wholePlant : inverters.first.id);
        final entries = <(int, String)>[
          for (final item in inverters) (item.id, item.name),
          if (wholeOption) (wholePlant, 'Planta inteira'),
        ];
        return DropdownButtonFormField<int>(
          key: ValueKey('$keyPrefix-inverter-$current'),
          initialValue: current,
          isExpanded: true,
          // Lines as tall as the name needs, in the list and in the field (the
          // "dense" field is one line high).
          itemHeight: null,
          isDense: false,
          decoration: const InputDecoration(labelText: 'Inversor'),
          items: [
            for (final (value, name) in entries)
              DropdownMenuItem(
                value: value,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(name),
                ),
              ),
          ],
          selectedItemBuilder: (context) => [
            for (final (_, name) in entries)
              Align(
                alignment: Alignment.centerLeft,
                child: Text(name, softWrap: true),
              ),
          ],
          onChanged: (value) {
            if (value != null) {
              onChanged(value == wholePlant ? null : value);
            }
          },
        );
      },
    );
  }
}
