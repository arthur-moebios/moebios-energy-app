import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/app_widgets.dart';
import '../common/inverter_picker.dart';
import 'day_style.dart';
import 'day_timeline_cards.dart';
import 'day_timeline_models.dart';
import 'day_timeline_provider.dart';

/// "Meu dia": the 24 hours of one day, inverter by inverter. Who fed the
/// house hour by hour, the consumption curve, whether the grid and the sun
/// were there. Every sentence and number comes from the server.
class DayTimelineView extends ConsumerStatefulWidget {
  const DayTimelineView({
    required this.plantId,
    this.initialDate,
    this.initialInverterId,
    super.key,
  });

  final int plantId;

  /// The inverter to open on (the first one with readings when null).
  final int? initialInverterId;

  /// yyyy-MM-dd of the day to open first; today when null.
  final String? initialDate;

  @override
  ConsumerState<DayTimelineView> createState() => _DayTimelineViewState();
}

class _DayTimelineViewState extends ConsumerState<DayTimelineView> {
  /// yyyy-MM-dd of the day being shown; null is today.
  late String? _date = widget.initialDate;
  late int? _inverterId = widget.initialInverterId;
  int? _cursor;

  DayQuery get _query => (widget.plantId, _date);

  void _go(String? date) {
    setState(() {
      _date = date;
      _cursor = null;
    });
  }

  void _refresh() => ref.invalidate(dayTimelineProvider(_query));

  @override
  void didUpdateWidget(DayTimelineView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.plantId != widget.plantId) {
      _date = null;
      _inverterId = null;
      _cursor = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final result = ref.watch(dayTimelineProvider(_query));
    return result.when(
      loading: () => Column(
        key: const ValueKey('day-loading'),
        children: [
          const _DayHeader(title: 'Carregando…'),
          const SizedBox(height: 8),
          Semantics(label: 'Carregando o seu dia', child: const LoadingPanel()),
        ],
      ),
      error: (error, stackTrace) => ErrorPanel(error: error, onRetry: _refresh),
      data: (data) => data.isEmpty
          ? _empty(context, data)
          : _content(context, data.timeline!),
    );
  }

  Widget _empty(BuildContext context, DayTimelineResult data) {
    final hasNeighbours = data.previousDate != null || data.nextDate != null;
    return Column(
      key: const ValueKey('day-empty'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _DayHeader(
          title: hasNeighbours ? 'Dia sem leituras' : 'Meu dia',
          arrows: hasNeighbours,
          onPrevious: data.previousDate == null
              ? null
              : () => _go(data.previousDate),
          onNext: data.nextDate == null ? null : () => _go(data.nextDate),
          onToday: _date == null ? null : () => _go(null),
        ),
        const SizedBox(height: 14),
        EmptyPanel(
          title: hasNeighbours
              ? 'Sem dados neste dia'
              : 'Ainda não dá para mostrar o seu dia',
          message: [
            data.message ?? 'Não há leituras neste dia.',
            if (hasNeighbours)
              'Use as setas para ir ao dia mais próximo com leituras.',
          ].join('\n\n'),
          icon: Icons.event_busy_rounded,
        ),
      ],
    );
  }

  DayInverter _chosen(DayTimeline timeline) {
    for (final inverter in timeline.inverters) {
      if (inverter.id == _inverterId) {
        return inverter;
      }
    }
    return timeline.inverters.firstWhere(
      (inverter) => inverter.hasData,
      orElse: () => timeline.inverters.first,
    );
  }

