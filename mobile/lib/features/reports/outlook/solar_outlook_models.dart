import '../../../shared/formatters.dart';

String? _text(Object? value) {
  final text = value?.toString().trim();
  return text == null || text.isEmpty ? null : text;
}

/// Forecast sentences go to the screen as the server wrote them, minus any
/// technical word that still slips in.
String plainOutlookText(String? text) => (text ?? '')
    .replaceAll(RegExp(r'\s*\((?:o\s+)?bypass\)', caseSensitive: false), '')
    .replaceAll(
      RegExp(r'\b(?:o\s+)?bypass\b', caseSensitive: false),
      'a ligação dos painéis no inversor',
    )
    .replaceAll(RegExp('irradi[âa]ncia', caseSensitive: false), 'força do sol')
    .replaceAll(RegExp(r'\s{2,}'), ' ')
    .replaceAllMapped(RegExp(r'\s+([.,;:])'), (m) => m.group(1)!)
    .trim();

/// Where the plant's forecast stands.
enum OutlookStatus {
  ok,
  noLocation,
  unavailable;

  static OutlookStatus parse(Object? value) => switch (value?.toString()) {
    'no_location' => noLocation,
    'unavailable' => unavailable,
    _ => ok,
  };
}

/// What the sky does, told by the sun that really arrives (never by the
/// percentage of clouds). `code`: clear, partly, cloudy, overcast, rain and,
/// right now, night; unknown codes are drawn with a neutral icon.
class OutlookSky {
  const OutlookSky({
    required this.code,
    required this.label,
    this.text,
    this.sunPercent,
  });

  static OutlookSky? maybe(Object? json) {
    final map = asJsonMap(json);
    final label = _text(map['label']);
    if (label == null) {
      return null;
    }
    return OutlookSky(
      code: _text(map['code']) ?? '',
      label: label,
      text: _text(map['text']),
      sunPercent: parseNumber(map['sun_percent'])?.round(),
    );
  }

  final String code;

  /// "Sol forte", "Sol entre nuvens finas", "Chuvoso", "Noite"…
  final String label;
  final String? text;
  final int? sunPercent;
}

class OutlookHour {
  const OutlookHour({required this.irradiance, required this.rainChance});

  /// W/m², only used to draw the curve and name the strength of the sun.
  final double irradiance;
  final int rainChance;
}

class OutlookNow {
  const OutlookNow({
    this.sky,
    this.label,
    this.isDay = true,
    this.temperatureC,
    this.irradiance,
  });

  factory OutlookNow.fromJson(Object? json) {
    final map = asJsonMap(json);
    return OutlookNow(
      sky: OutlookSky.maybe(map['sky']),
      label: _text(map['label']),
      isDay: map['is_day'] != false,
      temperatureC: parseNumber(map['temperature_c']),
      irradiance: parseNumber(map['irradiance_wm2']),
    );
  }

  final OutlookSky? sky;

  /// "Sol forte" (strength of the sun now).
  final String? label;
  final bool isDay;
  final double? temperatureC;
  final double? irradiance;
}

class OutlookDay {
  const OutlookDay({
    required this.date,
    required this.label,
    required this.hourly,
    this.condition,
    this.sky,
    this.sunPercent = 0,
    this.rainChance = 0,
    this.sunrise,
    this.sunset,
  });

  factory OutlookDay.fromJson(Map<String, dynamic> map) => OutlookDay(
    date: _text(map['date']) ?? '',
    label: _text(map['label']) ?? 'Dia',
    condition: _text(map['condition']),
    sky: OutlookSky.maybe(map['sky']),
    sunPercent: parseNumber(map['sun_percent'])?.round() ?? 0,
    rainChance: parseNumber(map['rain_chance_percent'])?.round() ?? 0,
    sunrise: _text(map['sunrise']),
    sunset: _text(map['sunset']),
    hourly: asJsonMaps(map['hourly'])
        .map(
          (hour) => OutlookHour(
            irradiance: parseNumber(hour['irradiance_wm2']) ?? 0,
            rainChance: parseNumber(hour['rain_chance_percent'])?.round() ?? 0,
          ),
        )
        .toList(growable: false),
  );

  final String date;

  /// "Hoje", "Amanhã", "Depois de amanhã".
  final String label;

  /// sunny, partly_cloudy, cloudy, rainy: only the icon of a server that does
  /// not send `sky` yet.
  final String? condition;
  final OutlookSky? sky;

