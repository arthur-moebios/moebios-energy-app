import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../../../shared/app_widgets.dart';
import '../common/average_period.dart';
import '../common/average_period_view.dart';
import '../common/inverter_picker.dart';
import '../common/sun_rest_style.dart';
import '../day/day_style.dart';
import '../history/history_cards.dart';
import 'mode_models.dart';
import 'mode_prefs.dart';
import 'modes_cards.dart';
import 'modes_plan.dart';

const _debounce = Duration(milliseconds: 400);

/// "Modos": compares how the inverter works in each mode, in charts, one
/// question for each card, with the words and the numbers of the website.
///
/// The accounts are the server's; the section chooses what to show and how to
/// say it (`modes_plan.dart`) and keeps what the owner chose for this inverter
/// (the pair of modes to compare and the simulated panels).
class ModesSection extends ConsumerStatefulWidget {
  const ModesSection({
    required this.plantId,
    required this.inverterId,
    super.key,
    this.days = defaultAveragePeriod,
    this.inverters = const [],
    this.onInverter,
    this.onPeriod,
  });

  final int plantId;
  final int inverterId;

  /// The period the average day is made from ("Período da média").
  final int days;

  /// The inverters of the plant, for "Qual inversor" (hidden with one).
  final List<({int id, String name})> inverters;
  final ValueChanged<int>? onInverter;
  final ValueChanged<int>? onPeriod;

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

