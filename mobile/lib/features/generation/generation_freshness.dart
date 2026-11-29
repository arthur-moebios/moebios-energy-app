import 'package:intl/intl.dart';

import '../../shared/formatters.dart';

/// How fresh the last reading of an inverter that only generates (a grid-tied
/// inverter without battery) is.
enum GenerationState {
  /// The inverter is sending: "as placas estão gerando".
  live,

  /// It is night and the inverter sleeps: not a fault.
  night,

  /// Nothing came when something should have: an alert.
  stale,
}

/// The one number the card makes big, with what it is: 4.428 W "agora",
/// 18,6 kWh "hoje".
class GenerationHighlight {
  const GenerationHighlight({
    required this.value,
    required this.unit,
    required this.label,
  });

  final double value;
  final String unit;
  final String label;

  /// "4.428 W" or "18,6 kWh".
  String get text =>
      '${formatValue(value, decimals: unit == 'W' ? 0 : 1)} $unit';

  static GenerationHighlight? tryParse(Object? json) {
    final map = asJsonMap(json);
    final value = parseNumber(map['value']);
    final unit = map['unit']?.toString().trim() ?? '';
    if (value == null || unit.isEmpty) {
      return null;
    }
    return GenerationHighlight(
      value: value,
      unit: unit,
      label: map['label']?.toString().trim() ?? '',
    );
  }
}

/// `generation_devices[].freshness`: the server says if the reading is live,
/// night or stale, with the words ready. When the server does not send it (an
/// older one) [GenerationFreshness.fallback] works the state out from the time
/// of the last sample, with the clock of the phone.
class GenerationFreshness {
  const GenerationFreshness({
    required this.state,
    required this.headline,
    this.lastReadingAt,
    this.lastReadingLabel,
    this.ageSeconds,
    this.daysWithoutReading,
    this.delayed = false,
    this.detail,
    this.advice,
    this.note,
    this.highlight,
    this.valuesLabel,
    this.fromServer = true,
  });

  final GenerationState state;
  final DateTime? lastReadingAt;

  /// "26/11 às 17:46".
  final String? lastReadingLabel;
  final int? ageSeconds;
  final int? daysWithoutReading;

  /// Live, but the last sample is a little late.
  final bool delayed;
  final String headline;
  final String? detail;

  /// What to do; only when stale.
  final String? advice;
  final String? note;
  final GenerationHighlight? highlight;

  /// What every number of the card is: "agora", "na última leitura (26/11)",
  /// "sem leituras".
  final String? valuesLabel;

  /// False when the phone worked it out (see [fallback]).
  final bool fromServer;

  bool get isLive => state == GenerationState.live;
  bool get isStale => state == GenerationState.stale;

