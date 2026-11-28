import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../../../shared/app_widgets.dart';
import '../common/average_period.dart';
import '../common/average_period_view.dart';
import 'mode_charts.dart';
import 'mode_models.dart';
import 'mode_prefs.dart';

const _debounce = Duration(milliseconds: 400);

/// "Modos": compares two operating scenarios for one inverter.
class ModesSection extends ConsumerStatefulWidget {
  const ModesSection({
    required this.plantId,
    required this.inverterId,
    super.key,
    this.days = defaultAveragePeriod,
  });

  final int plantId;
  final int inverterId;

  /// The period the average day is made from ("Período da média").
  final int days;

  @override
  ConsumerState<ModesSection> createState() => ModesSectionState();
}

class ModesSectionState extends ConsumerState<ModesSection> {
  ModesChoice _choice = const ModesChoice();
  bool _loaded = false;
  int _count = 0;
  int _committedCount = 0;
  Timer? _timer;
  ModesReport? _last;
  bool _showAll = false;
  bool _defaultsApplied = false;
  int _loadToken = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_loadChoice());
  }

  @override
  void didUpdateWidget(ModesSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.inverterId != widget.inverterId ||
        oldWidget.plantId != widget.plantId) {
      _timer?.cancel();
      _last = null;
      _loaded = false;
      _defaultsApplied = false;
      unawaited(_loadChoice());
    } else if (oldWidget.days != widget.days) {
      // The numbers of another period are not the ones of this one: not even
      // for a moment under its name.
      _last = null;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _loadChoice() async {
    final token = ++_loadToken;
    final choice = await ref
        .read(modesPrefsStoreProvider)
        .load(widget.plantId, widget.inverterId);
    if (!mounted || token != _loadToken) {
      return;
    }
    setState(() {
      _choice = choice;
      _count = choice.count ?? 0;
      _committedCount = _count;
      _loaded = true;
      _defaultsApplied = choice.count != null;
    });
  }

  void _save(ModesChoice choice) {
    _choice = choice;
    unawaited(
      ref
          .read(modesPrefsStoreProvider)
          .save(widget.plantId, widget.inverterId, choice),
    );
  }

  ModesQuery get _query => ModesQuery(
    widget.plantId,
    widget.inverterId,
    _choice.solar ? _committedCount : 0,
    _choice.solar ? _choice.wp : null,
    widget.days,
  );

  /// Used by the screen's pull-to-refresh.
  Future<void> refresh() async {
    final provider = modesProvider(_query);
    ref.invalidate(provider);
    try {
      await ref.read(provider.future);
    } catch (_) {
      // The error is shown by the section itself.
    }
  }

  void _toggleSolar(bool on, ModesReport? report) {
    _timer?.cancel();
    setState(() {
      final fallback = _choice.count ?? report?.panels.defaultCount ?? 0;
      _count = on ? fallback : _count;
      _committedCount = _count;
      _defaultsApplied = on && (_choice.count != null || report != null);
      _save(
        ModesChoice(
          a: _choice.a,
          b: _choice.b,
          mode: _choice.mode,
          solar: on,
          count: on ? fallback : _choice.count,
          wp: _choice.wp,
        ),
      );
    });
  }

  void _changeCount(int delta, int max) {
    final next = (_count + delta).clamp(0, max);
    if (next == _count) {
      return;
    }
    setState(() => _count = next);
    _timer?.cancel();
    _timer = Timer(_debounce, () {
      if (!mounted) {
        return;
      }
      setState(() {
        _committedCount = _count;
        _save(_choice.copyWith(count: _count));
      });
    });
  }

  void _changeWp(int wp) {
    setState(() => _save(_choice.copyWith(wp: wp)));
  }

  void _pick(
    ModesReport report,
    ModesScenario current,
    ModesScenario other,
    String key,
    bool isA,
  ) {
    // Picking the scenario shown on the other side swaps the two.
    final a = isA ? key : (key == other.key ? current.key : other.key);
    final b = isA ? (key == other.key ? current.key : other.key) : key;
    setState(
      () => _save(
        ModesChoice(
          a: a,
          b: b,
          mode: report.current.modeKey ?? '',
          solar: _choice.solar,
          count: _choice.count,
          wp: _choice.wp,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) {
      return const LoadingPanel();
    }
    final async = ref.watch(modesProvider(_query));
    final fresh = async.hasValue ? async.value : null;
    if (fresh != null) {
      _last = fresh;
      if (_choice.solar && !_defaultsApplied) {
        _defaultsApplied = true;
        final value = fresh.panels.defaultCount;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            setState(() {
              _count = value;
              _committedCount = value;
              _save(_choice.copyWith(count: value));
            });
          }
        });
      }
    }
    final report = fresh ?? _last;
    final loading = async.isLoading;
    if (report == null) {
      if (async.hasError) {
        return ErrorPanel(
          error: async.error!,
          retryLabel: 'Tentar de novo',
          onRetry: () => ref.invalidate(modesProvider(_query)),
        );
      }
      return AverageCalculating(days: widget.days);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (loading)
          Semantics(
            label: 'Atualizando a comparação',
            child: const LinearProgressIndicator(minHeight: 3),
          )
        else
          const SizedBox(height: 3),
        const SizedBox(height: 12),
        if (async.hasError && !loading) ...[
          ErrorPanel(
            error: async.error!,
            retryLabel: 'Tentar de novo',
            onRetry: () => ref.invalidate(modesProvider(_query)),
          ),
          const SizedBox(height: 12),
        ],
        _header(context, report),
        const SizedBox(height: 12),
        if (!report.isOk)
          _notReady(context, report)
        else
          ..._content(context, report),
      ],
    );
  }

  Widget _header(BuildContext context, ModesReport report) {
    final theme = Theme.of(context);
    final notice = modesHistoryNotice(
      requested: report.daysRequested,
      withData: report.daysWithData,
      firstDay: report.firstDay,
      complete: report.daysUsed,
    );
    final subtitle = [
      if (report.inverterName != null) report.inverterName!,
      if (report.bankLabel != null) 'banco ${report.bankLabel}',
    ].join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Modos de operação', style: theme.textTheme.titleLarge),
        if (subtitle.isNotEmpty)
          Text(
            subtitle,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        const SizedBox(height: 4),
        Text(
          'Compare dois jeitos de usar este inversor e veja o que muda na conta de luz, na reserva e na vida da bateria.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'O dia médio vem ${averagePeriodPhrase(report.daysRequested ?? widget.days)}.',
          key: const ValueKey('modes-period'),
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        if (notice != null) ...[
          const SizedBox(height: 8),
          AverageNotice(key: const ValueKey('average-notice-0'), text: notice),
        ],
      ],
    );
  }

  Widget _notReady(BuildContext context, ModesReport report) {
    final missingBank = report.status == 'bank_missing';
    final message = (report.message ?? '').isNotEmpty
        ? report.message!
        : 'Ainda não foi possível montar a comparação para este inversor.';
    return Semantics(
      container: true,
      liveRegion: true,
      child: EmptyPanel(
        title: missingBank
            ? 'Falta cadastrar as baterias'
            : report.status == 'insufficient_history'
            ? 'Ainda sem histórico suficiente'
            : 'Comparação indisponível',
        message: message,
        icon: missingBank
            ? Icons.battery_unknown_rounded
            : Icons.hourglass_empty_rounded,
      ),
    );
  }

  List<Widget> _content(BuildContext context, ModesReport report) {
    final pair = report.resolvePair(
      (_choice.mode ?? '') == (report.current.modeKey ?? '') ? _choice.a : null,
      (_choice.mode ?? '') == (report.current.modeKey ?? '') ? _choice.b : null,
    )!;
    final a = pair.$1;
    final b = pair.$2;
    const gap = SizedBox(height: 14);
    return [
      _CurrentBanner(current: report.current),
      if ((report.provenanceText ?? '').isNotEmpty) ...[
        const SizedBox(height: 10),
        _Expandable(text: report.provenanceText!),
      ],
      gap,
      _solarCard(context, report),
      gap,
      _highlights(context, report),
      gap,
      _pickers(context, report, a, b),
      const SizedBox(height: 10),
      _PairSummary(text: report.summaryFor(a.key, b.key)),
      gap,
      _ComparisonTable(report: report, a: a, b: b),
      gap,
      _card(
        context,
        title: 'Quem atende a casa, por dia',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ModesBalanceBar(scenario: a),
            const SizedBox(height: 14),
            ModesBalanceBar(scenario: b),
          ],
        ),
      ),
      gap,
      _card(
        context,
        title: 'Bateria e rede, hora a hora',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ModesChartLegend(labelA: a.label, labelB: b.label),
            const SizedBox(height: 12),
            ModesLineChart(
              title: 'Carga da bateria em 3 dias de rotina',
              hint: 'Quanto a bateria tem a cada hora, em %.',
              unit: '%',
              a: a.socSeries,
              b: b.socSeries,
              labelA: a.label,
              labelB: b.label,
            ),
            const SizedBox(height: 16),
            ModesLineChart(
              title: 'Energia da rede por hora',
              hint: 'Quanto vem da rede em cada hora, incluindo carregar a bateria.',
              unit: 'kWh',
              a: a.gridSeries,
              b: b.gridSeries,
              labelA: a.label,
              labelB: b.label,
              maxY: _gridMax([a, b]),
            ),
          ],
        ),
      ),
      gap,
      _sentences(context, report, a, b),
      const SizedBox(height: 8),
      TextButton.icon(
        onPressed: () => setState(() => _showAll = !_showAll),
        icon: Icon(_showAll ? Icons.expand_less : Icons.expand_more),
        label: Text(
          _showAll ? 'Ocultar os outros modos' : 'Ver todos os modos',
        ),
      ),
      if (_showAll) _miniCards(context, report),
      if ((report.disclaimer ?? '').isNotEmpty) ...[
        const SizedBox(height: 12),
        Text(
          report.disclaimer!,
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ],
    ];
  }

  double _gridMax(List<ModesScenario> list) {
    var peak = 0.0;
    for (final item in list) {
      for (final value in item.gridSeries) {
        peak = math.max(peak, value);
      }
    }
    return math.max(1, (peak * 10).ceilToDouble() / 10);
  }

  Widget _card(
    BuildContext context, {
    required String title,
    required Widget child,
  }) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(title, style: Theme.of(context).textTheme.titleMedium),
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    ),
  );

  Widget _solarCard(BuildContext context, ModesReport report) {
    final theme = Theme.of(context);
    final panels = report.panels;
    final wp = _choice.wp ?? panels.moduleWp;
    final options = {...panels.allowedModuleWp, wp}.toList()..sort();
    return Card(
      child: Column(
        children: [
          SwitchListTile.adaptive(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 4,
            ),
            value: _choice.solar,
            onChanged: (value) => _toggleSolar(value, _last),
            title: const Text(
              'Simular placas solares dedicadas a este sistema',
            ),
            subtitle: const Text(
              'Só uma simulação: mostra como os modos ficariam com placas. Nada é mudado no seu inversor.',
            ),
            secondary: const Icon(Icons.solar_power_rounded),
          ),
          if (_choice.solar)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 16,
                    runSpacing: 12,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Placas simuladas',
                            style: theme.textTheme.labelMedium,
                          ),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton.filledTonal(
                                tooltip: 'Menos uma placa',
                                onPressed: _count <= 0
                                    ? null
                                    : () => _changeCount(-1, panels.maxCount),
                                icon: const Icon(Icons.remove),
                              ),
                              Semantics(
                                liveRegion: true,
                                label: '$_count placas',
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    minWidth: 52,
                                  ),
                                  child: Text(
                                    '$_count',
                                    textAlign: TextAlign.center,
                                    style: theme.textTheme.titleLarge,
                                  ),
                                ),
                              ),
                              IconButton.filledTonal(
                                tooltip: 'Mais uma placa',
                                onPressed: _count >= panels.maxCount
                                    ? null
                                    : () => _changeCount(1, panels.maxCount),
                                icon: const Icon(Icons.add),
                              ),
                            ],
                          ),
                        ],
                      ),
                      SizedBox(
                        width: 190,
                        child: DropdownButtonFormField<int>(
                          key: ValueKey('wp-$wp'),
                          initialValue: wp,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Potência de cada placa',
                          ),
                          items: [
                            for (final option in options)
                              DropdownMenuItem(
                                value: option,
                                child: Text('$option Wp'),
                              ),
                          ],
                          onChanged: (value) {
                            if (value != null) {
                              _changeWp(value);
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _count == 0
                        ? 'Sem placas, o resultado é o de hoje.'
                        : '${formatDecimal(_count * wp / 1000, 2)} kWp com placas de $wp Wp'
                              '${panels.registeredModules > 0 ? ' (${panels.registeredModules} cadastradas hoje)' : ''}.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _highlights(BuildContext context, ModesReport report) {
    final cards = [
      if (report.now != null)
        _HighlightCard(highlight: report.now!, icon: Icons.bolt_rounded),
      if (report.night != null)
        _HighlightCard(highlight: report.night!, icon: Icons.nightlight_round),
    ];
    if (cards.isEmpty) {
      return const SizedBox.shrink();
    }
    return LayoutBuilder(
      builder: (context, constraints) => constraints.maxWidth >= 420
          ? IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < cards.length; i++) ...[
                    if (i > 0) const SizedBox(width: 10),
                    Expanded(child: cards[i]),
                  ],
                ],
              ),
            )
          : Column(
              children: [
                for (var i = 0; i < cards.length; i++) ...[
                  if (i > 0) const SizedBox(height: 10),
                  cards[i],
                ],
              ],
            ),
    );
  }

  Widget _pickers(
    BuildContext context,
    ModesReport report,
    ModesScenario a,
    ModesScenario b,
  ) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text('Comparar', style: theme.textTheme.titleMedium),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _ScenarioField(
                    label: 'Primeiro',
                    scenario: a,
                    report: report,
                    solarCount: _count,
                    onPick: (key) => _pick(report, a, b, key, true),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 8),
                  child: Text('×', style: TextStyle(fontSize: 20)),
                ),
                Expanded(
                  child: _ScenarioField(
                    label: 'Segundo',
                    scenario: b,
                    report: report,
                    solarCount: _count,
                    onPick: (key) => _pick(report, b, a, key, false),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _sentences(
    BuildContext context,
    ModesReport report,
    ModesScenario a,
    ModesScenario b,
  ) {
    final theme = Theme.of(context);
    Widget para(String? lead, String? text) => text == null || text.isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text.rich(
              TextSpan(
                children: [
                  if (lead != null && lead.isNotEmpty)
                    TextSpan(
                      text: '$lead ',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  TextSpan(text: text),
                ],
              ),
              style: theme.textTheme.bodyMedium,
            ),
          );
    return _card(
      context,
      title: 'Em resumo',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          para(null, report.gridSentence),
          para(null, report.baselineSentence),
          para(report.tip?.title, report.tip?.body),
          para(report.life?.title, report.life?.body),
          para(null, report.cloudNote),
          for (final scenario in [a, b])
            if (scenario.noteBody.isNotEmpty)
              para('${scenario.label}:', scenario.noteBody),
        ],
      ),
    );
  }

  Widget _miniCards(BuildContext context, ModesReport report) => LayoutBuilder(
    builder: (context, constraints) {
      final columns = constraints.maxWidth >= 720
          ? 3
          : constraints.maxWidth >= 440
          ? 2
          : 1;
      final width = (constraints.maxWidth - 10 * (columns - 1)) / columns;
      return Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final scenario in report.scenarios)
            SizedBox(
              width: width,
              child: _MiniCard(scenario: scenario, hour: report.nightHour),
            ),
        ],
      );
    },
  );
}

