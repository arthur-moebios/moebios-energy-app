import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../shared/app_widgets.dart';
import '../../shared/animated_energy_flow.dart';
import '../../shared/formatters.dart';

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
        return RefreshIndicator(
          onRefresh: () => ref.refresh(dashboardProvider(plantId).future),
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
                    onPressed: () => ref.invalidate(dashboardProvider(plantId)),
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
              if (inverters.isEmpty)
                const EmptyPanel(
                  title: 'Nenhum inversor cadastrado',
                  message: 'Quando um equipamento for vinculado a esta planta, suas leituras aparecerão aqui.',
                  icon: Icons.electrical_services_outlined,
                )
              else
                ...inverters.map(
                  (inverter) => Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: _InverterCard(inverter: inverter),
                  ),
                ),
              if (asJsonMaps(data['generation_devices']).isNotEmpty) ...[
                const SizedBox(height: 8),
                const SectionHeading('Geração acompanhada'),
                ...asJsonMaps(data['generation_devices']).map((device) {
                  final energy = asJsonMap(device['latest_energy']);
                  return Card(
                    child: ListTile(
                      leading: const CircleAvatar(
                        backgroundColor: Color(0xFFFFF1E4),
                        child: Icon(
                          Icons.wb_sunny_outlined,
                          color: AppTheme.orange,
                        ),
                      ),
                      title: Text(
                        device['name']?.toString() ??
                            device['model']?.toString() ??
                            'Inversor solar',
                      ),
                      subtitle: Text(
                        'Hoje · ${formatEnergy(energy['daily_generation_kwh'])}',
                      ),
                      trailing: Text(formatPower(energy['ac_power_w'])),
                    ),
                  );
                }),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _InverterCard extends StatelessWidget {
  const _InverterCard({required this.inverter});

  final Map<String, dynamic> inverter;

  @override
  Widget build(BuildContext context) {
    final online = inverter['online'] == true;
    final estimate = asJsonMap(inverter['battery_estimate']);
    final measurements = asJsonMap(inverter['measurements']);
    final soc = parseNumber(estimate['soc_percent']);
    final socCandidate =
        parseNumber(estimate['soc_candidate_percent']) ??
        parseNumber(estimate['soc_main_candidate_percent']);
    final socVerified =
        estimate['soc_candidate_verified'] == true ||
        estimate['soc_source'] == 'verified_bms' ||
        estimate['soc_source'] == 'verified_inverter_register';
    final socEstimate = estimate['soc_is_estimate'] == true;
    final socValue = soc != null
        ? '${formatValue(soc, decimals: 0)}%'
        : socCandidate != null
        ? '${formatValue(socCandidate, decimals: 0)}%'
        : '—';
    final socNote = soc != null
        ? (socEstimate ? 'Estimativa informada' : 'Indicação validada')
        : socCandidate != null
        ? 'Indicação ainda em validação'
        : 'Sem indicação confiável';
    final model = inverter['model']?.toString();
    final autonomy = parseNumber(estimate['estimated_hours']);
    final inverterName =
        (inverter['nickname']?.toString().trim().isNotEmpty ?? false)
        ? inverter['nickname'].toString()
        : inverter['name']?.toString() ?? 'Inversor';
    final summary = asJsonMap(inverter['summary']);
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
            Text(
              online
                  ? (summary['headline']?.toString() ??
                        'Última leitura recebida')
                  : 'A última leitura pode estar desatualizada.',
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
                return Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: [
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
                        label: 'Consumo',
                        value: formatPower(inverter['ac_output_power']),
                        icon: Icons.home_outlined,
                        note: 'Potência ativa',
                        tint: AppTheme.orange,
                      ),
                    ),
                    SizedBox(
                      width: width,
                      child: MetricTile(
                        label: 'Carga da bateria',
                        value: socValue,
                        icon: Icons.battery_full_rounded,
                        note: socNote,
                        tint: soc != null && socVerified
                            ? AppTheme.green
                            : AppTheme.purple,
                      ),
                    ),
                    SizedBox(
                      width: width,
                      child: MetricTile(
                        label: 'Autonomia indicativa',
                        value: autonomy == null
                            ? '—'
                            : '${formatValue(autonomy, decimals: 1)} h',
                        icon: Icons.schedule_rounded,
                        note: autonomy == null
                            ? 'Sem dados suficientes'
                            : 'Estimativa pelo consumo recente',
                      ),
                    ),
                    SizedBox(
                      width: width,
                      child: MetricTile(
                        label: 'Tensão da bateria',
                        value: formatValue(
                          inverter['battery_voltage'],
                          decimals: 2,
                          suffix: ' V',
                        ),
                        icon: Icons.battery_charging_full_rounded,
                      ),
                    ),
                    SizedBox(
                      width: width,
                      child: MetricTile(
                        label: 'Corrente da bateria',
                        value: formatValue(
                          inverter['battery_current'],
                          decimals: 1,
                          suffix: ' A',
                        ),
                        icon: Icons.electric_bolt_rounded,
                      ),
                    ),
                    SizedBox(
                      width: width,
                      child: MetricTile(
                        label: 'Geração solar',
                        value: formatPower(inverter['pv_power']),
                        icon: Icons.wb_sunny_outlined,
                        tint: AppTheme.orange,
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
            if (socCandidate != null && !socVerified) ...[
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