  /// Share of the sun of a cloudless day (0–100).
  final int sunPercent;
  final int rainChance;
  final String? sunrise;
  final String? sunset;
  final List<OutlookHour> hourly;

  bool get hasCurve => hourly.length >= 24;
}

class ExpectedSolar {
  const ExpectedSolar({
    required this.date,
    required this.label,
    required this.kwh,
    required this.clearDayKwh,
    required this.hourlyW,
    this.remainingKwh,
  });

  factory ExpectedSolar.fromJson(Map<String, dynamic> map) => ExpectedSolar(
    date: _text(map['date']) ?? '',
    label: _text(map['label']) ?? '',
    kwh: parseNumber(map['kwh']) ?? 0,
    clearDayKwh: parseNumber(map['clear_day_kwh']) ?? 0,
    remainingKwh: parseNumber(map['remaining_kwh']),
    hourlyW: (map['hourly_w'] as List? ?? const [])
        .map((value) => parseNumber(value) ?? 0)
        .toList(growable: false),
  );

  final String date;
  final String label;
  final double kwh;
  final double clearDayKwh;
  final double? remainingKwh;
  final List<double> hourlyW;

  bool get hasCurve => hourlyW.length >= 24;
}

/// Advice about an external generator: none, prepare or recommended.
class GeneratorAdvice {
  const GeneratorAdvice({
    required this.level,
    required this.levelLabel,
    this.minPowerW,
    this.typicalPeakW,
    this.text,
  });

  static GeneratorAdvice? maybe(Object? json) {
    final map = asJsonMap(json);
    final level = _text(map['level']);
    if (level == null) {
      return null;
    }
    return GeneratorAdvice(
      level: level,
      levelLabel: _text(map['level_label']) ?? '',
      minPowerW: parseNumber(map['min_power_w']),
      typicalPeakW: parseNumber(map['typical_peak_w']),
      text: _text(map['text']),
    );
  }

  /// 'none', 'prepare' or 'recommended'.
  final String level;
  final String levelLabel;
  final double? minPowerW;
  final double? typicalPeakW;
  final String? text;
}

/// What happens to the house if the grid falls now.
class OutageForecast {
  const OutageForecast({
    required this.available,
    this.message,
    this.gridDownNow = false,
    this.batteryPercent,
    this.basis,
    this.loadW,
    this.runtimeHoursNoSun,
    this.runtimeNoSunLabel,
    this.runtimeBeyondHorizon = false,
    this.batteryEmptyAt,
    this.batteryEmptyAtLabel,
    this.deficitKwh24h = 0,
    this.deficitKwh48h = 0,
    this.generator,
    this.reduceToW,
    this.dependsOnPanels = false,
    this.panelsNote,
    this.basisText,
  });

  factory OutageForecast.fromJson(Object? json) {
    final map = asJsonMap(json);
    return OutageForecast(
      available: map['available'] == true,
      message: _text(map['message']),
      gridDownNow: map['grid_down_now'] == true,
      batteryPercent: parseNumber(map['battery_percent']),
      basis: _text(map['basis']),
      loadW: parseNumber(map['load_w']),
      runtimeHoursNoSun: parseNumber(map['runtime_hours_no_sun']),
      runtimeNoSunLabel: _text(map['runtime_no_sun_label']),
      runtimeBeyondHorizon: map['runtime_no_sun_beyond_horizon'] == true,
      batteryEmptyAt: parseTimestamp(map['battery_empty_at']),
      batteryEmptyAtLabel: _text(map['battery_empty_at_label']),
      deficitKwh24h: parseNumber(map['deficit_kwh_24h']) ?? 0,
      deficitKwh48h: parseNumber(map['deficit_kwh_48h']) ?? 0,
      generator: GeneratorAdvice.maybe(map['generator']),
      reduceToW: parseNumber(map['reduce_to_w']),
      dependsOnPanels: map['depends_on_panels'] == true,
      panelsNote: _text(map['panels_note']),
      basisText: _text(map['basis_text']),
    );
  }

  final bool available;
  final String? message;
  final bool gridDownNow;
  final double? batteryPercent;

  /// 'current' (consumption of now) or 'typical'.
  final String? basis;
  final double? loadW;
  final double? runtimeHoursNoSun;

  /// "10 h 48 min".
  final String? runtimeNoSunLabel;
  final bool runtimeBeyondHorizon;

  /// When the battery runs out counting on the forecast sun; null when the
  /// battery plus sun hold for the whole horizon.
  final DateTime? batteryEmptyAt;
  final String? batteryEmptyAtLabel;
  final double deficitKwh24h;
  final double deficitKwh48h;
  final GeneratorAdvice? generator;
  final double? reduceToW;
  final bool dependsOnPanels;
  final String? panelsNote;
  final String? basisText;
}

