import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../shared/app_widgets.dart';
import '../../shared/formatters.dart';

class AlertsScreen extends ConsumerWidget {
  const AlertsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plantId = ref.watch(selectedPlantProvider);
    if (plantId == null) {
      return const SizedBox.shrink();
    }

    final state = ref.watch(eventsProvider(plantId));
    return state.when(
      loading: () => const LoadingPanel(),
      error: (error, stackTrace) => Padding(
        padding: const EdgeInsets.all(20),
        child: ErrorPanel(
          error: error,
          onRetry: () => ref.invalidate(eventsProvider(plantId)),
        ),
      ),
      data: (data) {
        final events = asJsonMaps(data['events']);
        return RefreshIndicator(
          onRefresh: () => ref.refresh(eventsProvider(plantId).future),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
            children: [
              Text(
                'ALERTAS',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  letterSpacing: 2,
                  color: AppTheme.green,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 7),
              Text(
                'O que mudou?',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const SizedBox(height: 6),
              Text(
                'Eventos informados pelos seus equipamentos.',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 18),
              if (events.isEmpty)
                const EmptyPanel(
                  title: 'Tudo tranquilo por aqui',
                  message: 'Ainda não há eventos recentes para esta planta.',
                  icon: Icons.notifications_none_rounded,
                )
              else
                ...events.map(
                  (event) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _EventCard(event: event),
                  ),
                ),
              const SizedBox(height: 8),
              Text(
                'Os eventos são atualizados ao abrir esta tela ou ao puxar para atualizar.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _EventCard extends StatelessWidget {
  const _EventCard({required this.event});

  final Map<String, dynamic> event;

  @override
  Widget build(BuildContext context) {
    final eventType = event['type']?.toString();
    final title = switch (eventType) {
      'source_change' => 'Fonte de energia alterada',
      'online' || 'device_online' => 'Equipamento conectado',
      'offline' || 'device_offline' => 'Equipamento sem comunicação',
      'fault' || 'device_fault' => 'Falha informada pelo equipamento',
      _ => 'Atualização do equipamento',
    };
    final from = _stateLabel(event['from_state']?.toString());
    final to = _stateLabel(event['to_state']?.toString());
    final detail = eventType == 'source_change' && (from != null || to != null)
        ? '${from ?? 'Estado anterior não informado'} → ${to ?? 'Estado atual não informado'}'
        : null;
    final isFault =
        eventType == 'fault' ||
        eventType == 'device_fault' ||
        eventType == 'offline' ||
        eventType == 'device_offline';
    final color = isFault
        ? Theme.of(context).colorScheme.error
        : AppTheme.green;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(
                isFault ? Icons.warning_amber_rounded : Icons.bolt_rounded,
                color: color,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Theme.of(context).textTheme.titleMedium),
                  if (detail != null) ...[
                    const SizedBox(height: 4),
                    Text(detail, style: Theme.of(context).textTheme.bodyMedium),
                  ],
                  const SizedBox(height: 5),
                  Text(
                    'Inversor ${event['inverter_id'] ?? ''} · ${formatTimestamp(event['ts_epoch'] ?? event['ts'])}',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String? _stateLabel(String? state) => switch (state?.toLowerCase()) {
    'grid' => 'Rede elétrica',
    'battery' => 'Bateria',
    'solar' => 'Solar',
    'line' => 'Rede elétrica',
    'none' || 'unknown' => 'Sem informação',
    null || '' => null,
    _ => 'Estado atualizado',
  };
}
