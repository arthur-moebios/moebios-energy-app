import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/theme/app_theme.dart';
import '../../shared/app_widgets.dart';
import '../../shared/formatters.dart';
import '../../shared/on_grid_energy_flow.dart';
import '../growatt/growatt_telemetry.dart';

/// What the app knows about the last sample of one Growatt on-grid inverter,
/// read from `generation_devices[].latest_energy`.
///
/// Mirrors the web card: a local Modbus sample is "recent" for 150 s; a
/// ShineServer sample for 15 min, and only when the portal says it is online.
class OnGridReading {
  const OnGridReading({
    required this.isLocal,
    required this.updatedAt,
    required this.ageSeconds,
    required this.isRecent,
    required this.isStale,
    required this.energy,
  });

  final bool isLocal;

  /// Local sample: `captured_at`. Portal sample: `device_updated_at`.
  final DateTime? updatedAt;
  final double? ageSeconds;

  /// Recent enough to draw moving energy.
  final bool isRecent;

  /// Too old (or reported offline) to call the data "atualizado".
  final bool isStale;
  final Map<String, dynamic> energy;

  double? get acPowerW => parseNumber(energy['ac_power_w']);
  double? get pvInputPowerW => parseNumber(energy['pv_input_power_w']);

  static const double _localRecentSeconds = 150;
  static const double _portalRecentSeconds = 900;

  /// [now] defaults to the device clock; tests pass a fixed instant.
  factory OnGridReading.fromDevice(
    Map<String, dynamic> device, {
    DateTime? now,
  }) {
    final energy = asJsonMap(device['latest_energy']);
    final isLocal = energy['sample_source'] == 'local_modbus';
    final updated = parseTimestamp(
      isLocal
          ? energy['captured_at']
          : (energy['device_updated_at'] ?? energy['captured_at']),
    );
    final age = updated == null
        ? null
        : (now ?? DateTime.now()).difference(updated).inMilliseconds / 1000;
    final portalOnline = energy['portal_status']?.toString() == '1';
    final recent =
        age != null &&
        age >= -60 &&
        age <= (isLocal ? _localRecentSeconds : _portalRecentSeconds) &&
        (isLocal || portalOnline);
    final stale =
        isLocal ||
        energy['portal_status']?.toString() == '-1' ||
        age == null ||
        age > _portalRecentSeconds;
    return OnGridReading(
      isLocal: isLocal,
      updatedAt: updated,
      ageSeconds: age,
      isRecent: recent,
      isStale: stale,
      energy: energy,
    );
  }

  /// "agora", "há 3 min", "há 2 h", "há 4 dias".
  static String ageText(double? seconds) {
    if (seconds == null) {
      return 'horário indisponível';
    }
    if (seconds < 90) {
      return 'agora há pouco';
    }
    if (seconds < 3600) {
      return 'há ${(seconds / 60).round()} min';
    }
    if (seconds < 86400) {
      return 'há ${(seconds / 3600).round()} h';
    }
    final days = (seconds / 86400).round();
    return days == 1 ? 'há 1 dia' : 'há $days dias';
  }
}

String formatOnGridMoment(DateTime? value) => value == null
    ? 'horário indisponível'
    : DateFormat('dd/MM/yyyy HH:mm', 'pt_BR').format(value);

/// Live card of a Growatt on-grid inverter on the home screen.
///
/// Shows DC power from the panels, AC power at the output, when the inverter
/// was last read, both strings and the grid values. Never shows battery or
/// house consumption: an on-grid inverter does not measure them.
class OnGridCard extends StatelessWidget {
  const OnGridCard({required this.device, this.now, super.key});

  final Map<String, dynamic> device;

  /// Fixed clock for tests.
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final reading = OnGridReading.fromDevice(device, now: now);
    final energy = reading.energy;
    final telemetry = GrowattTelemetry.tryParse(energy['growatt_telemetry']);
    final name = device['name']?.toString() ?? 'Inversor on-grid';
    final model = device['model']?.toString();
    final subtitle = [
      device['manufacturer']?.toString(),
      model,
    ].where((part) => part != null && part.isNotEmpty).join(' · ');
    final pvToday = telemetry?.measurements
        .where((item) => item.field.key == 'pv_energy_today_kwh')
        .firstOrNull
        ?.value;
    final monthlySource = parseTimestamp(
      energy['monthly_generation_source_at'],
    );
    final momentText = formatOnGridMoment(reading.updatedAt);
    final note = reading.isLocal
        ? 'Leitura direta do inversor registrada em $momentText.'
        : reading.updatedAt == null
        ? null
        : 'Atualizado em $momentText.';

