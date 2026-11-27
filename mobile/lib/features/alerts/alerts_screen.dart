import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../shared/app_widgets.dart';
import '../../shared/formatters.dart';
import 'alert_presentation.dart';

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
        // Names come from the dashboard that is already loaded for this plant;
        // without it the events still read fine as "Inversor".
        final names = inverterNamesFrom(
          ref.watch(dashboardProvider(plantId)).asData?.value['inverters'],
        );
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
                    child: _EventCard(event: event, inverterNames: names),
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
  const _EventCard({required this.event, required this.inverterNames});

  final Map<String, dynamic> event;
  final Map<int, String> inverterNames;

  @override
  Widget build(BuildContext context) {
    final alert = presentAlert(event, inverterNames: inverterNames);
    final color = switch (alert.tone) {
      AlertTone.alert => Theme.of(context).colorScheme.error,
      AlertTone.ok => AppTheme.green,
      AlertTone.neutral => AppTheme.purple,
    };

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
              child: Icon(alert.icon, color: color),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    alert.title,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  if (alert.text.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      alert.text,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ],
                  const SizedBox(height: 5),
                  Text(
                    '${alert.inverterLabel} · ${formatTimestamp(event['ts_epoch'] ?? event['ts'])}',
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
}
