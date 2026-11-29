import '../../shared/formatters.dart';
import '../generation/generation_freshness.dart';

/// How worried the top line of the advisories is.
enum AdvisoryLevel { ok, attention, urgent }

/// How serious one card is.
enum AdvisorySeverity { info, warning, critical }

AdvisoryLevel _level(Object? value) => switch (value) {
  'urgent' => AdvisoryLevel.urgent,
  'attention' => AdvisoryLevel.attention,
  _ => AdvisoryLevel.ok,
};

AdvisorySeverity _severity(Object? value) => switch (value) {
  'critical' => AdvisorySeverity.critical,
  'warning' => AdvisorySeverity.warning,
  _ => AdvisorySeverity.info,
};

String _text(Object? value) => value?.toString().trim() ?? '';

String? _textOrNull(Object? value) {
  final text = _text(value);
  return text.isEmpty ? null : text;
}

/// The line for the top of the block: `summary` of the server.
class AdvisorySummary {
  const AdvisorySummary({
    required this.level,
    required this.title,
    required this.text,
    this.inverterId,
    this.code,
  });

  final AdvisoryLevel level;
  final String title;
  final String text;

  /// The card the sentence comes from, when the server says (`generation_stale`).
  final String? code;

  /// The inverter that decides the level; null when everything is fine.
  final int? inverterId;

  factory AdvisorySummary.fromJson(Map<String, dynamic> json) =>
      AdvisorySummary(
        level: _level(json['level']),
        title: _text(json['title']),
        text: _text(json['text']),
        inverterId: parseNumber(json['inverter_id'])?.toInt(),
        code: _textOrNull(json['code']),
      );
}

/// How a bar of a card reads: `alert` is the one to look at (a consumption
/// above the normal), `calm` the one to compare it with.
enum AdvisoryBarTone { alert, calm }

/// Most bars one card draws: the server sends two.
const int advisoryBarsMax = 4;

/// One horizontal bar of a card: "Agora 1.500 W" against "Normal 600 W".
class AdvisoryBar {
  const AdvisoryBar({
    required this.label,
    required this.value,
    required this.text,
    this.tone = AdvisoryBarTone.calm,
  });

  final String label;

  /// What the length of the bar is made of; the screen scales it by the
  /// biggest bar of the card. Never negative.
  final double value;

  /// The value as the server wrote it ("1.500 W"), shown as it came.
  final String text;
  final AdvisoryBarTone tone;

  /// The bar the server describes, or null when it cannot be drawn: not an
  /// object, no label or text, a value that is not a number or is negative.
  static AdvisoryBar? tryParse(Object? json) {
    if (json is! Map) {
      return null;
    }
    final item = asJsonMap(json);
    final value = parseNumber(item['value']);
    final label = _text(item['label']);
    final text = _text(item['text']);
    if (value == null || value < 0 || label.isEmpty || text.isEmpty) {
      return null;
    }
    return AdvisoryBar(
      label: label,
      value: value,
      text: text,
      tone: item['tone'] == 'alert'
          ? AdvisoryBarTone.alert
          : AdvisoryBarTone.calm,
    );
  }

  /// The optional `bars` of a card: only the usable items, in order; empty
  /// when the field is absent, is not a list or has nothing usable.
  static List<AdvisoryBar> parseAll(Object? json) {
    if (json is! List) {
      return const [];
    }
    return [for (final item in json) ?tryParse(item)]
        .take(advisoryBarsMax)
        .toList(growable: false);
  }

  /// How a screen reader says it: "Agora: 1.500 W".
  String get spoken => '$label: $text';
}

/// One notice of one inverter ("Rede fora", "Gerador", "Reduzir o consumo"...).
class AdvisoryCard {
  const AdvisoryCard({
    required this.code,
    required this.severity,
    required this.icon,
    required this.title,
    required this.text,
    this.since,
    this.bars = const [],
  });

  /// `grid_down`, `generator`, `reduce_consumption`, `high_load`,
  /// `low_sun_tomorrow`, `all_ok`...
  final String code;
  final AdvisorySeverity severity;

  /// `grid`, `battery`, `sun`, `house`, `generator`, `ok` or `offline`.
  final String icon;
  final String title;
  final String text;

  /// ISO time the situation began, when it makes sense.
  final String? since;

  /// Optional bars under the text; empty on a card that has none.
  final List<AdvisoryBar> bars;

  factory AdvisoryCard.fromJson(Map<String, dynamic> json) => AdvisoryCard(
    code: _text(json['code']),
    severity: _severity(json['severity']),
    icon: _text(json['icon']),
    title: _text(json['title']),
    text: _text(json['text']),
    since: _textOrNull(json['since']),
    bars: AdvisoryBar.parseAll(json['bars']),
  );
}

/// What to do to make the battery last: a target consumption.
class ReduceGoal {
  const ReduceGoal({
    required this.goal,
    required this.targetW,
    required this.text,
    this.untilLabel,
  });

  /// `sunrise`, `double` or `minimum`.
  final String goal;
  final double? targetW;
  final String text;

  /// "05:31 da madrugada": until when the battery lasts at the target.
  final String? untilLabel;

  factory ReduceGoal.fromJson(Map<String, dynamic> json) => ReduceGoal(
    goal: _text(json['goal']),
    targetW: parseNumber(json['target_w']),
    text: _text(json['text']),
    untilLabel: _textOrNull(json['until_label']),
  );
}

/// Whether an outside generator is worth having.
class GeneratorAdvice {
  const GeneratorAdvice({
    required this.level,
    required this.levelLabel,
    required this.text,
    this.minPowerW,
  });