  /// "Comparar … com …": the pair is kept with the mode the inverter is in, so
  /// a change of mode starts over from the server's pair. The same mode on
  /// both sides is not a comparison: the second one becomes the first mode of
  /// the list that is not the first.
  void _pick(CurveCardData curve, ModesReport report, bool first, String key) {
    final a = first ? key : curve.a.key;
    final b0 = first ? curve.b.key : key;
    final b = a == b0
        ? report.scenarios.map((s) => s.key).firstWhere((k) => k != a)
        : b0;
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
    final failed = async.hasError && !loading;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _top(
          context,
          report,
          loading: loading && report != null,
          failed: failed && report != null,
        ),
        const SizedBox(height: 14),
        ..._body(context, report, async),
      ],
    );
  }

  // ---------------------------------------------------------------- the top

  Widget _top(
    BuildContext context,
    ModesReport? report, {
    required bool loading,
    required bool failed,
  }) {
    final theme = Theme.of(context);
    final colors = SunRestColors.of(context);
    final panels = report?.panels ?? const ModesPanels();
    final notice = report == null
        ? null
        : modesHistoryNotice(
            requested: report.daysRequested,
            withData: report.daysWithData,
            firstDay: report.firstDay,
            complete: report.daysUsed,
          );
    final help = theme.textTheme.bodySmall?.copyWith(
      fontSize: 11.5,
      height: 1.4,
      color: colors.muted,
    );
    final label = theme.textTheme.bodyMedium?.copyWith(
      fontSize: 13,
      fontWeight: FontWeight.w600,
      color: colors.restInk,
    );
    return ReportCard(
      key: const ValueKey('modes-controls'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              'Compare os modos de operação',
              style: theme.textTheme.titleLarge?.copyWith(height: 1.25),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Veja quanto da rede cada modo usaria num dia comum e quanto tempo a bateria seguraria a casa se a rede caísse. Tudo aqui é estimativa, feita com o seu dia médio medido. Nada muda no seu inversor.',
            style: theme.textTheme.bodyMedium?.copyWith(
              fontSize: 13.5,
              height: 1.5,
              color: colors.muted,
            ),
          ),
          if (widget.inverters.length > 1 && widget.onInverter != null) ...[
            const SizedBox(height: 14),
            Text('Qual inversor', style: label),
            const SizedBox(height: 6),
            InverterPicker(
              keyPrefix: 'modes',
              inverters: widget.inverters,
              inverterId: widget.inverterId,
              onChanged: (id) {
                if (id != null) {
                  widget.onInverter!(id);
                }
              },
            ),
          ],
          if (report?.bankLabel != null) ...[
            const SizedBox(height: 6),
            Text(
              'Banco de baterias: ${report!.bankLabel}',
              key: const ValueKey('modes-bank'),
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 12.5,
                color: colors.muted,
              ),
            ),
          ],
          if (widget.onPeriod != null) ...[
            const SizedBox(height: 14),
            AveragePeriodSelector(
              key: const ValueKey('modes-period-selector'),
              days: widget.days,
              onChanged: widget.onPeriod!,
              notices: [?notice],
            ),
          ],
          const SizedBox(height: 14),
          _solarSwitch(context, report),
          if (_choice.solar) _panelFields(context, panels, label, help),
          if (loading || failed) ...[
            const SizedBox(height: 12),
            _Status(
              key: const ValueKey('modes-status'),
              text: loading ? 'Atualizando a comparação…' : 'Não foi possível atualizar agora. Mostrando os últimos números carregados.',
              error: failed,
              onRetry: failed
                  ? () => ref.invalidate(modesProvider(_query))
                  : null,
            ),
          ],
        ],
      ),
    );
  }

  Widget _solarSwitch(BuildContext context, ModesReport? report) {
    final theme = Theme.of(context);
    final colors = SunRestColors.of(context);
    return Material(
      color: colors.soft,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: colors.rule),
      ),
      child: InkWell(
        key: const ValueKey('modes-solar'),
        borderRadius: BorderRadius.circular(14),
        onTap: () => _toggleSolar(!_choice.solar, report ?? _last),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Simular com placas',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Opcional. Sem ligar, a comparação usa só o que foi medido, sem sol. Ligue para ver também cada modo com placas e quanto de rede elas economizariam.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 11.5,
                        height: 1.4,
                        color: colors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Switch(
                value: _choice.solar,
                onChanged: (value) => _toggleSolar(value, report ?? _last),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _panelFields(
    BuildContext context,
    ModesPanels panels,
    TextStyle? label,
    TextStyle? help,
  ) {
    final theme = Theme.of(context);
    final colors = SunRestColors.of(context);
    final wp = _choice.wp ?? panels.moduleWp;
    final options = {...panels.allowedModuleWp, wp}.toList()..sort();
    final registered = panels.registeredModules;
    final kw = mFmt(_count * wp / 1000, 2);
    final stepper = ButtonStyle(
      padding: WidgetStateProperty.all(EdgeInsets.zero),
      shape: WidgetStateProperty.all(
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Quantas placas', style: label),
          const SizedBox(height: 6),
          Row(
            children: [
              SizedBox(
                width: 48,
                height: 48,
                child: OutlinedButton(
                  key: const ValueKey('modes-less'),
                  style: stepper,
                  onPressed: _count <= 0
                      ? null
                      : () => _changeCount(-1, panels.maxCount),
                  child: Semantics(
                    label: 'Uma placa a menos',
                    child: const Text('−', style: TextStyle(fontSize: 22)),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Semantics(
                  liveRegion: true,
                  label: '$_count ${mUnit(_count, 'placa', 'placas')}',
                  child: Container(
                    key: const ValueKey('modes-count'),
                    height: 48,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      border: Border.all(color: colors.rule),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: ExcludeSemantics(
                      child: Text(
                        '$_count',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontSize: 18,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              SizedBox(
                width: 48,
                height: 48,
                child: OutlinedButton(
                  key: const ValueKey('modes-more'),
                  style: stepper,
                  onPressed: _count >= panels.maxCount
                      ? null
                      : () => _changeCount(1, panels.maxCount),
                  child: Semantics(
                    label: 'Uma placa a mais',
                    child: const Text('+', style: TextStyle(fontSize: 22)),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            registered > 0
                ? 'Hoje há $registered ${mUnit(registered, 'placa instalada', 'placas instaladas')}.'
                : 'Quantidade recomendada para este inversor.',
            style: help,
          ),
          const SizedBox(height: 14),
          Text('Potência de cada placa', style: label),
          const SizedBox(height: 6),
          DropdownButtonFormField<int>(
            key: ValueKey('modes-watts-$wp'),
            initialValue: wp,
            isExpanded: true,
            decoration: const InputDecoration(
              contentPadding: EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 14,
              ),
            ),
            items: [
              for (final option in options)
                DropdownMenuItem(value: option, child: Text('$option W')),
            ],
            onChanged: (value) {
              if (value != null) {
                _changeWp(value);
              }
            },
          ),
          const SizedBox(height: 6),
          Text('Só vale para esta comparação.', style: help),
          const SizedBox(height: 12),
          Text(
            '$kw kW de placas${_count > 0 ? ' ($_count ${mUnit(_count, 'placa', 'placas')} de $wp W)' : ''}. É uma estimativa${_count == 0 ? '. Com 0 placas o resultado é o de hoje' : ''}.',
            key: const ValueKey('modes-sunline'),
            style: theme.textTheme.bodyMedium?.copyWith(
              fontSize: 13,
              height: 1.5,
              color: colors.restInk,
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------- the body

  List<Widget> _body(
    BuildContext context,
    ModesReport? report,
    AsyncValue<ModesReport> async,
  ) {
    if (report == null) {
      if (async.hasError) {
        final error = async.error!;
        final session =
            error is DioException && error.response?.statusCode == 401;
        return [
          if (session)
            ErrorPanel(
              error: error,
              retryLabel: 'Tentar de novo',
              onRetry: () => ref.invalidate(modesProvider(_query)),
            )
          else
            HistoryStateCard(
              title: 'Não foi possível carregar a comparação',
              text: 'A conexão falhou ou o servidor demorou a responder. Seus dados continuam guardados.',
              onRetry: () => ref.invalidate(modesProvider(_query)),
            ),
        ];
      }
      return [AverageCalculating(days: widget.days)];
    }
    if (!report.isOk) {
      return [
        Semantics(
          container: true,
          liveRegion: true,
          child: HistoryStateCard(
            title: 'Ainda não dá para simular',
            text: report.message ?? 'Ainda não há dados suficientes.',
          ),
        ),
      ];
    }
    final plan = ModesPlan(report, periodFallback: widget.days);
    final saved = _choice.a != null && _choice.b != null
        ? (a: _choice.a!, b: _choice.b!, mode: _choice.mode)
        : null;
    final sources = plan.sources();
    final grid = plan.grid();
    final outage = plan.outage();
    final curve = plan.curve(savedPair: saved);
    const gap = SizedBox(height: 14);
    return [
      ModesNowCard(data: plan.now()),
      if (sources != null) ...[gap, ModesSourcesCard(data: sources)],
      if (grid != null) ...[gap, ModesGridCard(data: grid)],
      if (outage != null) ...[gap, ModesOutageCard(data: outage)],
      if (curve != null) ...[
        gap,
        ModesCurveCard(
          data: curve,
          onPick: (first, key) => _pick(curve, report, first, key),
        ),
      ],
      gap,
      ModesFold(data: plan.fold()),
    ];
  }
}

/// The line under the controls: what is going on, and "Tentar de novo".
class _Status extends StatelessWidget {
  const _Status({
    required this.text,
    required this.error,
    super.key,
    this.onRetry,
  });

  final String text;
  final bool error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = SunRestColors.of(context);
    final ink = error ? colors.warn : colors.muted;
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
        decoration: BoxDecoration(
          color: error ? colors.warnSoft : colors.soft,
          border: error ? Border.all(color: colors.warnBorder) : null,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              text,
              style: TextStyle(fontSize: 13, height: 1.45, color: ink),
            ),
            if (!error) ...[
              const SizedBox(height: 8),
              const LinearProgressIndicator(minHeight: 3),
            ],
            if (onRetry != null) ...[
              const SizedBox(height: 6),
              TextButton(
                onPressed: onRetry,
                child: const Text('Tentar de novo'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
