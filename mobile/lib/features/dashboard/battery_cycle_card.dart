import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../shared/app_widgets.dart';
import '../../shared/formatters.dart';
import 'battery_cycle_models.dart';

/// "2,1 kWh"; a missing number is "—".
String cycleKwh(double? value) =>
    value == null ? '—' : formatValue(value, decimals: 1, suffix: ' kWh');

/// "3,5 h" or "4 h"; a missing number is "—".
String cycleHours(double? value) {
  if (value == null) {
    return '—';
  }
  final text = formatValue(value, decimals: 1);
  return '${text.endsWith(',0') ? text.substring(0, text.length - 2) : text} h';
}

String cyclePercent(double? value) =>
    formatValue(value, decimals: 0, suffix: '%');

/// "SoC 100% → mín 62% (22:50)", only for the stretch in which the battery
/// was in use.
String batteryUseSocLine(BatteryUse? use) {
  final at = use?.socMinAtLabel;
  return 'SoC ${cyclePercent(use?.socStartPercent)} → '
      'mín ${cyclePercent(use?.socMinPercent)}'
      '${at == null ? '' : ' ($at)'}';
}

/// "Consumo 8,7 kWh · Carregou 2,3 kWh" for the grid-connected stretch.
String gridConnectedLine(GridConnected? grid) =>
    'Consumo ${cycleKwh(grid?.consumptionKwh)} · '
    'Carregou ${cycleKwh(grid?.chargedKwh)}';

/// Quick access to the last complete battery cycle (16h→16h, Brasília) on
/// the home screen: per inverter, how long the battery was in use and how
/// long the house only consumed with the grid connected.
///
/// Hidden while loading and whenever the server has no cycle (404 or any
/// error), so an older server never breaks the screen.
class BatteryCycleCard extends ConsumerStatefulWidget {
  const BatteryCycleCard({required this.plantId, this.now, super.key});

  final int plantId;

  /// Clock used to name the cycle ("de ontem", "de hoje"); tests pass a
  /// fixed instant, the app uses the device clock.
  final DateTime? now;

  @override
  ConsumerState<BatteryCycleCard> createState() => _BatteryCycleCardState();
}

class _BatteryCycleCardState extends ConsumerState<BatteryCycleCard> {
  /// Requested cycle (yyyy-MM-dd); null asks for the last complete one.
  String? _date;

  /// What is on screen; kept while another cycle loads or fails to load.
  BatteryCycle? _shown;

  static bool _hasContent(BatteryCycle cycle) =>
      cycle.label.isNotEmpty || cycle.inverters.isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final query = BatteryCycleQuery(widget.plantId, _date);
    final async = ref.watch(batteryCycleProvider(query));
    final loaded = async.value;
    final usable = loaded != null && _hasContent(loaded) ? loaded : null;
    if (usable != null) {
      _shown = usable;
    }
    final cycle = usable ?? _shown;
    final loading = usable == null && async.isLoading;
    final failed = usable == null && !async.isLoading;

