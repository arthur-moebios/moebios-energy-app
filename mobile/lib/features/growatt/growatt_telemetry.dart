import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../shared/formatters.dart';
import 'growatt_fields.dart';

/// One decoded reading of the inverter, with its label, unit and register.
class GrowattMeasurement {
  const GrowattMeasurement(this.field, this.value);

  final GrowattField field;
  final Object? value;

  String get formatted => field.format(value);
}

/// One raw 16-bit Modbus word, exactly as the inverter reported it.
class GrowattRawRegister {
  const GrowattRawRegister(this.address, this.value);

  final int address;
  final int? value;
}

/// `latest_energy.growatt_telemetry` of a Growatt on-grid inverter.
class GrowattTelemetry {
  const GrowattTelemetry({
    required this.measurements,
    required this.rawRegisters,
  });

  final List<GrowattMeasurement> measurements;
  final List<GrowattRawRegister> rawRegisters;

  /// Returns null when the sample has no decoded measurements.
  static GrowattTelemetry? tryParse(Object? json) {
    final map = asJsonMap(json);
    final values = asJsonMap(map['measurements']);
    if (values.isEmpty) {
      return null;
    }
    final measurements = [
      for (final field in growattTelemetryFields)
        if (values.containsKey(field.key))
          GrowattMeasurement(field, values[field.key]),
    ];
    final raw = <GrowattRawRegister>[];
    void addBlock(int start, Object? block) {
      if (block is! List) {
        return;
      }
      for (var index = 0; index < block.length; index++) {
        final value = block[index];
        raw.add(
          GrowattRawRegister(
            start + index,
            value is num && value == value.truncate() ? value.toInt() : null,
          ),
        );
      }
    }

    addBlock(3000, map['raw_registers']);
    final additional = asJsonMap(map['additional_registers']);
    for (final entry in additional.entries) {
      final start = int.tryParse(entry.key);
      if (start != null) {
        addBlock(start, entry.value);
      }
    }
    return GrowattTelemetry(measurements: measurements, rawRegisters: raw);
  }
}

/// Opens the full list of readings and diagnostics of the inverter.
Future<void> showGrowattTelemetrySheet(
  BuildContext context, {
  required GrowattTelemetry telemetry,
  String? deviceName,
  String? readingLabel,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (context) => DraggableScrollableSheet(
    expand: false,
    initialChildSize: 0.9,
    minChildSize: 0.5,
    maxChildSize: 0.95,
    builder: (context, controller) => GrowattTelemetryList(
      telemetry: telemetry,
      deviceName: deviceName,
      readingLabel: readingLabel,
      controller: controller,
    ),
  ),
);

/// Scrollable body of the telemetry sheet. The raw register list is collapsed
/// until the user opens it, so 100+ rows are not built needlessly.
class GrowattTelemetryList extends StatefulWidget {
  const GrowattTelemetryList({
    required this.telemetry,
    this.deviceName,
    this.readingLabel,
    this.controller,
    super.key,
  });

  final GrowattTelemetry telemetry;
  final String? deviceName;

  /// When these values were read ("26/11 às 17:46"), said on the top: the
  /// numbers below are from that moment, not from now.
  final String? readingLabel;
  final ScrollController? controller;

  @override
  State<GrowattTelemetryList> createState() => _GrowattTelemetryListState();
}

class _GrowattTelemetryListState extends State<GrowattTelemetryList> {
  bool _showRaw = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final telemetry = widget.telemetry;
    final muted = theme.colorScheme.onSurfaceVariant;
    final rawCount = telemetry.rawRegisters.length;

    return CustomScrollView(
      controller: widget.controller,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Todas as medições', style: theme.textTheme.titleLarge),
                if (widget.deviceName != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    widget.deviceName!,
                    style: theme.textTheme.bodyMedium?.copyWith(color: muted),
                  ),
                ],
                if (widget.readingLabel != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    key: const ValueKey('telemetry-reading'),
                    'Valores da leitura de ${widget.readingLabel}',
                    style: theme.textTheme.titleSmall,
                  ),
                ],
                const SizedBox(height: 8),
                Text(
                  '${telemetry.measurements.length} campos lidos do inversor '
                  '($rawCount registradores Modbus, somente leitura). Os '
                  'valores são os informados pelo próprio equipamento. Campos '
                  'de carga, autoconsumo e fluxo para a rede dependem de um '
                  'medidor compatível e não são o consumo validado da casa. '
                  'Códigos sem escala conhecida aparecem como números brutos.',
                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                ),
              ],
            ),
          ),
        ),
        SliverList.separated(
          itemCount: telemetry.measurements.length,
          separatorBuilder: (context, index) =>
              const Divider(height: 1, indent: 20, endIndent: 20),
          itemBuilder: (context, index) {
            final item = telemetry.measurements[index];
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 9),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.field.label,
                          style: theme.textTheme.bodyMedium,
                        ),
                        Text(
                          'Registrador ${item.field.registers}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    item.formatted,
                    textAlign: TextAlign.end,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        if (rawCount > 0) ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
              child: ListTile(
                key: const ValueKey('growatt-raw-toggle'),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                tileColor: AppTheme.purple.withValues(alpha: 0.07),
                leading: const Icon(
                  Icons.memory_rounded,
                  color: AppTheme.purple,
                ),
                title: Text('Valores brutos dos $rawCount registradores'),
                subtitle: const Text(
                  'Palavras Modbus sem conversão de escala.',
                ),
                trailing: Icon(
                  _showRaw
                      ? Icons.expand_less_rounded
                      : Icons.expand_more_rounded,
                ),
                onTap: () => setState(() => _showRaw = !_showRaw),
              ),
            ),
          ),
          if (_showRaw)
            SliverList.builder(
              itemCount: telemetry.rawRegisters.length,
              itemBuilder: (context, index) {
                final register = telemetry.rawRegisters[index];
                return Padding(
                  key: ValueKey('raw-register-${register.address}'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 6,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Registrador ${register.address}',
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                      Text(
                        register.value?.toString() ?? '—',
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontFeatures: const [FontFeature.tabularFigures()],
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
        ],
        const SliverToBoxAdapter(child: SizedBox(height: 28)),
      ],
    );
  }
}
