import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart' show JsonMap;
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../shared/animated_energy_flow.dart';
import '../../shared/app_widgets.dart';
import '../../shared/battery_forecast.dart';
import '../../shared/clock_builder.dart';
import '../../shared/energy_summary.dart';
import '../../shared/formatters.dart';
import '../advisor/advisor_banner.dart';
import '../advisor/advisor_models.dart';
import '../advisor/advisor_section.dart';
import '../generation/generation_freshness.dart';
import '../live/live_feed.dart';
import '../live/live_sections.dart';
import '../live/live_situation.dart' show liveFreshSeconds;
import 'battery_cycle_card.dart';
import 'on_grid_card.dart';
import 'reading_age.dart';

class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key});

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  final _scroll = ScrollController();
  final _advisoriesKey = GlobalKey();

  /// The answer of the overview the ages below are counted from, and when it
  /// reached the device.
  AsyncValue<JsonMap>? _answer;
  ReadingClock? _clock;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Takes the screen to "Avisos do momento". The block is far down and the
  /// list builds only what is near, so it goes down until the block exists.
  Future<void> _showAdvisories() async {
    final animate = !MediaQuery.disableAnimationsOf(context);
    var target = _advisoriesKey.currentContext;
    for (var step = 0; step < 12 && target == null; step++) {
      if (!_scroll.hasClients) {
        return;
      }
      final position = _scroll.position;
      if (position.pixels >= position.maxScrollExtent) {
        break;
      }
      final next = (position.pixels + 800).clamp(0.0, position.maxScrollExtent);
      if (animate) {
        await _scroll.animateTo(
          next,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      } else {
        _scroll.jumpTo(next);
      }
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) {
        return;
      }
      target = _advisoriesKey.currentContext;
    }
    if (target != null && target.mounted) {
      await Scrollable.ensureVisible(
        target,
        alignment: 0.0,
        duration: animate ? const Duration(milliseconds: 300) : Duration.zero,
        curve: Curves.easeInOut,
      );
      // The list measured what it had not built yet by estimate: one more,
      // short, to land exactly.
      await WidgetsBinding.instance.endOfFrame;
      final settled = _advisoriesKey.currentContext;
      if (mounted && settled != null && settled.mounted) {
        await Scrollable.ensureVisible(
          settled,
          alignment: 0.0,
          duration: Duration.zero,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final plantId = ref.watch(selectedPlantProvider);
    if (plantId == null) {
      return const SizedBox.shrink();
    }

    final state = ref.watch(dashboardProvider(plantId));
    // The last hour and the advisories follow the overview's own refresh.
    final live = ref.watch(liveFeedProvider(plantId));
    final fresh = state is AsyncData<JsonMap> && !identical(state, _answer);
    final value = state.value;
    if (value != null && (fresh || _clock == null)) {
      _answer = state;
      _clock = ReadingClock(
        receivedAt: ref.read(deviceClockProvider)(),
        serverTime: parseNumber(value['server_time']),
      );
    }
    // The overview asks again every 5 s: a round that fails (no signal, 429)
    // keeps what is on screen, and the age below says how old it is.
    // The last round failed: what is on screen is the last good answer.
    final failed = state.hasError;
    return state.when(
      skipError: true,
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
        final generationOnly = isGenerationOnly(data);
        final serverTime = parseNumber(data['server_time']);
        final clock = _clock!;
        return RefreshIndicator(
          onRefresh: () {
            ref.invalidate(batteryCycleProvider);
            return ref.refresh(dashboardProvider(plantId).future);
          },
          child: ListView(
            controller: _scroll,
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
              if (generationOnly)
                // What matters for a plant that only generates is when the
                // inverter last spoke; but when the app itself has had no
                // answer for a while (or the last round failed) it says so.
                ClockBuilder<String>(
                  select: (now) => _generationHeader(
                    generationDevices,
                    outdated: _responseOutdated(failed, clock, now),
                    age: clock.sinceReceived(now),
                  ),
                  builder: (context, line) => Text(
                    line,
                    key: const ValueKey('generation-header-line'),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                )
              else
                ClockBuilder<String>(
                  select: (now) => ageInWords(clock.sinceReceived(now)),
                  builder: (context, age) => Text(
                    'Atualizado $age · puxe para atualizar',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              const SizedBox(height: 20),
              if ((inverters.isNotEmpty || generationDevices.isNotEmpty) &&
                  advisoryBannerShown(live.advisories))
                _topBanner(live.advisories!),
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
                      clock: clock,
                      live: live,
                    ),
                  ),
                ),
              if (inverters.isNotEmpty)
                AdvisorSection(
                  key: _advisoriesKey,
                  advisories: live.advisories,
                  summaryAbove: true,
                ),
              if (generationDevices.isNotEmpty) ...[
                const SizedBox(height: 8),
                const SectionHeading('Geração solar'),
                ...generationDevices.map(
                  (device) => Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    // A live block stops saying "agora" when the app has no
                    // news; night and stale have nothing to take back.
                    child: ClockBuilder<bool>(
                      select: (now) =>
                          generationOnly &&
                          _responseOutdated(failed, clock, now),
                      builder: (context, outdated) => OnGridCard(
                        device: device,
                        outdated: outdated,
                        adviceInBanner:
                            generationOnly &&
                            advisoryBannerShown(live.advisories),
                      ),
                    ),
                  ),
                ),
              ],
              if (generationOnly)
                // The notices of a plant that only generates: the card says
                // the state, this block carries the alert card. When all is
                // well there is nothing to add.
                AdvisorSection(
                  key: _advisoriesKey,
                  advisories: live.advisories,
                  summaryAbove: true,
                  showCalmSummary: false,
                ),
            ],
          ),
        );
      },
    );
  }

  /// The answer the screen shows is too old to vouch for (more than two
  /// minutes, the screen asks every 5 s or 60 s) or the last round failed.
  bool _responseOutdated(bool failed, ReadingClock clock, DateTime now) =>
      failed || clock.sinceReceived(now) > 120;

  /// "Última leitura 26/11 às 17:46 · puxe para atualizar", from the
  /// freshness of the first inverter that generates; with no news from the
  /// server, "Sem atualização há 3 min · última leitura 26/11 às 17:46 · puxe
  /// para atualizar".
  String _generationHeader(
    List<Map<String, dynamic>> devices, {
    required bool outdated,
    required double age,
  }) {
    final label = devices
        .map((device) => GenerationFreshness.of(device).lastReadingLabel)
        .whereType<String>()
        .firstOrNull;
    if (outdated) {
      final since = age < 5
          ? 'Sem atualização'
          : 'Sem atualização ${ageInWords(age)}';
      final reading = label == null
          ? 'ainda não chegou nenhuma leitura'
          : 'última leitura $label';
      return '$since · $reading · puxe para atualizar';
    }
    return label == null
        ? 'Ainda não chegou nenhuma leitura · puxe para atualizar'
        : 'Última leitura $label · puxe para atualizar';
  }

  /// The strip on the top for "atenção" and "urgente" advisories.
  Widget _topBanner(Advisories advisories) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: AdvisorTopBanner(
      advisories: advisories,
      onTap: advisoryEntries(advisories).isNotEmpty ? _showAdvisories : null,
    ),
  );
}