    return AnimatedSize(
      duration: const Duration(milliseconds: 220),
      alignment: Alignment.topCenter,
      child: cycle == null
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: _card(
                context,
                cycle,
                loading: loading,
                failed: failed,
                retry: () => ref.invalidate(batteryCycleProvider(query)),
              ),
            ),
    );
  }

  /// "de hoje" / "de ontem" by the cycle's start date in Brasília (UTC-3, no
  /// daylight saving), otherwise "de DD/MM".
  String _title(BatteryCycle cycle) {
    final date = cycle.cycleDate;
    if (date == null || date.length < 10) {
      return 'Bateria · último ciclo';
    }
    final brasilia = (widget.now ?? DateTime.now()).toUtc().subtract(
      const Duration(hours: 3),
    );
    String day(DateTime value) =>
        '${value.year.toString().padLeft(4, '0')}-'
        '${value.month.toString().padLeft(2, '0')}-'
        '${value.day.toString().padLeft(2, '0')}';
    final start = date.substring(0, 10);
    if (start == day(brasilia)) {
      return 'Bateria · ciclo de hoje';
    }
    if (start == day(brasilia.subtract(const Duration(days: 1)))) {
      return 'Bateria · ciclo de ontem';
    }
    return 'Bateria · ciclo de ${start.substring(8, 10)}/${start.substring(5, 7)}';
  }

  void _go(String? date) {
    if (date != null) {
      setState(() => _date = date);
    }
  }

  void _openFullCycle(BatteryCycle cycle, BatteryCycleInverter inverter) {
    final date = cycle.cycleDate;
    if (date == null) {
      return;
    }
    ref
        .read(reportsLaunchProvider.notifier)
        .open(ReportsLaunch(date: date, inverterId: inverter.inverterId));
    context.go('/reports');
  }

  Widget _card(
    BuildContext context,
    BatteryCycle cycle, {
    required bool loading,
    required bool failed,
    required VoidCallback retry,
  }) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Card(
      key: const ValueKey('battery-cycle-card'),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_title(cycle), style: theme.textTheme.titleLarge),
            if (!cycle.complete) ...[
              const SizedBox(height: 6),
              const Align(
                alignment: Alignment.centerLeft,
                child: StatusBadge(
                  label: 'Em andamento até 16h',
                  color: AppTheme.orange,
                ),
              ),
            ],
            const SizedBox(height: 4),
            Row(
              children: [
                IconButton(
                  key: const ValueKey('battery-cycle-previous'),
                  tooltip: 'Ciclo anterior',
                  onPressed: cycle.previousDate == null || loading
                      ? null
                      : () => _go(cycle.previousDate),
                  icon: const Icon(Icons.chevron_left_rounded),
                ),
                Expanded(
                  child: Text(
                    cycle.label.isEmpty ? 'Ciclo de 16h a 16h' : cycle.label,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  key: const ValueKey('battery-cycle-next'),
                  tooltip: 'Próximo ciclo',
                  onPressed: cycle.nextDate == null || loading
                      ? null
                      : () => _go(cycle.nextDate),
                  icon: const Icon(Icons.chevron_right_rounded),
                ),
              ],
            ),
            if (loading)
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: LinearProgressIndicator(minHeight: 2),
              ),
            if (failed) ...[
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Não foi possível abrir este ciclo agora.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    ),
                  ),
                  TextButton(
                    key: const ValueKey('battery-cycle-retry'),
                    onPressed: retry,
                    child: const Text('Tentar de novo'),
                  ),
                ],
              ),
            ],
            if (cycle.inverters.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Sem leituras de bateria neste ciclo.',
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            for (var i = 0; i < cycle.inverters.length; i++) ...[
              const SizedBox(height: 10),
              _inverter(context, cycle, cycle.inverters[i], i),
            ],
            const SizedBox(height: 12),
            Text(
              'Janela de 16h a 16h, horário de Brasília.',
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
          ],
        ),
      ),
    );
  }

  Widget _inverter(
    BuildContext context,
    BatteryCycle cycle,
    BatteryCycleInverter inverter,
    int index,
  ) {
    final theme = Theme.of(context);
    final usage = inverter.usage;
    final grid = inverter.gridConnected;
    final readings = inverter.hasReadings;
    final showBattery =
        readings &&
        switch (usage) {
          BatteryUsage.battery || BatteryUsage.mixed => true,
          BatteryUsage.unknown => inverter.batteryUse != null,
          BatteryUsage.gridOnly => false,
        };
    final showGrid =
        readings &&
        switch (usage) {
          BatteryUsage.mixed => true,
          BatteryUsage.battery => (grid?.hours ?? 0) > 0,
          BatteryUsage.unknown => grid != null,
          BatteryUsage.gridOnly => false,
        };

    return Container(
      key: ValueKey('battery-cycle-inverter-${inverter.inverterId ?? index}'),
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        border: Border.all(color: theme.dividerColor),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(inverter.name, style: theme.textTheme.titleMedium),
          if (showBattery) ...[
            const SizedBox(height: 10),
            _batterySection(context, inverter.batteryUse),
          ],
          if (showGrid) ...[
            const SizedBox(height: 10),
            _gridSection(context, grid ?? const GridConnected()),
          ],
          if (readings && usage == BatteryUsage.gridOnly) ...[
            const SizedBox(height: 10),
            _gridOnlySection(context, grid),
          ],
          if (!readings ||
              (!showBattery &&
                  !showGrid &&
                  usage != BatteryUsage.gridOnly)) ...[
            const SizedBox(height: 8),
            Text('Sem leituras neste ciclo', style: theme.textTheme.bodyMedium),
          ],
          if (readings) ...[
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: ValueKey(
                  'battery-cycle-open-${inverter.inverterId ?? index}',
                ),
                onPressed: cycle.cycleDate == null
                    ? null
                    : () => _openFullCycle(cycle, inverter),
                icon: const Icon(Icons.bar_chart_rounded),
                label: const Text('Ver ciclo completo'),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _batterySection(BuildContext context, BatteryUse? use) {
    final theme = Theme.of(context);
    final periods = use?.periods ?? const <BatteryUsePeriod>[];
    final omitted = use?.periodsOmitted ?? 0;
    return _CycleSection(
      key: const ValueKey('cycle-battery-use'),
      icon: Icons.battery_charging_full_rounded,
      tint: AppTheme.purple,
      title: 'Bateria em uso · ${cycleHours(use?.hours)}',
      children: [
        if (periods.isNotEmpty || omitted > 0)
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final period in periods)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.purple.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    period.label ?? '—',
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              if (omitted > 0)
                Text(
                  omitted == 1
                      ? 'e mais 1 período'
                      : 'e mais $omitted períodos',
                  style: theme.textTheme.bodySmall,
                ),
            ],
          ),
        Text(
          'Descarregou ${cycleKwh(use?.dischargedKwh)}',
          style: theme.textTheme.bodyMedium,
        ),
        if ((use?.chargedKwh ?? 0) > 0)
          Text(
            'Carregou ${cycleKwh(use?.chargedKwh)}',
            style: theme.textTheme.bodyMedium,
          ),
        Text(batteryUseSocLine(use), style: theme.textTheme.bodyMedium),
      ],
    );
  }

  Widget _gridSection(BuildContext context, GridConnected grid) {
    final theme = Theme.of(context);
    return _CycleSection(
      key: const ValueKey('cycle-grid-connected'),
      icon: Icons.electrical_services_outlined,
      tint: const Color(0xFF536C78),
      title: 'Rede conectada · ${cycleHours(grid.hours)}',
      children: [
        Text(gridConnectedLine(grid), style: theme.textTheme.bodyMedium),
      ],
    );
  }

  Widget _gridOnlySection(BuildContext context, GridConnected? grid) {
    final theme = Theme.of(context);
    return _CycleSection(
      key: const ValueKey('cycle-grid-only'),
      icon: Icons.electrical_services_outlined,
      tint: const Color(0xFF536C78),
      title: 'Bateria não usada — rede conectada o ciclo todo',
      children: [
        Text(gridConnectedLine(grid), style: theme.textTheme.bodyMedium),
      ],
    );
  }
}

/// A tinted block of one inverter's cycle: an icon, a title and lines.
class _CycleSection extends StatelessWidget {
  const _CycleSection({
    required this.icon,
    required this.tint,
    required this.title,
    required this.children,
    super.key,
  });

  final IconData icon;
  final Color tint;
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: tint.withValues(alpha: 0.075),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(icon, size: 18, color: tint),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        for (final child in children) ...[const SizedBox(height: 6), child],
      ],
    ),
  );
}
