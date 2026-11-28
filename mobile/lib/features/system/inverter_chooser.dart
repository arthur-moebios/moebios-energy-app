import 'package:flutter/material.dart';

import '../reports/common/inverter_picker.dart';
import 'system_format.dart';

/// Which inverter "Diagrama" and "Detalhes" show: buttons with the names (the
/// list when a name would not fit whole). With one inverter there is nothing to
/// choose, so nothing is drawn.
class InverterChooser extends StatelessWidget {
  const InverterChooser({
    required this.inverters,
    required this.inverterId,
    required this.onChanged,
    super.key,
  });

  final List<Map<String, dynamic>> inverters;
  final int inverterId;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    if (inverters.length < 2) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: InverterPicker(
        inverters: [
          for (final inverter in inverters)
            (
              id: int.tryParse('${inverter['id']}') ?? 0,
              name: inverterDisplayName(inverter),
            ),
        ],
        inverterId: inverterId,
        keyPrefix: 'system',
        onChanged: (id) {
          if (id != null) {
            onChanged(id);
          }
        },
      ),
    );
  }
}