  /// `none`, `prepare` or `recommended`.
  final String level;

  /// "Vale deixar preparado" / "Recomendado".
  final String levelLabel;
  final String text;
  final double? minPowerW;

  factory GeneratorAdvice.fromJson(Map<String, dynamic> json) =>
      GeneratorAdvice(
        level: _text(json['level']),
        levelLabel: _text(json['level_label']),
        text: _text(json['text']),
        minPowerW: parseNumber(json['min_power_w']),
      );
}

/// While the grid is down: how the outage is going.
class OutageNow {
  const OutageNow({
    this.startedLabel,
    this.elapsedLabel,
    this.reduce = const [],
    this.generator,
  });

  final String? startedLabel;
  final String? elapsedLabel;
  final List<ReduceGoal> reduce;
  final GeneratorAdvice? generator;

  factory OutageNow.fromJson(Map<String, dynamic> json) => OutageNow(
    startedLabel: _textOrNull(json['started_label']),
    elapsedLabel: _textOrNull(json['elapsed_label']),
    reduce: [
      for (final item in asJsonMaps(json['reduce'])) ReduceGoal.fromJson(item),
    ],
    generator: json['generator'] is Map
        ? GeneratorAdvice.fromJson(asJsonMap(json['generator']))
        : null,
  );
}

/// The notices of ONE inverter.
class InverterAdvisory {
  const InverterAdvisory({
    required this.inverterId,
    required this.name,
    required this.cards,
    this.online = true,
    this.grid = 'unknown',
    this.gridSince,
    this.outage,
  });

  final int inverterId;
  final String name;
  final bool online;

  /// `present`, `absent` or `unknown`.
  final String grid;

  /// When the grid went away, epoch seconds, while it is absent.
  final double? gridSince;
  final OutageNow? outage;
  final List<AdvisoryCard> cards;

  factory InverterAdvisory.fromJson(Map<String, dynamic> json) {
    final state = asJsonMap(json['state']);
    final since = parseTimestamp(state['grid_since']);
    return InverterAdvisory(
      inverterId: parseNumber(json['inverter_id'])?.toInt() ?? 0,
      name: _text(json['name']),
      online: state['online'] != false,
      grid: _text(state['grid']).isEmpty ? 'unknown' : _text(state['grid']),
      gridSince: since == null ? null : since.millisecondsSinceEpoch / 1000,
      outage: json['outage_now'] is Map
          ? OutageNow.fromJson(asJsonMap(json['outage_now']))
          : null,
      cards: [
        for (final item in asJsonMaps(json['cards']))
          AdvisoryCard.fromJson(item),
      ],
    );
  }
}

/// The notices of ONE inverter that only generates (a grid-tied inverter
/// without battery): how fresh its reading is and the alert card, if any.
class GenerationAdvisory {
  const GenerationAdvisory({
    required this.deviceId,
    required this.name,
    required this.cards,
    this.model,
    this.freshness,
  });

  final int deviceId;
  final String name;
  final String? model;
  final GenerationFreshness? freshness;
  final List<AdvisoryCard> cards;

  /// The same cards as an inverter's, to be listed with the others.
  InverterAdvisory get asInverter =>
      InverterAdvisory(inverterId: -deviceId, name: name, cards: cards);

  factory GenerationAdvisory.fromJson(Map<String, dynamic> json) =>
      GenerationAdvisory(
        deviceId: parseNumber(json['device_id'])?.toInt() ?? 0,
        name: _text(json['name']),
        model: _textOrNull(json['model']),
        freshness: GenerationFreshness.tryParse(json['freshness']),
        cards: [
          for (final item in asJsonMaps(json['cards']))
            AdvisoryCard.fromJson(item),
        ],
      );
}

/// Answer of `GET /plants/{id}/advisories`.
class Advisories {
  const Advisories({
    required this.status,
    required this.summary,
    required this.inverters,
    this.generation = const [],
    this.message,
    this.forecastStale = false,
    this.forecastMessage,
  });

  /// `ok`, `no_inverters` or `unavailable`.
  final String status;
  final String? message;
  final AdvisorySummary summary;
  final bool forecastStale;
  final String? forecastMessage;
  final List<InverterAdvisory> inverters;

  /// The inverters that only generate (`generation[]`): a plant with no
  /// inverter with battery answers with these.
  final List<GenerationAdvisory> generation;

  /// The server could answer and there is something to show.
  bool get hasContent =>
      status == 'ok' && (inverters.isNotEmpty || generation.isNotEmpty);

  InverterAdvisory? forInverter(Object? id) {
    final wanted = parseNumber(id)?.toInt();
    for (final inverter in inverters) {
      if (inverter.inverterId == wanted) {
        return inverter;
      }
    }
    return null;
  }

  factory Advisories.fromJson(Map<String, dynamic> json) {
    final forecast = asJsonMap(json['forecast']);
    return Advisories(
      status: _text(json['status']).isEmpty ? 'ok' : _text(json['status']),
      message: _textOrNull(json['message']),
      summary: AdvisorySummary.fromJson(asJsonMap(json['summary'])),
      forecastStale: forecast['stale'] == true,
      forecastMessage: _textOrNull(forecast['message']),
      inverters: [
        for (final item in asJsonMaps(json['inverters']))
          InverterAdvisory.fromJson(item),
      ],
      generation: [
        for (final item in asJsonMaps(json['generation']))
          GenerationAdvisory.fromJson(item),
      ],
    );
  }
}
