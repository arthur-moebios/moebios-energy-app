import 'package:flutter/material.dart';

import '../../shared/formatters.dart';
import 'battery_sheet.dart';
import 'identity_sheet.dart';
import 'pv_arrays_sheet.dart';
import 'registration_form.dart';
import 'registration_widgets.dart';
import 'system_format.dart';

/// What can be registered for an inverter in "Equipamentos".
enum RegistrationKind { panels, battery, identity }

/// Opens the sheet of [kind] for one inverter, as the dashboard describes it.
/// The sheet saves, reloads the dashboard and closes itself; then this says so
/// in one sentence, or, when the wiring of the batteries is not confirmed,
/// in a box that stays until "Entendi".
Future<void> openRegistration(
  BuildContext context, {
  required RegistrationKind kind,
  required int plantId,
  required Map<String, dynamic> inverter,
  required List<BatteryModelOption> batteryModels,
}) {
  final inverterId = int.tryParse('${inverter['id']}') ?? 0;
  final name = inverterDisplayName(inverter);
  final Widget sheet = switch (kind) {
    RegistrationKind.panels => PvArraysSheet(
      plantId: plantId,
      inverterId: inverterId,
      inverterName: name,
      arrays: asJsonMaps(inverter['pv_arrays']),
    ),
    RegistrationKind.battery => BatterySheet(
      plantId: plantId,
      inverterId: inverterId,
      inverterName: name,
      config: inverter['battery_config'] is Map
          ? asJsonMap(inverter['battery_config'])
          : null,
      models: batteryModels,
    ),
    RegistrationKind.identity => IdentitySheet(
      plantId: plantId,
      inverterId: inverterId,
      inverterName: name,
      originalName: inverter['name']?.toString().trim().isNotEmpty == true
          ? inverter['name'].toString().trim()
          : 'Inversor',
      inverter: inverter,
    ),
  };
  return _show(context, sheet);
}

Future<void> _show(BuildContext context, Widget sheet) async {
  // The sheet is not dragged down: it asks before it lets go of what was
  // typed (back, tap outside, the close button, a pull on its top).
  final saved = await showModalBottomSheet<RegistrationSaved>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    enableDrag: false,
    builder: (context) => sheet,
  );
  if (saved == null || !context.mounted) {
    return;
  }
  final wiring = saved.wiring;
  if (wiring == null) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(saved.done)));
    return;
  }
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (context) => WiringDialog(wiring: wiring),
  );
}

/// What is said after the battery is saved and the app will not calculate how
/// long it lasts yet ("Bateria salva, mas falta conferir a ligação", or
/// "Bateria salva" for a model that is not in the list): why, in words of the
/// house, and what it costs. It stays until "Entendi".
class WiringDialog extends StatelessWidget {
  const WiringDialog({required this.wiring, super.key});

  final WiringNotice wiring;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      key: const ValueKey('wiring-dialog'),
      title: Text(wiring.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (wiring.intro != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(wiring.intro!, style: theme.textTheme.bodyMedium),
              ),
            for (final reason in wiring.reasons)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 1, right: 8),
                      child: Icon(Icons.info_outline_rounded, size: 18),
                    ),
                    Expanded(
                      child: Text(reason, style: theme.textTheme.bodyMedium),
                    ),
                  ],
                ),
              ),
            if (wiring.consequence != null) ...[
              const SizedBox(height: 4),
              Text(
                wiring.consequence!,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        FilledButton(
          key: const ValueKey('wiring-ok'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Entendi'),
        ),
      ],
    );
  }
}