class _CurrentBanner extends StatelessWidget {
  const _CurrentBanner({required this.current});

  final ModesCurrent current;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = current.modeLabel;
    return Semantics(
      container: true,
      label:
          '${current.title}${label == null ? '' : ' $label'}. ${current.detail}',
      child: ExcludeSemantics(
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: theme.colorScheme.primaryContainer.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(current.title, style: theme.textTheme.bodySmall),
              if (label != null)
                Text(
                  label,
                  style: theme.textTheme.headlineMedium?.copyWith(
                    color: theme.colorScheme.primary,
                  ),
                ),
              if (current.detail.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(current.detail, style: theme.textTheme.bodyMedium),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Expandable extends StatefulWidget {
  const _Expandable({required this.text});

  final String text;

  @override
  State<_Expandable> createState() => _ExpandableState();
}

class _ExpandableState extends State<_Expandable> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.text,
          maxLines: _open ? null : 3,
          overflow: _open ? TextOverflow.visible : TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              minimumSize: const Size(48, 40),
            ),
            onPressed: () => setState(() => _open = !_open),
            child: Text(_open ? 'Ver menos' : 'Ver mais'),
          ),
        ),
      ],
    );
  }
}

class _HighlightCard extends StatelessWidget {
  const _HighlightCard({required this.highlight, required this.icon});

