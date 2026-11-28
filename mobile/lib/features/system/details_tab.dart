import 'package:flutter/material.dart';

import '../../shared/app_widgets.dart';
import '../../shared/formatters.dart';
import 'equipment_facts.dart';
import 'equipment_tab.dart';
import 'inverter_chooser.dart';
import 'live_card.dart';
import 'registration_card.dart';
import 'settings_card.dart';
import 'system_format.dart';

/// "Detalhes": the readings of the moment and the settings of the inverter
/// (which can be changed here), one inverter at a time; and, for an inverter
/// that only feeds the grid, what it generated.
class DetailsTab extends StatelessWidget {
  const DetailsTab({
    required this.plantId,
    required this.inverters,
    required this.inverterId,
    required this.onInverter,
    required this.gridDevices,
    required this.now,
    super.key,
  });

  final int plantId;
  final List<Map<String, dynamic>> inverters;
  final int? inverterId;
  final ValueChanged<int> onInverter;
  final List<Map<String, dynamic>> gridDevices;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final chosen = inverterId;
    final inverter = chosen == null || inverters.isEmpty
        ? null
        : inverters.firstWhere(
            (item) => '${item['id']}' == '$chosen',
            orElse: () => inverters.first,
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (inverter != null && chosen != null) ...[
          InverterChooser(
            inverters: inverters,
            inverterId: chosen,
            onChanged: onInverter,
          ),
          LiveEquipmentCard(
            inverter: inverter,
            title: inverterDisplayName(inverter),
            now: now,
          ),
          const SizedBox(height: 12),
          RegistrationCard(inverter: inverter),
          if (inverter['battery_config'] is Map ||
              asJsonMaps(inverter['pv_arrays']).isNotEmpty)
            const SizedBox(height: 12),
          InverterSettingsCard(
            plantId: plantId,
            inverterId: chosen,
            inverterName: inverterDisplayName(inverter),
            snapshot: asJsonMap(inverter['settings_snapshot']),
            writeEnabled: inverter['write_enabled'] == true,
            canWrite: inverter['can_write'] == true,
          ),
        ],
        if (gridDevices.isNotEmpty) ...[
          if (inverter != null) const SizedBox(height: 18),
          const SectionHeading('Inversor ligado à rede'),
          for (final device in gridDevices) ...[
            _GridDetails(facts: gridDeviceFacts(device, now)),
            const SizedBox(height: 12),
          ],
        ],
        if (inverter == null && gridDevices.isEmpty)
          const EmptyPanel(
            title: 'Sem inversores nesta planta',
            message: 'Os detalhes aparecem depois que houver um inversor.',
            icon: Icons.electrical_services_outlined,
          ),
      ],
    );
  }
}

class _GridDetails extends StatelessWidget {
  const _GridDetails({required this.facts});

  final GridDeviceFacts facts;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          EquipmentHead(
            name: facts.name,
            subtitle: facts.subtitle,
            photo: facts.photo,
          ),
          const SizedBox(height: 12),
          GridStatsBlock(facts: facts),
        ],
      ),
    ),
  );
}