class OutlookAdvisory {
  const OutlookAdvisory({
    required this.code,
    required this.severity,
    required this.title,
    required this.text,
  });

  static OutlookAdvisory? maybe(Map<String, dynamic> map) {
    final text = _text(map['text']);
    if (text == null) {
      return null;
    }
    return OutlookAdvisory(
      code: _text(map['code']) ?? '',
      severity: _text(map['severity']) ?? 'info',
      title: _text(map['title']) ?? '',
      text: text,
    );
  }

  final String code;

  /// critical, warning or info.
  final String severity;
  final String title;
  final String text;
}

class OutlookInverter {
  const OutlookInverter({
    required this.id,
    required this.name,
    required this.hasPanels,
    required this.expected,
    required this.outage,
    required this.advisories,
    this.panelsConnection,
    this.panelsNote,
    this.calibrationText,
    this.typicalConsumptionKwh,
  });

  factory OutlookInverter.fromJson(Map<String, dynamic> map) => OutlookInverter(
    id: parseNumber(map['inverter_id'])?.round() ?? 0,
    name: _text(map['name']) ?? 'Inversor',
    hasPanels: map['has_panels'] == true,
    panelsConnection: _text(map['panels_connection']),
    panelsNote: _text(map['panels_note']),
    calibrationText: _text(asJsonMap(map['calibration'])['text']),
    typicalConsumptionKwh: parseNumber(map['typical_consumption_kwh_day']),
    expected: asJsonMaps(map['expected_solar'])
        .map(ExpectedSolar.fromJson)
        .toList(growable: false),
    outage: OutageForecast.fromJson(map['outage']),
    advisories: asJsonMaps(map['advisories'])
        .map(OutlookAdvisory.maybe)
        .whereType<OutlookAdvisory>()
        .toList(),
  );

  final int id;
  final String name;
  final bool hasPanels;

  /// 'manual' (panels still to be switched to this inverter), 'connected'.
  final String? panelsConnection;
  final String? panelsNote;
  final String? calibrationText;
  final double? typicalConsumptionKwh;
  final List<ExpectedSolar> expected;
  final OutageForecast outage;
  final List<OutlookAdvisory> advisories;
}

class SolarOutlook {
  const SolarOutlook({
    required this.status,
    required this.days,
    required this.inverters,
    required this.advisories,
    this.message,
    this.stale = false,
    this.generatedAt,
    this.generatedOffsetMinutes = -180,
    this.updatedAt,
    this.sourceName,
    this.sourceText,
    this.now,
  });

  factory SolarOutlook.fromJson(Object? json) {
    final map = asJsonMap(json);
    final source = asJsonMap(map['source']);
    final generated = _text(map['generated_at']);
    final match = RegExp(r'([+-])(\d\d):(\d\d)$').firstMatch(generated ?? '');
    return SolarOutlook(
      status: OutlookStatus.parse(map['status']),
      message: _text(map['message']),
      stale: map['stale'] == true,
      generatedAt: parseTimestamp(generated),
      generatedOffsetMinutes: match == null
          ? -180
          : (match.group(1) == '-' ? -1 : 1) *
                (int.parse(match.group(2)!) * 60 + int.parse(match.group(3)!)),
      updatedAt: parseTimestamp(source['updated_at']),
      sourceName: _text(source['name']),
      sourceText: _text(source['text']),
      now: map['now'] is Map ? OutlookNow.fromJson(map['now']) : null,
      days: asJsonMaps(map['days'])
          .map(OutlookDay.fromJson)
          .toList(growable: false),
      inverters: asJsonMaps(map['inverters'])
          .map(OutlookInverter.fromJson)
          .toList(growable: false),
      advisories: asJsonMaps(map['advisories'])
          .map(OutlookAdvisory.maybe)
          .whereType<OutlookAdvisory>()
          .toList(),
    );
  }

  final OutlookStatus status;
  final String? message;
  final bool stale;
  final DateTime? generatedAt;
  final int generatedOffsetMinutes;
  final DateTime? updatedAt;
  final String? sourceName;
  final String? sourceText;
  final OutlookNow? now;
  final List<OutlookDay> days;
  final List<OutlookInverter> inverters;
  final List<OutlookAdvisory> advisories;

  bool get hasForecast => status == OutlookStatus.ok && days.isNotEmpty;
}