    return Card(
      key: const ValueKey('on-grid-card'),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 54,
                  height: 54,
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: AppTheme.orange.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Image.asset(
                    'assets/inverters/growatt-min-8000tl-x.png',
                    fit: BoxFit.contain,
                    errorBuilder: (context, error, stackTrace) => const Icon(
                      Icons.wb_sunny_outlined,
                      color: AppTheme.orange,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name, style: theme.textTheme.titleLarge),
                      if (subtitle.isNotEmpty)
                        Text(
                          subtitle,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: muted,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                StatusBadge(
                  label: reading.isRecent
                      ? 'Lendo agora'
                      : 'Sem leitura recente',
                  color: reading.isRecent ? AppTheme.green : AppTheme.orange,
                ),
                StatusBadge(
                  label:
                      'Última leitura ${OnGridReading.ageText(reading.ageSeconds)}',
                  color: reading.isStale && !reading.isRecent
                      ? AppTheme.orange
                      : AppTheme.purple,
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _PowerFigure(
                    label: 'Saída do inversor (CA)',
                    value: formatPower(reading.acPowerW),
                    color: AppTheme.green,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _PowerFigure(
                    label: 'Placas solares (CC)',
                    value: formatPower(reading.pvInputPowerW),
                    color: AppTheme.orange,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            OnGridEnergyFlow(
              pvPowerW: reading.pvInputPowerW,
              acPowerW: reading.acPowerW,
              readingIsRecent: reading.isRecent,
              modelLabel: model,
              imageAsset: 'assets/inverters/growatt-min-8000tl-x.png',
            ),
            const SizedBox(height: 6),
            Text(
              reading.isRecent
                  ? 'O desenho usa a potência das placas e a saída do inversor. '
                        'Ele não mostra o consumo da casa nem o saldo com a rede.'
                  : 'Animação pausada: não há uma leitura recente para mostrar o fluxo.',
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
            const SizedBox(height: 14),
            LayoutBuilder(
              builder: (context, constraints) {
                const gap = 10.0;
                final width = (constraints.maxWidth - gap) / 2;
                return Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: [
                    SizedBox(
                      width: width,
                      child: MetricTile(
                        label: 'Gerado hoje',
                        value: formatEnergy(energy['daily_generation_kwh']),
                        icon: Icons.bolt_rounded,
                        note: 'Energia que saiu do inversor',
                        tint: AppTheme.green,
                      ),
                    ),
                    if (pvToday != null)
                      SizedBox(
                        width: width,
                        child: MetricTile(
                          label: 'Produzido pelas placas hoje',
                          value: formatEnergy(pvToday),
                          icon: Icons.wb_sunny_outlined,
                          note: 'Energia CC das placas',
                          tint: AppTheme.orange,
                        ),
                      ),
                    SizedBox(
                      width: width,
                      child: MetricTile(
                        label: 'Gerado no mês',
                        value: formatEnergy(energy['monthly_generation_kwh']),
                        icon: Icons.calendar_month_outlined,
                        note: monthlySource == null
                            ? null
                            : 'Portal Growatt · ${DateFormat('dd/MM HH:mm', 'pt_BR').format(monthlySource)}',
                        tint: AppTheme.purple,
                      ),
                    ),
                    SizedBox(
                      width: width,
                      child: MetricTile(
                        label: 'Total gerado',
                        value: formatEnergy(energy['total_generation_kwh']),
                        icon: Icons.all_inclusive_rounded,
                        note: 'Desde a instalação',
                      ),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 14),
            _TechnicalLines(energy: energy),
            if (note != null) ...[
              const SizedBox(height: 10),
              Text(
                note,
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
              ),
            ],
            const SizedBox(height: 12),
            if (telemetry != null)
              OutlinedButton.icon(
                key: const ValueKey('on-grid-all-data'),
                onPressed: () => showGrowattTelemetrySheet(
                  context,
                  telemetry: telemetry,
                  deviceName: [name, model]
                      .where((part) => part != null && part.isNotEmpty)
                      .join(' · '),
                ),
                icon: const Icon(Icons.list_alt_rounded),
                label: Text(
                  'Ver todos os dados (${telemetry.measurements.length} medições)',
                ),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                ),
              ),
            TextButton.icon(
              key: const ValueKey('on-grid-history'),
              onPressed: () => context.go('/reports'),
              icon: const Icon(Icons.show_chart_rounded),
              label: const Text('Histórico diário e curvas de geração'),
            ),
          ],
        ),
      ),
    );
  }
}

class _PowerFigure extends StatelessWidget {
  const _PowerFigure({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

/// The two panel strings and the grid, in one line each.
class _TechnicalLines extends StatelessWidget {
  const _TechnicalLines({required this.energy});

  final Map<String, dynamic> energy;

  bool _any(List<String> keys) =>
      keys.any((key) => parseNumber(energy[key]) != null);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rows = <(String, String)>[
      if (_any(['pv1_voltage_v', 'pv1_current_a', 'pv1_power_w']))
        (
          'Placas · grupo 1',
          '${formatValue(energy['pv1_voltage_v'], decimals: 1, suffix: ' V')} · '
              '${formatValue(energy['pv1_current_a'], decimals: 1, suffix: ' A')} · '
              '${formatValue(energy['pv1_power_w'], decimals: 0, suffix: ' W')}',
        ),
      if (_any(['pv2_voltage_v', 'pv2_current_a', 'pv2_power_w']))
        (
          'Placas · grupo 2',
          '${formatValue(energy['pv2_voltage_v'], decimals: 1, suffix: ' V')} · '
              '${formatValue(energy['pv2_current_a'], decimals: 1, suffix: ' A')} · '
              '${formatValue(energy['pv2_power_w'], decimals: 0, suffix: ' W')}',
        ),
      if (_any(['grid_voltage_v', 'grid_current_a', 'grid_frequency_hz']))
        (
          'Rede elétrica',
          '${formatValue(energy['grid_voltage_v'], decimals: 1, suffix: ' V')} · '
              '${formatValue(energy['grid_current_a'], decimals: 1, suffix: ' A')} · '
              '${formatValue(energy['grid_frequency_hz'], decimals: 2, suffix: ' Hz')}',
        ),
    ];
    if (rows.isEmpty) {
      return const SizedBox.shrink();
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          for (final row in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  Expanded(
                    child: Text(row.$1, style: theme.textTheme.bodySmall),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      row.$2,
                      textAlign: TextAlign.end,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
