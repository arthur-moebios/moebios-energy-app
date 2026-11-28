import 'package:flutter/material.dart';

import '../../../shared/formatters.dart';
import 'history_cards.dart';
import 'history_models.dart';

/// Histórico: how much the house consumed, in one number, and when. The sun
/// hours against the rest of the day, hour by hour, day by day or month by
/// month, one inverter at a time. Every figure is the one the server sent.
class HistoryReport extends StatefulWidget {
  const HistoryReport({
    required this.report,
    required this.inverterName,
    required this.selectedDate,
    required this.dayStartHour,
    required this.dayEndHour,
    super.key,
    this.scale = 'date',
    this.dateMode = 'day',
  });

  final Map<String, dynamic> report;
  final String inverterName;
  final String selectedDate;
  final int dayStartHour;
  final int dayEndHour;

  /// What the screen asked for (the answer's own values win when it has
  /// them).
  final String scale;
  final String dateMode;

  @override
  State<HistoryReport> createState() => _HistoryReportState();
}

class _HistoryReportState extends State<HistoryReport> {
  int? _selected;
  String? _viewKey;

  HistoryModel _model() => HistoryModel.fromReport(
    widget.report,
    scale: widget.scale,
    dateMode: widget.dateMode,
    selectedDate: widget.selectedDate,
    sunStart: widget.dayStartHour,
    sunEnd: widget.dayEndHour,
    inverterName: widget.inverterName,
  );

  @override
  Widget build(BuildContext context) {
    final model = _model();
    // Another period, day or inverter: the picked bar no longer exists.
    final key =
        '${model.scale}|${model.mode}|${model.selectedDate}|${model.ids.join(',')}';
    if (key != _viewKey) {
      _viewKey = key;
      _selected = null;
    }
    const gap = SizedBox(height: 14);
    if (model.ids.isEmpty) {
      final generation = asJsonMaps(widget.report['generation_only_devices'])
          .any((device) => device['latest_energy'] != null);
      return HistoryStateCard(
        title: 'Esta planta não tem inversor com bateria',
        text: generation
            ? 'Por isso não há consumo da casa medido aqui. Logo abaixo está a geração do equipamento ligado à rede.'
            : 'Por isso não há consumo da casa medido aqui.',
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HistoryHero(model: model),
        gap,
        HistoryChartCard(
          model: model,
          selected: _selected,
          onSelect: (index) => setState(() => _selected = index),
        ),
        if (HistoryPotentialCard.hasContent(widget.report)) ...[
          gap,
          HistoryPotentialCard(data: widget.report),
        ],
        if (model.hasData) ...[
          gap,
          HistorySources(model: model),
          gap,
          HistoryTable(model: model),
        ],
      ],
    );
  }
}
