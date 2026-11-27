import 'package:intl/intl.dart';

final _decimalFormat = NumberFormat.decimalPattern('pt_BR');

Map<String, dynamic> asJsonMap(Object? value) {
  if (value is Map<String, dynamic>) {
    return value;
  }
  if (value is Map) {
    return value.map((key, item) => MapEntry(key.toString(), item));
  }
  return <String, dynamic>{};
}

List<Map<String, dynamic>> asJsonMaps(Object? value) {
  if (value is! List) {
    return <Map<String, dynamic>>[];
  }
  return value.whereType<Map>().map(asJsonMap).toList(growable: false);
}

String formatValue(Object? value, {int decimals = 1, String suffix = ''}) {
  final number = parseNumber(value);
  if (number == null) {
    return '—';
  }

  return '${NumberFormat.decimalPatternDigits(locale: 'pt_BR', decimalDigits: decimals).format(number)}$suffix';
}

String formatEnergy(Object? value) {
  final number = parseNumber(value);
  return number == null ? '—' : '${_decimalFormat.format(number)} kWh';
}

String formatPower(Object? value) {
  final number = parseNumber(value);
  if (number == null) {
    return '—';
  }
  if (number.abs() >= 1000) {
    return '${NumberFormat.decimalPatternDigits(locale: 'pt_BR', decimalDigits: 2).format(number / 1000)} kW';
  }
  return '${NumberFormat.decimalPatternDigits(locale: 'pt_BR', decimalDigits: 0).format(number)} W';
}

double? parseNumber(Object? value) {
  if (value is num && value.isFinite) {
    return value.toDouble();
  }
  if (value is String) {
    final parsed = double.tryParse(value);
    return parsed != null && parsed.isFinite ? parsed : null;
  }
  return null;
}

int? requiredModuleCount(Object? requiredKwp, int moduleWp) {
  final kwp = parseNumber(requiredKwp);
  if (kwp == null || kwp <= 0 || moduleWp <= 0) {
    return null;
  }
  return (kwp * 1000 / moduleWp).ceil();
}

DateTime? parseTimestamp(Object? value) {
  if (value is num && value.isFinite) {
    return DateTime.fromMillisecondsSinceEpoch(
      (value * 1000).round(),
      isUtc: true,
    ).toLocal();
  }
  if (value is String) {
    return DateTime.tryParse(value)?.toLocal();
  }
  return null;
}

String formatTimestamp(Object? value) {
  final date = parseTimestamp(value);
  return date == null
      ? 'Horário indisponível'
      : DateFormat('d MMM · HH:mm', 'pt_BR').format(date);
}

String formatDate(String value) {
  final date = DateTime.tryParse(value);
  return date == null ? value : DateFormat('d MMM yyyy', 'pt_BR').format(date);
}
