import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../shared/app_widgets.dart';
import '../../shared/formatters.dart';
import '../advisor/advisor_models.dart';
import '../advisor/advisor_section.dart';
import '../generation/generation_freshness.dart';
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
    return _TabOpened(
      // Opening the tab asks again for what the card of a silent inverter
      // depends on: it is not kept for ever.
      onOpened: () {
        final known = ref.read(dashboardProvider(plantId)).value;
        if (known != null && isGenerationOnly(known)) {
          ref.invalidate(generationAdvisoriesProvider(plantId));
          ref.invalidate(dashboardProvider(plantId));
        }
      },
      child: state.when(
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
          // Names come from the dashboard that is already loaded for this plant
          // (the last one that arrived, even if the last round failed); without
          // it the events still read fine as "Inversor".
          final dashboard = ref.watch(dashboardProvider(plantId)).value;
          final names = inverterNamesFrom(dashboard?['inverters']);
          // A plant that only generates has no events of an inverter: its
          // notices ("sem leitura do inversor") come from the advisories.
          final generationOnly =
              dashboard != null && isGenerationOnly(dashboard);
          final generationCards = generationOnly
              ? _generationCards(
                  dashboard,
                  ref.watch(generationAdvisoriesProvider(plantId)).value,
                )
              : const <(String, AdvisoryCard)>[];
          return RefreshIndicator(
            onRefresh: () => Future.wait([
              ref.refresh(eventsProvider(plantId).future),
              // The state of the inverter too: the card of a silent one goes
              // away when the collector is back.
              if (generationOnly) ...[
                _settled(
                  ref.refresh(generationAdvisoriesProvider(plantId).future),
                ),
                _settled(ref.refresh(dashboardProvider(plantId).future)),
              ],
            ]),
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
                for (final (name, card) in generationCards)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: AdvisoryCardView(card: card, inverterName: name),
                  ),
                if (events.isEmpty && generationCards.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(
                      'Não há outros eventos recentes para esta planta.',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  )
                else if (events.isEmpty)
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
      ),
    );
  }
}

/// Waits for an answer and never fails: a refresh of a part must not make the
/// pull to refresh of the whole tab fail.
Future<void> _settled(Future<Object?> answer) =>
    answer.then<void>((_) {}, onError: (_) {});

/// Tells when the tab is opened again after another was shown (the tabs are
/// kept alive, hidden: their tickers are off while hidden).
class _TabOpened extends StatefulWidget {
  const _TabOpened({required this.onOpened, required this.child});

  final VoidCallback onOpened;
  final Widget child;

  @override
  State<_TabOpened> createState() => _TabOpenedState();
}

class _TabOpenedState extends State<_TabOpened> {
  bool? _shown;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final shown = TickerMode.valuesOf(context).enabled;
    if (_shown == false && shown) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          widget.onOpened();
        }
      });
    }
    _shown = shown;
  }

  @override
  Widget build(BuildContext context) => widget.child;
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

/// The alert cards of a plant that only generates, ready for the top of the
/// list. They come from the advisories; when those did not arrive but the
/// overview already says the reading is stale, the card is made from that, so
/// the tab never says "Tudo tranquilo" over a silent inverter.
List<(String, AdvisoryCard)> _generationCards(
  Map<String, dynamic> dashboard,
  Advisories? advisories,
) {
  // What the overview says now (it is renewed with this tab): the card "sem
  // leitura" is gone when the collector is back, whatever the older notices
  // still carry.
  final freshness = <int, GenerationFreshness>{
    for (final device in asJsonMaps(dashboard['generation_devices']))
      if (int.tryParse('${device['id']}') != null &&
          GenerationFreshness.tryParse(device['freshness']) != null)
        int.parse('${device['id']}'): GenerationFreshness.tryParse(
          device['freshness'],
        )!,
  };
  final fromServer = [
    for (final device in advisories?.generation ?? const <GenerationAdvisory>[])
      for (final card in device.cards)
        if (card.code != 'all_ok' &&
            card.text.isNotEmpty &&
            !(card.code == 'generation_stale' &&
                (freshness[device.deviceId]?.isStale == false)))
          (device.name, card),
  ];
  if (fromServer.isNotEmpty) {
    return fromServer;
  }
  final stale = <(String, GenerationFreshness)>[];
  for (final device in asJsonMaps(dashboard['generation_devices'])) {
    final freshness = GenerationFreshness.of(device);
    // Only what the server decided: the phone cannot tell a night from a fault.
    if (freshness.fromServer && freshness.isStale) {
      stale.add((device['name']?.toString() ?? '', freshness));
    }
  }
  return [
    for (final (name, freshness) in stale)
      (
        name,
        AdvisoryCard(
          code: 'generation_stale',
          severity: AdvisorySeverity.warning,
          icon: 'offline',
          title: freshness.headline,
          text: [?freshness.detail, ?freshness.advice].join(' '),
        ),
      ),
  ];
}
