import 'package:flutter/material.dart';

import '../common/average_period_view.dart';
import '../common/inverter_picker.dart';
import '../common/sun_rest_style.dart';
import '../day/day_style.dart';
import '../planning/planning_controls.dart';
import '../planning/planning_models.dart';
import 'simulation_calc.dart';
import 'simulation_models.dart';

/// The choices of the Simulações tab, in the words of the website: which
/// inverter (or the whole plant), how many panels in all, the power of one
/// panel, the hours the battery has to last and, under them, the sun hours
/// the numbers are worked out for.
class SimulationControls extends StatefulWidget {
  const SimulationControls({
    required this.inverters,
    required this.inverterId,
    required this.countRaw,
    required this.hoursRaw,
    required this.panelWatts,
    required this.dayStartHour,
    required this.dayEndHour,
    required this.onInverter,
    required this.onCount,
    required this.onHours,
    required this.onPanelWatts,
    required this.onOpenPlanning,
    required this.period,
    required this.onPeriod,
    super.key,
    this.model,
    this.windowsText,
    this.notices = const [],
  });

  final List<({int id, String name})> inverters;

  /// Null for the whole plant.
  final int? inverterId;

  /// The text of "Quantas placas ao todo" and of "Horas que a bateria deve
  /// aguentar".
  final String countRaw;
  final String hoursRaw;
  final int panelWatts;
  final int dayStartHour;
  final int dayEndHour;
  final ValueChanged<int?> onInverter;
  final ValueChanged<String> onCount;
  final ValueChanged<String> onHours;
  final ValueChanged<int> onPanelWatts;
  final VoidCallback onOpenPlanning;

  /// The "Período da média" and what to say when an inverter has less history.
  final int period;
  final ValueChanged<int> onPeriod;
  final List<String> notices;

  /// What the answer on the screen says (null while it loads): the number of
  /// panels the steps start from, the one installed today and the hours.
  final SimulationModel? model;

  /// The sentence of the hours from the answer on the screen; while it loads
  /// the hours being asked for are said instead.
  final String? windowsText;

  @override
  State<SimulationControls> createState() => _SimulationControlsState();
}

class _SimulationControlsState extends State<SimulationControls> {
  late final TextEditingController _count = TextEditingController(
    text: widget.countRaw,
  );
  late final TextEditingController _hours = TextEditingController(
    text: widget.hoursRaw,
  );

  @override
  void didUpdateWidget(SimulationControls old) {
    super.didUpdateWidget(old);
    // "Simular com N placas", "Usar a recomendada" and the steps change the
    // text from outside.
    if (_count.text != widget.countRaw) {
      _count.text = widget.countRaw;
    }
    if (_hours.text != widget.hoursRaw) {
      _hours.text = widget.hoursRaw;
    }
  }

  @override
  void dispose() {
    _count.dispose();
    _hours.dispose();
    super.dispose();
  }

