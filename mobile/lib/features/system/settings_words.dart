import '../../shared/formatters.dart';

/// The words of the settings list for someone who does not know the inverter's
/// manual: the order of use of the energy in plain words, and the three-letter
/// code the inverter itself shows kept apart as "no inversor: SBU".
///
/// Only how a setting is written in the list changes; what is sent to the
/// inverter, and what the editor and the confirmation say, come from the
/// server as before.

const _plainValues = <String, Map<int, String>>{
  'output_priority': {
    0: 'Rede, depois solar, depois bateria',
    1: 'Solar, depois rede, depois bateria',
    2: 'Solar, depois bateria, depois rede',
  },
  'charging_priority': {
    0: 'Solar primeiro, rede se faltar',
    1: 'Solar e rede',
    2: 'Somente solar',
  },
  'application_mode': {0: 'Ampla', 1: 'Restrita'},
  'battery_type': {
    0: 'AGM',
    1: 'Chumbo-ácido aberta',
    2: 'Personalizada',
    3: 'Lítio',
  },
};

/// One choice of a setting in plain words, with what the inverter itself calls
/// it kept apart: [words] "Solar, depois bateria, depois rede" and [tag] "no
/// inversor: SBU". The tag is the three-letter code the inverter shows; when it
/// has none and the words differ from its text, the tag is that text. When the
/// words are the inverter's own text ("Ativado", "AGM") there is no tag.
class PlainOption {
  const PlainOption(this.words, this.tag);

  final String words;
  final String? tag;
}

/// The words and the tag of [option] of the setting [key] (the key picks the
/// plain wording; the option's code picks the choice).
PlainOption plainOption(String? key, Map<String, dynamic> option) {
  final label = option['label']?.toString() ?? '';
  final code = parseNumber(option['code'])?.round();
  final match = RegExp(r'\s*\(([A-Z]{3})\)\s*$').firstMatch(label);
  final bare = match == null ? label : label.substring(0, match.start);
  final mapped = code == null ? null : _plainValues[key]?[code];
  final words = mapped ?? plainApiText(bare);
  final String? tag;
  if (match != null) {
    tag = 'no inversor: ${match.group(1)}';
  } else if (mapped != null && mapped != label) {
    tag = 'no inversor: ${plainApiText(label)}';
  } else {
    tag = null;
  }
  return PlainOption(words, tag);
}

/// The choice [code] of an option setting, or null when the setting is not a
/// list of choices (a number, for instance).
PlainOption? plainChoice(Map<String, dynamic> setting, num code) {
  for (final option in asJsonMaps(setting['options'])) {
    if (parseNumber(option['code']) == code.toDouble()) {
      return plainOption(setting['key']?.toString(), option);
    }
  }
  return null;
}

/// A setting as the list writes it: [value] in plain words and, when the
/// inverter has a text of its own for it, [tag] ("no inversor: SBU").
({String value, String? tag}) plainSettingValue(Map<String, dynamic> setting) {
  final display = setting['display']?.toString() ?? '—';
  final code = parseNumber(setting['value']);
  final choice = code == null ? null : plainChoice(setting, code);
  if (choice != null) {
    return (value: choice.words, tag: choice.tag);
  }
  final words = code == null
      ? null
      : _plainValues[setting['key']]?[code.round()];
  if (words == null) {
    return (value: plainApiText(display), tag: null);
  }
  final match = RegExp(r'\(([A-Z]{3})\)\s*$').firstMatch(display);
  return (
    value: words,
    tag: match == null ? null : 'no inversor: ${match.group(1)}',
  );
}

/// Takes the shorthand out of a text that comes from the server: "SOC" is
/// "carga", "FV" is "solar" and "SBU" says what it does.
String plainApiText(String text) => text
    .replaceAllMapped(
      RegExp(r'\bSBU\b'),
      (_) => 'solar, depois bateria, depois rede (no inversor: SBU)',
    )
    .replaceAll(RegExp(r'\bSOC\b'), 'carga')
    .replaceAll(RegExp(r'\bFV\b'), 'solar')
    .replaceAll(RegExp(r'\bBMS\b'), 'sistema da bateria');
