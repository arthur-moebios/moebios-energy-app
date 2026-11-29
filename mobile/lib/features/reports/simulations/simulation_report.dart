import 'package:flutter/material.dart';

import '../../../shared/formatters.dart';
import '../history/history_cards.dart';
import 'simulation_cards.dart';
import 'simulation_models.dart';

/// Simulações: "E se eu mudar o sistema?". What the registered panels would
/// give and what a different number of panels would, how many panels would be
/// enough and whether the battery bank lasts as long as wanted, one inverter
/// at a time. The accounts are the website's (`simulation_calc.dart`).
class SimulationReport extends StatelessWidget {
  const SimulationReport({
    required this.report,
    required this.inputs,
    required this.onSimRecharge,
    required this.onPlanRecharge,
    required this.onCount,
    super.key,
    this.whatIf,
  });

  final Map<String, dynamic> report;
  final SimulationInputs inputs;

  /// The switch of "E se eu mudar as placas?".
  final ValueChanged<bool> onSimRecharge;

  /// The switch of "Quantas placas dariam conta?".
  final ValueChanged<bool> onPlanRecharge;

  /// A new text for "Quantas placas ao todo" ("Simular com N placas").
  final ValueChanged<String> onCount;

  /// "Simular um dia": the whole day with one thing changed. It sits after "A
  /// bateria aguenta?" and before "De onde vêm esses números", as on the
  /// website.
  final Widget? whatIf;

  @override
  Widget build(BuildContext context) {
    final model = SimulationModel.fromReport(report, inputs);
    // No inverter to simulate (a plant with only a grid-tied inverter).
    if (model == null || !model.hasInverters) {
      final generation = asJsonMaps(report['generation_only_devices'])
          .any((device) => device['latest_energy'] != null);
      return HistoryStateCard(
        title: 'Esta planta não tem inversor com bateria',
        text: generation
            ? 'Por isso não há como simular placas e bateria aqui. Logo abaixo está a geração do equipamento ligado à rede.'
            : 'Por isso não há como simular placas e bateria aqui.',
      );
    }
    const gap = SizedBox(height: 14);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SimPanelsCard(
          model: model,
          onRecharge: onSimRecharge,
          onSimulate: (count) => onCount('$count'),
        ),
        gap,
        SimNeedCard(model: model, onRecharge: onPlanRecharge),
        gap,
        SimBatteryCard(model: model),
        gap,
        if (whatIf != null) ...[whatIf!, gap],
        SimSources(model: model),
      ],
    );
  }
}