  final ModesHighlight highlight;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      container: true,
      label: '${highlight.title}: ${highlight.value}. ${highlight.detail}',
      child: ExcludeSemantics(
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(icon, size: 18, color: theme.colorScheme.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        highlight.title,
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(highlight.value, style: theme.textTheme.titleLarge),
                const SizedBox(height: 4),
                Text(
                  highlight.detail,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ScenarioField extends StatelessWidget {
  const _ScenarioField({
    required this.label,
    required this.scenario,
    required this.report,
    required this.solarCount,
    required this.onPick,
  });

  final String label;
  final ModesScenario scenario;
  final ModesReport report;
  final int solarCount;
  final ValueChanged<String> onPick;

  Future<void> _open(BuildContext context) async {
    final key = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => _ScenarioSheet(
        report: report,
        selected: scenario.key,
        panelCount: report.panels.count > 0 ? report.panels.count : solarCount,
      ),
    );
    if (key != null) {
      onPick(key);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = '${scenario.label}${scenario.isCurrent ? ' (agora)' : ''}';
    return Semantics(
      button: true,
      label: '$label cenário: $text. Toque para trocar.',
      child: ExcludeSemantics(
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _open(context),
          child: InputDecorator(
            decoration: InputDecoration(
              labelText: label,
              suffixIcon: const Icon(Icons.arrow_drop_down),
            ),
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyLarge,
            ),
          ),
        ),
      ),
    );
  }
}

class _ScenarioSheet extends StatelessWidget {
  const _ScenarioSheet({
    required this.report,
    required this.selected,
    required this.panelCount,
  });

  final ModesReport report;
  final String selected;
  final int panelCount;

  @override
  Widget build(BuildContext context) {
    final today = report.scenarios.where((s) => !s.panels).toList();
    final withPanels = report.scenarios.where((s) => s.panels).toList();
    Widget group(String title, List<ModesScenario> items) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
          child: Semantics(
            header: true,
            child: Text(title, style: Theme.of(context).textTheme.titleSmall),
          ),
        ),
        for (final item in items)
          ListTile(
            selected: item.key == selected,
            leading: Icon(
              item.key == selected
                  ? Icons.radio_button_checked
                  : Icons.radio_button_unchecked,
            ),
            title: Text('${item.label}${item.isCurrent ? ' (agora)' : ''}'),
            subtitle: item.description.isEmpty ? null : Text(item.description),
            onTap: () => Navigator.of(context).pop(item.key),
          ),
      ],
    );
    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            group('Hoje (sem placas)', today),
            if (withPanels.isNotEmpty)
              group(
                'Com $panelCount placa${panelCount == 1 ? '' : 's'}',
                withPanels,
              ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }
}

