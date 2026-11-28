import '../../../shared/formatters.dart';

/// One point of a measured curve (5-minute or 15-minute averages).
class CurvePoint {
  const CurvePoint(this.time, this.value);

  final DateTime time;
  final double value;

  /// Reads `{measured_at, power_w}` or `{measured_at, value}`; null if invalid.
  static CurvePoint? tryParse(Object? json) {
    final map = asJsonMap(json);
    final time = DateTime.tryParse(map['measured_at']?.toString() ?? '');
    final value = parseNumber(map['value'] ?? map['power_w']);
    if (time == null || value == null) {
      return null;
    }
    return CurvePoint(time.toLocal(), value);
  }

  static List<CurvePoint> parseList(Object? json) => json is List
      ? json.map(tryParse).whereType<CurvePoint>().toList(growable: false)
      : const <CurvePoint>[];
}

/// Energy generated on one day, from the portal (`daily_generation_history`).
class PortalDay {
  const PortalDay(this.date, this.generationKwh);

  final DateTime date;
  final double generationKwh;
}

/// One day of the local collection (`local_daily_generation_history`): the
/// last sample of each day, with AC and PV energy and the string split.
class LocalDay {
  const LocalDay({
    required this.date,
    required this.acKwh,
    required this.fields,
  });

  final DateTime date;

  /// Energy that left the inverter (AC), `generation_kwh`.
  final double? acKwh;
  final Map<String, dynamic> fields;

  double? get pvKwh => parseNumber(fields['pv_energy_today_kwh']);
  double? value(String key) => parseNumber(fields[key]);

  /// Bar length reference: the panels' energy when known, otherwise AC.
  double? get barKwh => pvKwh ?? acKwh;
}

/// Technical sheet of the inverter model (`technical_profile`).
class GrowattTechnicalProfile {
  const GrowattTechnicalProfile(this.values, this.source);

  final Map<String, dynamic> values;
  final String? source;

  static GrowattTechnicalProfile? tryParse(Object? json) {
    final map = asJsonMap(json);
    if (map.isEmpty) {
      return null;
    }
    final source = map['source']?.toString();
    return GrowattTechnicalProfile(map, source);
  }
}

/// A Growatt on-grid inverter of `generation_only_devices[]`, ready to draw.
class GrowattDeviceReport {
  const GrowattDeviceReport({
    required this.id,
    required this.name,
    required this.model,
    required this.latestEnergy,
    required this.portalDays,
    required this.localDays,
    required this.portalPowerCurve,
    required this.acCurve,
    required this.pvCurve,
    required this.pv1Curve,
    required this.pv2Curve,
    required this.extraCurves,
    this.technicalProfile,
  });

  final int? id;
  final String name;
  final String? model;
  final Map<String, dynamic> latestEnergy;
  final List<PortalDay> portalDays;
  final List<LocalDay> localDays;
  final List<CurvePoint> portalPowerCurve;

  /// 5-minute averages of AC output, PV input and each string (7 days).
  final List<CurvePoint> acCurve;
  final List<CurvePoint> pvCurve;
  final List<CurvePoint> pv1Curve;
  final List<CurvePoint> pv2Curve;

  /// 15-minute averages keyed by telemetry field (grid, temperatures...).
  final Map<String, List<CurvePoint>> extraCurves;
  final GrowattTechnicalProfile? technicalProfile;

  bool get hasHistory =>
      portalDays.isNotEmpty ||
      localDays.isNotEmpty ||
      acCurve.isNotEmpty ||
      pvCurve.isNotEmpty;

  /// Only devices that already reported something can be drawn.
  static List<GrowattDeviceReport> parseDevices(Object? json) =>
      asJsonMaps(json)
          .where((device) => asJsonMap(device['latest_energy']).isNotEmpty)
          .map(GrowattDeviceReport.fromJson)
          .toList(growable: false);

  factory GrowattDeviceReport.fromJson(Map<String, dynamic> json) {
    DateTime? day(Object? value) =>
        DateTime.tryParse(value?.toString() ?? '')?.toLocal();
    final portalDays = <PortalDay>[];
    for (final item in asJsonMaps(json['daily_generation_history'])) {
      final date = day(item['measured_at']);
      final kwh = parseNumber(item['generation_kwh']);
      if (date != null && kwh != null) {
        portalDays.add(PortalDay(date, kwh));
      }
    }
    final localDays = <LocalDay>[];
    for (final item in asJsonMaps(json['local_daily_generation_history'])) {
      final date = day(item['measured_at']);
      if (date != null) {
        localDays.add(
          LocalDay(
            date: date,
            acKwh: parseNumber(item['generation_kwh']),
            fields: item,
          ),
        );
      }
    }
    final extra = <String, List<CurvePoint>>{};
    for (final entry in asJsonMap(
      json['local_telemetry_power_curves'],
    ).entries) {
      final points = CurvePoint.parseList(entry.value);
      if (points.isNotEmpty) {
        extra[entry.key] = points;
      }
    }
    return GrowattDeviceReport(
      id: int.tryParse('${json['id']}'),
      name: json['name']?.toString() ?? 'Inversor ligado à rede',
      model: json['model']?.toString(),
      latestEnergy: asJsonMap(json['latest_energy']),
      portalDays: portalDays,
      localDays: localDays,
      portalPowerCurve: CurvePoint.parseList(json['power_curve']),
      acCurve: CurvePoint.parseList(json['local_ac_power_curve']),
      pvCurve: CurvePoint.parseList(json['local_pv_input_power_curve']),
      pv1Curve: CurvePoint.parseList(json['local_pv1_power_curve']),
      pv2Curve: CurvePoint.parseList(json['local_pv2_power_curve']),
      extraCurves: extra,
      technicalProfile: GrowattTechnicalProfile.tryParse(
        json['technical_profile'],
      ),
    );
  }
}
