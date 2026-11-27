class ReportQuery {
  const ReportQuery({
    required this.plantId,
    this.inverterId,
    required this.date,
    required this.dateMode,
    required this.dayStartHour,
    required this.dayEndHour,
    this.scale = 'date',
    this.days = 7,
    this.summaryDays = 7,
  });

  /// Report of the on-grid generation devices of a plant that has no inverter
  /// (or when only the generation history is wanted): no `inverter_id`.
  const ReportQuery.generation(this.plantId)
    : inverterId = null,
      date = '',
      dateMode = 'day',
      dayStartHour = 10,
      dayEndHour = 16,
      scale = 'day',
      days = 7,
      summaryDays = 7;

  final int plantId;

  /// Null asks for the whole plant (generation-only plants have no inverter).
  final int? inverterId;
  final String date;
  final String dateMode;
  final int dayStartHour;
  final int dayEndHour;
  final String scale;
  final int days;
  final int summaryDays;

  @override
  bool operator ==(Object other) =>
      other is ReportQuery &&
      other.plantId == plantId &&
      other.inverterId == inverterId &&
      other.date == date &&
      other.dateMode == dateMode &&
      other.dayStartHour == dayStartHour &&
      other.dayEndHour == dayEndHour &&
      other.scale == scale &&
      other.days == days &&
      other.summaryDays == summaryDays;

  @override
  int get hashCode => Object.hash(
    plantId,
    inverterId,
    date,
    dateMode,
    dayStartHour,
    dayEndHour,
    scale,
    days,
    summaryDays,
  );
}