class _PairSummary extends StatelessWidget {
  const _PairSummary({required this.text});

  final String? text;

  @override
  Widget build(BuildContext context) {
    if (text == null || text!.isEmpty) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: theme.colorScheme.secondaryContainer.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Text(
          text!,
          style: theme.textTheme.bodyLarge?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _ComparisonTable extends StatelessWidget {
  const _ComparisonTable({
    required this.report,
    required this.a,
    required this.b,
  });

  final ModesReport report;
  final ModesScenario a;
  final ModesScenario b;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rows = report.table;
    if (rows.isEmpty) {
      return const SizedBox.shrink();
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 560;
            final children = <Widget>[
              Semantics(
                header: true,
                child: Text(
                  'Em um dia típico',
                  style: theme.textTheme.titleMedium,
                ),
              ),
              const SizedBox(height: 10),
              _headerRow(context, wide),
            ];
            String? section;
            for (final row in rows) {
              if (row.section != section) {
                section = row.section;
                children.add(
                  Padding(
                    padding: const EdgeInsets.only(top: 14, bottom: 2),
                    child: Semantics(
                      header: true,
                      child: Text(
                        row.section.toUpperCase(),
                        style: theme.textTheme.labelMedium?.copyWith(
                          letterSpacing: 1.2,
                          color: theme.colorScheme.primary,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                );
              }
              children.add(_row(context, row, wide));
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: children,
            );
          },
        ),
      ),
    );
  }

  Widget _headerCell(BuildContext context, ModesScenario s, Color color) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                s.label,
                style: theme.textTheme.titleSmall,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        if (s.isCurrent)
          Text(
            'agora',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
      ],
    );
  }

  Widget _headerRow(BuildContext context, bool wide) => Row(
    children: [
      if (wide) const Expanded(flex: 5, child: SizedBox.shrink()),
      Expanded(flex: 3, child: _headerCell(context, a, modesColorA)),
      const SizedBox(width: 8),
      Expanded(flex: 3, child: _headerCell(context, b, modesColorB)),
    ],
  );

  Widget _row(BuildContext context, ModesRow row, bool wide) {
    final best = uniqueBestScenario(row, [a.key, b.key]);
    final delta = deltaChip(row, a.key, b.key);
    final cellA = _Cell(
      cell: row.cellFor(a.key),
      best: best == a.key,
      delta: delta?.winner == a.key ? delta!.text : null,
    );
    final cellB = _Cell(
      cell: row.cellFor(b.key),
      best: best == b.key,
      delta: delta?.winner == b.key ? delta!.text : null,
    );
    final label = Text(
      row.label,
      style: Theme.of(context).textTheme.bodyMedium,
    );
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: wide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(flex: 5, child: label),
                Expanded(flex: 3, child: cellA),
                const SizedBox(width: 8),
                Expanded(flex: 3, child: cellB),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                label,
                const SizedBox(height: 4),
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: cellA),
                      const SizedBox(width: 8),
                      Expanded(child: cellB),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

class _Cell extends StatelessWidget {
  const _Cell({required this.cell, required this.best, this.delta});

  final ModesCell? cell;
  final bool best;
  final String? delta;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = cell == null || !cell!.applies ? '—' : cell!.text;
    final sub = cell == null || !cell!.applies ? null : cell!.sub;
    return Semantics(
      container: true,
      label: [
        text,
        ?sub,
        if (best) 'melhor opção',
        if (delta != null) 'diferença $delta',
      ].join(', '),
      child: ExcludeSemantics(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: best
                ? theme.colorScheme.primary.withValues(alpha: 0.14)
                : theme.colorScheme.surfaceContainerHighest.withValues(
                    alpha: 0.5,
                  ),
            borderRadius: BorderRadius.circular(12),
            border: best
                ? Border.all(color: theme.colorScheme.primary, width: 1.2)
                : null,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (best) ...[
                    Icon(
                      Icons.check_circle,
                      size: 14,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 4),
                  ],
                  Flexible(
                    child: Text(
                      text,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              if (sub != null)
                Text(
                  sub,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              if (delta != null)
                Container(
                  margin: const EdgeInsets.only(top: 4),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primary,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    delta!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniCard extends StatelessWidget {
  const _MiniCard({required this.scenario, required this.hour});

  final ModesScenario scenario;
  final int? hour;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final reserveLabel = hour == null
        ? 'Reserva à noite'
        : 'Reserva às ${hour}h';
    Widget line(String label, String value) => Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        children: [
          Expanded(child: Text(label, style: theme.textTheme.bodySmall)),
          Text(
            value,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
    return Semantics(
      container: true,
      label:
          '${scenario.label}${scenario.isCurrent ? ', modo atual' : ''}. '
          'Rede por dia ${scenario.gridText}. $reserveLabel ${scenario.reserveText}. '
          'Vida até 80% ${scenario.lifeText}.',
      child: ExcludeSemantics(
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${scenario.label}${scenario.isCurrent ? ' · agora' : ''}',
                  style: theme.textTheme.titleSmall,
                ),
                line('Rede por dia', scenario.gridText),
                line(reserveLabel, scenario.reserveText),
                line('Vida até 80%', scenario.lifeText),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