  static String? _text(Object? value) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? null : text;
  }

  /// The block of the server, or null when it is missing or makes no sense.
  static GenerationFreshness? tryParse(Object? json) {
    if (json is! Map) {
      return null;
    }
    final map = asJsonMap(json);
    final state = switch (map['state']) {
      'live' => GenerationState.live,
      'night' => GenerationState.night,
      'stale' => GenerationState.stale,
      _ => null,
    };
    final headline = _text(map['headline']);
    if (state == null || headline == null) {
      return null;
    }
    return GenerationFreshness(
      state: state,
      headline: headline,
      lastReadingAt: DateTime.tryParse(
        map['last_reading_at']?.toString() ?? '',
      ),
      lastReadingLabel: _text(map['last_reading_label']),
      ageSeconds: parseNumber(map['age_seconds'])?.round(),
      daysWithoutReading: parseNumber(map['days_without_reading'])?.round(),
      delayed: map['delayed'] == true,
      detail: _text(map['detail']),
      advice: _text(map['advice']),
      note: _text(map['note']),
      highlight: GenerationHighlight.tryParse(map['highlight']),
      valuesLabel: _text(map['values_label']),
    );
  }

  /// The freshness of a `generation_devices[]` item: the server's, or the
  /// phone's own reading of the time of the last sample.
  static GenerationFreshness of(Map<String, dynamic> device, {DateTime? now}) =>
      tryParse(device['freshness']) ?? fallback(device, now: now);

  /// Brasília time (no summer time since 2019): the wall clock of the plant,
  /// whatever the phone says.
  static DateTime brasilia(DateTime instant) =>
      instant.toUtc().subtract(const Duration(hours: 3));

  /// "26/11 às 17:46".
  static String labelOf(DateTime instant) {
    final local = brasilia(instant);
    return '${DateFormat('dd/MM').format(local)} às '
        '${DateFormat('HH:mm').format(local)}';
  }

  /// The old reading of the card, kept as a reserve: a local sample is live
  /// for 150 s, one from the manufacturer's portal for 15 min (and only when
  /// the portal says it is online). It cannot tell a night from a fault, so
  /// whatever is not live is "stale" here, without the advice.
  static GenerationFreshness fallback(
    Map<String, dynamic> device, {
    DateTime? now,
  }) {
    final energy = asJsonMap(device['latest_energy']);
    final isLocal = energy['sample_source'] == 'local_modbus';
    final at = parseTimestamp(
      isLocal
          ? energy['captured_at']
          : (energy['device_updated_at'] ?? energy['captured_at']),
    );
    final clock = now ?? DateTime.now();
    final age = at == null ? null : clock.difference(at).inSeconds;
    final recent =
        age != null &&
        age >= -60 &&
        age <= (isLocal ? 150 : 900) &&
        (isLocal || energy['portal_status']?.toString() == '1');
    final watts = parseNumber(energy['ac_power_w']);
    final daily = parseNumber(energy['daily_generation_kwh']);
    final label = at == null ? null : labelOf(at);
    final day = at == null ? null : DateFormat('dd/MM').format(brasilia(at));
    if (recent) {
      return GenerationFreshness(
        state: GenerationState.live,
        lastReadingAt: at,
        lastReadingLabel: label,
        ageSeconds: age,
        headline: watts != null && watts >= 10
            ? 'As placas estão gerando ${formatValue(watts, decimals: 0)} W.'
            : 'As placas ainda não estão gerando.',
        detail: daily == null
            ? null
            : 'Hoje já geraram ${formatValue(daily, decimals: 1)} kWh.',
        highlight: watts != null && watts >= 10
            ? GenerationHighlight(
                value: watts.roundToDouble(),
                unit: 'W',
                label: 'agora',
              )
            : null,
        valuesLabel: 'agora',
        fromServer: false,
      );
    }
    return GenerationFreshness(
      state: GenerationState.stale,
      lastReadingAt: at,
      lastReadingLabel: label,
      ageSeconds: age,
      headline: at == null
          ? 'Ainda não chegou nenhuma leitura do inversor.'
          : 'Sem leitura recente',
      detail: label == null ? null : 'A última chegou em $label.',
      highlight: daily == null
          ? null
          : GenerationHighlight(
              value: daily,
              unit: 'kWh',
              label: day == null
                  ? 'geradas até a última leitura'
                  : 'geradas em $day, até a última leitura',
            ),
      valuesLabel: day == null ? 'sem leituras' : 'na última leitura ($day)',
      fromServer: false,
    );
  }
}

/// A plant with inverters that only generate and no inverter with battery.
bool isGenerationOnly(Map<String, dynamic> dashboard) =>
    asJsonMaps(dashboard['inverters']).isEmpty &&
    asJsonMaps(dashboard['generation_devices']).isNotEmpty;

/// A generation-only plant where the server says nobody is generating now
/// (night or stale): the overview does not need to ask every 5 seconds.
bool isGenerationQuiet(Map<String, dynamic> dashboard) {
  if (!isGenerationOnly(dashboard)) {
    return false;
  }
  return asJsonMaps(dashboard['generation_devices']).every((device) {
    final freshness = GenerationFreshness.tryParse(device['freshness']);
    return freshness != null && !freshness.isLive;
  });
}
