import 'package:flutter/material.dart';

import 'planning_cards.dart';
import 'planning_calc_sheet.dart';
import 'planning_models.dart';

/// Planejamento: how much the house consumes in the sun hours and in the rest
/// of the day, day by day, and how many panels would be enough. One inverter
/// at a time, or the whole plant for the consumption. Every figure is the
/// one the server sent in the `planning_summary`.
class PlanningReport extends StatefulWidget {
  const PlanningReport({
    required this.report,
    required this.inverterId,
    required this.moduleWp,
    super.key,
  });

  final Map<String, dynamic> report;

  /// Null for the whole plant.
  final int? inverterId;

  /// The power of one panel, in watts.
  final int moduleWp;

  @override
  State<PlanningReport> createState() => _PlanningReportState();
}

class _PlanningReportState extends State<PlanningReport> {
  String? _selected;

  @override
  Widget build(BuildContext context) {
    final model = PlanningModel.fromReport(
      widget.report,
      inverterId: widget.inverterId,
      panelWatts: widget.moduleWp,
    );
    if (model == null) {
      return const PlanningStateCard(title: 'Resumo ainda indisponível');
    }
    if (model.plant == false && model.inverter == null) {
      return const PlanningStateCard(
        title: 'Nenhum inversor cadastrado nesta planta',
      );
    }
    // The picked day stays while it exists; else the last complete one.
    final selected = model.dayOf(_selected) == null
        ? model.defaultDate
        : _selected;
    const gap = SizedBox(height: 14);

    void calculation(String date) {
      final day = model.dayOf(date);
      if (day != null && !model.plant) {
        showPlanningCalculation(context, model: model, day: day);
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PlanningChartCard(
          model: model,
          selected: selected,
          onSelect: (date) => setState(() => _selected = date),
          onCalculation: calculation,
        ),
        gap,
        PlanningPanelsCard(model: model, selected: selected),
        if (model.hasDays) ...[
          gap,
          PlanningTable(model: model, onCalculation: calculation),
        ],
        gap,
        PlanningSources(model: model, selected: selected),
      ],
    );
  }
}