  Widget _content(BuildContext context, DayTimeline timeline) {
    if (timeline.inverters.isEmpty) {
      return Column(
        children: [
          _DayHeader(title: timeline.label),
          const SizedBox(height: 14),
          const EmptyPanel(
            title: 'Sem inversores com bateria',
            message: 'Cadastre o banco de baterias de um inversor para ver o seu dia.',
            icon: Icons.battery_unknown_rounded,
          ),
        ],
      );
    }
    final inverter = _chosen(timeline);
    final updated = timeline.generatedAt == null
        ? null
        : clockText(
            timeline.generatedAt!.millisecondsSinceEpoch / 1000,
            timeline.offsetMinutes,
          );
    return Column(
      key: ValueKey('day-${timeline.date}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _DayHeader(
          title: timeline.label,
          running: timeline.isRunning,
          updated: timeline.isRunning ? updated : null,
          onRefresh: timeline.isRunning ? _refresh : null,
          onPrevious: timeline.previousDate == null
              ? null
              : () => _go(timeline.previousDate),
          onNext: timeline.nextDate == null
              ? null
              : () => _go(timeline.nextDate),
          onToday: timeline.isRunning ? null : () => _go(null),
        ),
        const SizedBox(height: 14),
        if (timeline.inverters.length > 1)
          InverterPicker(
            keyPrefix: 'day',
            semanticsLabel: 'Escolha o inversor',
            inverters: [
              for (final item in timeline.inverters)
                (id: item.id, name: item.name),
            ],
            inverterId: inverter.id,
            onChanged: (id) => setState(() {
              _inverterId = id ?? _inverterId;
              _cursor = null;
            }),
          )
        else
          Center(
            child: Text(
              inverter.name,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        const SizedBox(height: 14),
        if (!inverter.hasData || inverter.series == null)
          _noData(context, inverter)
        else
          ..._inverterBody(context, timeline, inverter),
      ],
    );
  }

  Widget _noData(BuildContext context, DayInverter inverter) => EmptyPanel(
    title: inverter.message ?? 'Sem leituras neste dia',
    message: 'Este inversor não enviou leituras neste dia. Use as setas para ver outro dia.',
    icon: Icons.sensors_off_rounded,
  );

  List<Widget> _inverterBody(
    BuildContext context,
    DayTimeline timeline,
    DayInverter inverter,
  ) {
    final theme = Theme.of(context);
    final note = dayBatteryNote(inverter, running: timeline.isRunning);
    final coverage = inverter.totals?.coveragePercent;
    const gap = SizedBox(height: 14);
    void pick(int index) => setState(() => _cursor = index);
    return [
      if (inverter.headline.isNotEmpty)
        Text(
          inverter.headline,
          key: const ValueKey('day-headline'),
          style: theme.textTheme.bodyLarge?.copyWith(height: 1.5),
        ),
      if (inverter.headline.isNotEmpty) gap,
      // "Quem alimentou a casa" comes right after the summary sentence; the
      // alert and the number cards are below it.
      DayTracksCard(
        timeline: timeline,
        inverter: inverter,
        cursor: _cursor,
        onCursor: pick,
      ),
      gap,
      DayGridAlert(inverter: inverter),
      if (DayGridAlert.shows(inverter)) gap,
      DayStatsGrid(inverter: inverter),
      if (note.isNotEmpty) ...[
        const SizedBox(height: 10),
        Text(
          note,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
      if (coverage != null && coverage < 90) ...[
        const SizedBox(height: 6),
        Text(
          'Recebemos leituras em ${wholeText(coverage)}% do dia; os números '
          'podem estar abaixo do real.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
      gap,
      DayCurveCard(
        timeline: timeline,
        inverter: inverter,
        cursor: _cursor,
        onCursor: pick,
      ),
      gap,
      DayOriginCard(inverter: inverter),
      if (inverter.kwhFrom('grid') + inverter.kwhFrom('battery') > 0 ||
          inverter.totals?.generatedSun == true)
        gap,
      DaySegmentsCard(inverter: inverter),
      if (inverter.segments.isNotEmpty) gap,
      DayHoursCard(inverter: inverter),
      if (inverter.hours.isNotEmpty) gap,
      DayNumbersOrigin(timeline: timeline),
    ];
  }
}

/// ‹  Hoje, sex 27/11  ›, with "em andamento", "Atualizado às" and "Voltar
/// para hoje".
class _DayHeader extends StatelessWidget {
  const _DayHeader({
    required this.title,
    this.arrows = true,
    this.running = false,
    this.updated,
    this.onRefresh,
    this.onPrevious,
    this.onNext,
    this.onToday,
  });

  final String title;

  /// False when there is no other day to go to (nothing to show at all).
  final bool arrows;
  final bool running;
  final String? updated;
  final VoidCallback? onRefresh;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final VoidCallback? onToday;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (arrows)
          IconButton.outlined(
            key: const ValueKey('day-previous'),
            tooltip: 'Dia anterior',
            onPressed: onPrevious,
            icon: const Icon(Icons.chevron_left_rounded),
            style: IconButton.styleFrom(minimumSize: const Size(44, 44)),
          ),
        Expanded(
          child: Column(
            children: [
              Semantics(
                header: true,
                child: Text(
                  title,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleLarge,
                ),
              ),
              if (running || updated != null)
                Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  children: [
                    if (running)
                      StatusBadge(
                        label: 'em andamento',
                        color: ReportPalette.of(context).charging,
                      ),
                    if (updated != null)
                      TextButton.icon(
                        key: const ValueKey('day-refresh'),
                        onPressed: onRefresh,
                        icon: const Icon(Icons.refresh_rounded, size: 17),
                        label: Text('Atualizado às $updated'),
                        style: TextButton.styleFrom(
                          foregroundColor: scheme.onSurfaceVariant,
                          textStyle: theme.textTheme.bodySmall,
                          minimumSize: const Size(0, 44),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                      ),
                  ],
                ),
              if (onToday != null)
                TextButton(
                  key: const ValueKey('day-today'),
                  onPressed: onToday,
                  child: const Text('Voltar para hoje'),
                ),
            ],
          ),
        ),
        if (arrows)
          IconButton.outlined(
            key: const ValueKey('day-next'),
            tooltip: 'Próximo dia',
            onPressed: onNext,
            icon: const Icon(Icons.chevron_right_rounded),
            style: IconButton.styleFrom(minimumSize: const Size(44, 44)),
          ),
      ],
    );
  }
}
