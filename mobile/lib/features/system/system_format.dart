import 'package:intl/intl.dart';

import '../../shared/formatters.dart';

/// Plain words for the state a diagram item or equipment is in.
String localizedEquipmentStatus(Object? value) =>
    switch (value?.toString().toLowerCase()) {
      'online' || 'connected' || 'conectado' || 'installed' => 'Conectado',
      'offline' || 'disconnected' => 'Sem comunicação',
      'operational' || 'valid' || 'approved' => 'Validado',
      'unknown' ||
      'inconclusive' ||
      'unverified' ||
      'pending' => 'Precisa de confirmação',
      'invalid' || 'error' || 'blocked' => 'Incompatibilidade encontrada',
      'draft' => 'Rascunho',
      'active' => 'Ativo',
      'inactive' => 'Inativo',
      _ => 'Não informado',
    };

/// The name a person gave an inverter, else the one it came with.
String inverterDisplayName(Map<String, dynamic> inverter) {
  final nickname = inverter['nickname']?.toString().trim() ?? '';
  if (nickname.isNotEmpty) {
    return nickname;
  }
  final name = inverter['name']?.toString().trim() ?? '';
  return name.isNotEmpty ? name : 'Inversor';
}

/// "1 placa" / "8 placas".
String pluralText(num count, String one, String many) =>
    '${formatValue(count, decimals: 0)} ${count == 1 ? one : many}';

/// "hoje às 15:04", "ontem às 17:46", "14/10 às 05:36" and, from another
/// year, "14/10/2025 às 05:36": how the website says when a reading was made.
String sinceText(DateTime moment, DateTime now) {
  final at = moment.toLocal();
  final today = now.toLocal();
  final time = DateFormat('HH:mm').format(at);
  bool sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;
  if (sameDay(at, today)) {
    return 'hoje às $time';
  }
  if (sameDay(at, today.subtract(const Duration(days: 1)))) {
    return 'ontem às $time';
  }
  final date = DateFormat(at.year == today.year ? 'dd/MM' : 'dd/MM/yyyy')
      .format(at);
  return '$date às $time';
}

/// What the server clock says it is (the phone's own clock only when the
/// answer carries none).
DateTime serverNow(Map<String, dynamic> dashboard) {
  final seconds = parseNumber(dashboard['server_time']);
  return seconds == null
      ? DateTime.now()
      : DateTime.fromMillisecondsSinceEpoch(
          (seconds * 1000).round(),
          isUtc: true,
        ).toLocal();
}

/// Whether an inverter answered in the last 90 seconds of the server clock:
/// the same rule as the website, so the two say the same thing.
bool isLiveInverter(Map<String, dynamic> inverter, DateTime now) {
  if (inverter['online'] != true) {
    return false;
  }
  final reading = parseNumber(inverter['timestamp']);
  if (reading == null || reading <= 0) {
    return false;
  }
  return now.millisecondsSinceEpoch / 1000 - reading <= 90;
}

/// A number as it is typed in a field in Brazil: no thousands separator, a
/// comma for the decimals ("5500", "2,4"). It reads back to the same number
/// with [parseLocalizedNumber], so a field filled with it and saved untouched
/// keeps its value.
String plainNumberText(num value) {
  final whole = value.roundToDouble() == value.toDouble();
  return whole
      ? value.round().toString()
      : value.toString().replaceAll('.', ',');
}

/// What a person typed as a number, read the Brazilian way: a comma is the
/// decimal mark and a dot between groups of three digits is the thousands
/// mark ("5.500" is 5500, "5.500,5" is 5500.5), while a dot with other digits
/// after it is taken as the decimal mark ("1.5" is 1.5, "0.750" is 0.75).
/// A dot after the comma ("1,234.5") is not a number. Null when it is not.
double? parseLocalizedNumber(String text) {
  var value = text.trim().replaceAll(RegExp(r'\s'), '');
  if (value.isEmpty) {
    return null;
  }
  if (value.contains(',')) {
    // The comma is the decimal mark: what comes after it is digits only, and
    // before it a dot can only be a thousands mark ("1.234,5"). "1,234.5" is
    // the American way and is not read: it would be 1,2345 by mistake.
    final parts = value.split(',');
    if (parts.length != 2) {
      return null;
    }
    final whole = parts[0];
    final decimals = parts[1];
    final grouped = RegExp(r'^[1-9]\d{0,2}(\.\d{3})+$').hasMatch(whole);
    if (decimals.contains('.') || (whole.contains('.') && !grouped)) {
      return null;
    }
    value = '${whole.replaceAll('.', '')}.$decimals';
  } else if (RegExp(r'^[1-9]\d{0,2}(\.\d{3})+$').hasMatch(value)) {
    value = value.replaceAll('.', '');
  }
  final number = double.tryParse(value);
  return number != null && number.isFinite ? number : null;
}