  /// "−" and "+": from the typed number, else from the simulated one.
  void _step(int by) {
    final base = widget.model?.stepBase ?? 1;
    widget.onCount('${(base + by).clamp(1, 200)}');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = SunRestColors.of(context);
    final model = widget.model;
    final sol = model?.sol;
    final options = {
      ...PlanningControls.panelOptions,
      widget.panelWatts,
    }.toList()..sort();
    final windows =
        widget.windowsText ??
        windowsSentence(
          widget.dayStartHour,
          widget.dayEndHour,
          widget.dayEndHour,
          widget.dayStartHour,
        );
    final label = theme.textTheme.bodyMedium?.copyWith(
      fontSize: 13,
      fontWeight: FontWeight.w700,
      color: colors.ink,
    );
    final help = theme.textTheme.bodySmall?.copyWith(
      fontSize: 11.5,
      color: colors.muted,
    );
    final ok = sol != null && sol.state == SolarState.ok;
    final typed = widget.countRaw.trim().isNotEmpty;
    final placeholder = ok
        ? (sol.panelCountInput == null
              ? '${sol.defaultModules} ${unit(sol.defaultModules, 'recomendada', 'recomendadas')}'
              : 'Ex.: 8')
        : 'Recomendada';
    final installed = ok && sol.today.count != null
        ? 'Hoje há ${sol.today.count!.round()} ${unit(sol.today.count, 'placa instalada', 'placas instaladas')}. '
        : '';
    final useRecommended = TextButton(
      key: const ValueKey('simulation-auto'),
      onPressed: () => widget.onCount(''),
      style: TextButton.styleFrom(
        minimumSize: const Size(44, 44),
        padding: const EdgeInsets.symmetric(horizontal: 4),
        foregroundColor: theme.colorScheme.primary,
      ),
      child: const Text(
        'Usar a recomendada',
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          decoration: TextDecoration.underline,
        ),
      ),
    );
    final Widget countHelp;
    if (ok) {
      countHelp = Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            installed +
                (sol.panelCountInput == null
                    ? 'Vazio usa a quantidade recomendada.'
                    : ''),
            style: help,
          ),
          if (sol.panelCountInput != null) useRecommended,
        ],
      );
    } else if (typed) {
      countHelp = Align(alignment: Alignment.centerLeft, child: useRecommended);
    } else {
      countHelp = Text(
        'Deixe vazio para usar a quantidade recomendada.',
        style: help,
      );
    }
    InputDecoration box(String hint) => InputDecoration(
      hintText: hint,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
    );
    return ReportCard(
      key: const ValueKey('simulation-controls'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.inverters.length > 1) ...[
            Text('Qual inversor', style: label),
            const SizedBox(height: 6),
            InverterPicker(
              keyPrefix: 'simulation',
              inverters: widget.inverters,
              inverterId: widget.inverterId,
              wholeOption: true,
              onChanged: widget.onInverter,
            ),
            const SizedBox(height: 14),
          ],
          AveragePeriodSelector(
            key: const ValueKey('simulation-period'),
            days: widget.period,
            onChanged: widget.onPeriod,
            notices: widget.notices,
          ),
          const SizedBox(height: 14),
          Text('Quantas placas ao todo', style: label),
          const SizedBox(height: 6),
          Row(
            children: [
              SizedBox(
                width: 48,
                height: 48,
                child: OutlinedButton(
                  key: const ValueKey('simulation-less'),
                  onPressed: () => _step(-1),
                  style: OutlinedButton.styleFrom(
                    padding: EdgeInsets.zero,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: Semantics(
                    label: 'Uma placa a menos',
                    child: const Text('−', style: TextStyle(fontSize: 22)),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: TextField(
                  key: const ValueKey('simulation-count'),
                  controller: _count,
                  keyboardType: TextInputType.number,
                  textAlign: TextAlign.center,
                  decoration: box(placeholder),
                  onChanged: widget.onCount,
                ),
              ),
              const SizedBox(width: 6),
              SizedBox(
                width: 48,
                height: 48,
                child: OutlinedButton(
                  key: const ValueKey('simulation-more'),
                  onPressed: () => _step(1),
                  style: OutlinedButton.styleFrom(
                    padding: EdgeInsets.zero,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: Semantics(
                    label: 'Uma placa a mais',
                    child: const Text('+', style: TextStyle(fontSize: 22)),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          countHelp,
          const SizedBox(height: 14),
          Text('Potência de cada placa', style: label),
          const SizedBox(height: 6),
          DropdownButtonFormField<int>(
            key: ValueKey('simulation-watts-${widget.panelWatts}'),
            initialValue: widget.panelWatts,
            isExpanded: true,
            decoration: const InputDecoration(
              contentPadding: EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 14,
              ),
            ),
            items: [
              for (final watts in options)
                DropdownMenuItem(value: watts, child: Text('$watts W')),
            ],
            onChanged: (value) {
              if (value != null) {
                widget.onPanelWatts(value);
              }
            },
          ),
          const SizedBox(height: 6),
          Text('Vale também para a aba Planejamento.', style: help),
          const SizedBox(height: 14),
          Text('Horas que a bateria deve aguentar', style: label),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('simulation-hours'),
                  controller: _hours,
                  keyboardType: TextInputType.number,
                  decoration: box('16'),
                  onChanged: widget.onHours,
                ),
              ),
              const SizedBox(width: 8),
              Text('h', style: _unit(context)),
            ],
          ),
          const SizedBox(height: 6),
          Text('Com o consumo do resto do dia.', style: help),
          const SizedBox(height: 14),
          Text(
            windows,
            key: const ValueKey('simulation-windows'),
            style: theme.textTheme.bodyMedium?.copyWith(
              fontSize: 13,
              color: colors.ink,
            ),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const ValueKey('simulation-open-planning'),
              onPressed: widget.onOpenPlanning,
              style: TextButton.styleFrom(
                minimumSize: const Size(44, 44),
                padding: const EdgeInsets.only(right: 8),
                foregroundColor: theme.colorScheme.primary,
              ),
              child: const Text(
                'Mudar em Planejamento',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  decoration: TextDecoration.underline,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  TextStyle? _unit(BuildContext context) =>
      Theme.of(context).textTheme.bodyMedium
          ?.copyWith(fontSize: 14, color: SunRestColors.of(context).muted);
}