class _InverterCard extends StatelessWidget {
  const _InverterCard({
    required this.inverter,
    required this.live,
    required this.clock,
    this.serverTime,
  });

  final Map<String, dynamic> inverter;
  final double? serverTime;

  /// To tell how old the reading is, second by second.
  final ReadingClock clock;

  /// The last hour and the advisories of the plant.
  final LiveBundle live;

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
            LiveSituationSection(
              inverter: inverter,
              bundle: live,
              serverTime: serverTime,
            ),
            if (inverter['timestamp'] != null) ...[
              const SizedBox(height: 5),
              ClockBuilder<String>(
                select: (now) {
                  final age = clock.ageOf(inverter['timestamp'], now);
                  return age == null ? 'horário indisponível' : ageInWords(age);
                },
                builder: (context, age) => Text(
                  'Última leitura · $age',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            // The dots run while the reading is recent, with or without the
            // device's wish for fewer animations; an old one stands still.
            ClockBuilder<bool>(
              select: (now) {
                final age = clock.ageOf(inverter['timestamp'], now);
                return online && age != null && age <= liveFreshSeconds;
              },
              builder: (context, live) =>
                  AnimatedEnergyFlow(inverter: inverter, live: live),
            ),
            LiveChartSection(
              inverter: inverter,
              bundle: live,
              serverTime: serverTime,
            ),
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
