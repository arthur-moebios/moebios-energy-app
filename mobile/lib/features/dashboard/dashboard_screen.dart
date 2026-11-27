import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../shared/animated_energy_flow.dart';
import '../../shared/app_widgets.dart';
import '../../shared/battery_forecast.dart';
import '../../shared/energy_summary.dart';
import '../../shared/formatters.dart';
import 'battery_cycle_card.dart';
import 'on_grid_card.dart';

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plantId = ref.watch(selectedPlantProvider);
    if (plantId == null) {
      return const SizedBox.shrink();
    }

    final state = ref.watch(dashboardProvider(plantId));
    return state.when(
      loading: () => const LoadingPanel(),
      error: (error, stackTrace) => Padding(
        padding: const EdgeInsets.all(20),
        child: ErrorPanel(
          error: error,
          onRetry: () => ref.invalidate(dashboardProvider(plantId)),
        ),
      ),
      data: (data) {
        if (data['selection_required'] == true) {
          return const Padding(
            padding: EdgeInsets.all(20),
            child: EmptyPanel(
              title: 'Escolha uma planta',
              message: 'Selecione uma planta para carregar os equipamentos.',
              icon: Icons.location_on_outlined,
            ),
          );
        }

        final inverters = asJsonMaps(data['inverters']);
        final generationDevices = asJsonMaps(data['generation_devices']);
        final serverTime = parseNumber(data['server_time']);
        return RefreshIndicator(
          onRefresh: () {
            ref.invalidate(batteryCycleProvider);
            return ref.refresh(dashboardProvider(plantId).future);
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'VISÃO GERAL',
                          style: Theme.of(context).textTheme.labelMedium
                              ?.copyWith(
                                letterSpacing: 2,
                                color: AppTheme.green,
                                fontWeight: FontWeight.w800,
                              ),
                        ),
                        const SizedBox(height: 7),
                        Text(
                          'Como está sua energia?',
                          style: Theme.of(context).textTheme.headlineMedium,
                        ),
                      ],
                    ),
                  ),
                  IconButton.filledTonal(
                    tooltip: 'Atualizar leituras',
                    onPressed: () {
                      ref.invalidate(batteryCycleProvider);
                      ref.invalidate(dashboardProvider(plantId));
                    },
                    icon: const Icon(Icons.refresh_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Atualizado ${formatTimestamp(data['server_time'])} · puxe para atualizar',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 20),
              if (inverters.isNotEmpty)
                BatteryCycleCard(
                  key: ValueKey('battery-cycle-$plantId'),
                  plantId: plantId,
                ),
              if (inverters.isEmpty && generationDevices.isEmpty)
                const EmptyPanel(
                  title: 'Nenhum inversor cadastrado',
                  message: 'Quando um equipamento for vinculado a esta planta, suas leituras aparecerão aqui.',
                  icon: Icons.electrical_services_outlined,
                )
              else
                ...inverters.map(
                  (inverter) => Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: _InverterCard(
                      inverter: inverter,
                      serverTime: serverTime,
                    ),
                  ),
                ),
              if (generationDevices.isNotEmpty) ...[
                const SizedBox(height: 8),
                const SectionHeading('Geração do sistema on-grid'),
                ...generationDevices.map(
                  (device) => Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: OnGridCard(device: device),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _InverterCard extends StatelessWidget {
  const _InverterCard({required this.inverter, this.serverTime});

  final Map<String, dynamic> inverter;
  final double? serverTime;

  @override
  Widget build(BuildContext context) {
    final online = inverter['online'] == true;
    final estimate = asJsonMap(inverter['battery_estimate']);
    final measurements = asJsonMap(inverter['measurements']);
    final summary = EnergySummary.fromInverter(
      inverter,
      serverTime: serverTime,
    );
    final runtime = runtimeForecastView(estimate);
    final soc = parseNumber(estimate['soc_percent']);
    final socCandidate =
        parseNumber(estimate['soc_candidate_percent']) ??
        parseNumber(estimate['soc_main_candidate_percent']);
    final socVerified =
        estimate['soc_candidate_verified'] == true ||
        estimate['soc_source'] == 'verified_bms' ||
        estimate['soc_source'] == 'verified_inverter_register';
    final socEstimate = estimate['soc_is_estimate'] == true;
    final directionHint = summary.batteryTile?.hint;
    final batteryDirectionKnown =
        summary.batteryTile != null &&
        summary.batteryTile!.hint != 'Carga da bateria' &&
        summary.batteryTile!.hint != 'Bateria conectada';
    final socValue = soc != null
        ? '${socEstimate ? '~' : ''}${formatValue(soc, decimals: 0)}%'
        : socCandidate != null
        ? '${formatValue(socCandidate, decimals: 0)}%'
        : (summary.batteryTile?.value ?? '—');
    final socNote = soc != null
        ? (batteryDirectionKnown
              ? directionHint!
              : (socEstimate ? 'Estimativa informada' : 'Carga da bateria'))
        : socCandidate != null
        ? 'Indicação ainda em validação'
        : (summary.batteryTile?.hint ?? 'Sem indicação confiável');
    final model = inverter['model']?.toString();
    final inverterName =
        (inverter['nickname']?.toString().trim().isNotEmpty ?? false)
        ? inverter['nickname'].toString()
        : inverter['name']?.toString() ?? 'Inversor';
    final labelColor = online
        ? AppTheme.green
        : Theme.of(context).colorScheme.error;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        inverterName,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      if (model != null && model.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          model,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                              ),
                        ),
                      ],
                    ],
                  ),
                ),
                StatusBadge(
                  label: online ? 'Conectado' : 'Sem sinal',
                  color: labelColor,
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (summary.live)
              EnergySummaryBlock(summary: summary, runtime: runtime)
            else
              Text(
                'A última leitura pode estar desatualizada.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            if (inverter['timestamp'] != null) ...[
              const SizedBox(height: 5),
              Text(
                'Última leitura · ${formatTimestamp(inverter['timestamp'])}',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: 12),
            AnimatedEnergyFlow(inverter: inverter),
            const SizedBox(height: 16),
            LayoutBuilder(
              builder: (context, constraints) {
                final columns = constraints.maxWidth >= 640 ? 4 : 2;
                const gap = 10.0;
                final width =
                    (constraints.maxWidth - gap * (columns - 1)) / columns;
                final grid = summary.gridTile;
                return Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: [
                    SizedBox(
                      width: width,
                      child: MetricTile(
                        key: const ValueKey('tile-solar'),
                        label: 'Energia solar agora',
                        value: summary.solarTile?.value ?? '—',
                        icon: Icons.wb_sunny_outlined,
                        note: summary.solarTile?.hint,
                        tint: AppTheme.orange,
                      ),
                    ),
                    SizedBox(
                      width: width,
                      child: MetricTile(
                        key: const ValueKey('tile-load'),
                        label: 'Consumo da casa',
                        value: summary.loadTile?.value ?? '—',
                        icon: Icons.home_outlined,
                        note: summary.loadTile?.hint ?? 'Potência ativa',
                        tint: AppTheme.orange,
                      ),
                    ),
                    SizedBox(
                      width: width,
                      child: MetricTile(
                        key: const ValueKey('tile-battery'),
                        label: 'Bateria',
                        value: socValue,
                        icon: Icons.battery_full_rounded,
                        note: socNote,
                        tint: soc != null && socVerified
                            ? AppTheme.green
                            : AppTheme.purple,
                      ),
                    ),
                    if (grid != null)
                      SizedBox(
                        width: width,
                        child: MetricTile(
                          key: const ValueKey('tile-grid'),
                          label: 'Rede elétrica',
                          value: grid.value,
                          icon: Icons.electrical_services_outlined,
                          note: grid.hint,
                          tint: const Color(0xFF536C78),
                        ),
                      ),
                    if (runtime != null)
                      SizedBox(
                        width: width,
                        child: MetricTile(
                          key: const ValueKey('tile-autonomy'),
                          label: 'Autonomia da bateria',
                          value: runtime.headline,
                          icon: Icons.schedule_rounded,
                          note: [?runtime.until, runtime.basis].join('\n'),
                          noteMaxLines: 3,
                        ),
                      ),
                    SizedBox(
                      width: width,
                      child: MetricTile(
                        label: 'Saída do inversor',
                        value: formatValue(
                          inverter['ac_output_voltage'],
                          decimals: 1,
                          suffix: ' V',
                        ),
                        icon: Icons.power_rounded,
                        note: 'Tensão atual',
                      ),
                    ),
                    SizedBox(
                      width: width,
                      child: MetricTile(
                        label: 'Potência aparente',
                        value: formatValue(
                          measurements['ac_apparent_power'],
                          decimals: 0,
                          suffix: ' VA',
                        ),
                        icon: Icons.show_chart_rounded,
                        note: 'Medida em VA',
                      ),
                    ),
                  ],
                );
              },
            ),
            if (socCandidate != null && !socVerified && soc == null) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.purple.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Text(
                  'A indicação de carga ${formatValue(socCandidate, decimals: 0)}% ainda está em validação; ela não é apresentada como medição confirmada.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
