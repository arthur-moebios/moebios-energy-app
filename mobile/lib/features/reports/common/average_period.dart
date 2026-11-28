import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../../shared/formatters.dart';
import '../history/history_models.dart';

/// The period the averages of Simulações, Planejamento and Modos are made
/// from. The server accepts exactly these (7, 14, 21, 30 days, 3, 6 and 12
/// months); the choice is one for the three tabs and is kept on the device.
const averagePeriodOptions = [7, 14, 21, 30, 90, 180, 365];

/// What the tabs worked on before the owner could choose.
const defaultAveragePeriod = 7;

bool isAveragePeriod(Object? value) =>
    value is int && averagePeriodOptions.contains(value);

/// "7 dias", "30 dias", "3 meses", "6 meses", "12 meses".
String averagePeriodLabel(int days) => switch (days) {
  90 => '3 meses',
  180 => '6 meses',
  365 => '12 meses',
  1 => '1 dia',
  _ => '$days dias',
};

/// "dos últimos 30 dias", "dos últimos 6 meses".
String averagePeriodPhrase(int days) =>
    'dos últimos ${averagePeriodLabel(days)}';

/// "Calculando a média de 6 meses…"
String averagePeriodCalculating(int days) =>
    'Calculando a média de ${averagePeriodLabel(days)}…';

// -- Kept on the device ------------------------------------------------------

abstract class AveragePeriodStore {
  Future<int?> load();
  Future<void> save(int days);
}

/// Uses the secure storage the app already depends on (the same one that keeps
/// the choices of Modos); no new package.
class SecureAveragePeriodStore implements AveragePeriodStore {
  const SecureAveragePeriodStore([
    this._storage = const FlutterSecureStorage(),
  ]);

  final FlutterSecureStorage _storage;

  static const key = 'average_period_days_v1';

  @override
  Future<int?> load() async {
    try {
      return int.tryParse(await _storage.read(key: key) ?? '');
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> save(int days) async {
    try {
      await _storage.write(key: key, value: '$days');
    } catch (_) {
      // A convenience; never block the screen on it.
    }
  }
}

final averagePeriodStoreProvider = Provider<AveragePeriodStore>(
  (ref) => const SecureAveragePeriodStore(),
);

/// The period chosen, shared by Simulações, Planejamento and Modos. It is
/// loading only while the saved choice is read, so the tabs do not ask the
/// server for 7 days before asking for the 6 months that were chosen.
final averagePeriodProvider = AsyncNotifierProvider<AveragePeriodNotifier, int>(
  AveragePeriodNotifier.new,
);

class AveragePeriodNotifier extends AsyncNotifier<int> {
  @override
  Future<int> build() async {
    // The tabs wait for this: a storage that does not answer (or fails) must
    // not keep them waiting for good, so they open on 7 days.
    try {
      final saved = await ref
          .read(averagePeriodStoreProvider)
          .load()
          .timeout(const Duration(seconds: 3), onTimeout: () => null);
      return isAveragePeriod(saved) ? saved! : defaultAveragePeriod;
    } catch (_) {
      return defaultAveragePeriod;
    }
  }

  void choose(int days) {
    if (!isAveragePeriod(days) || state.value == days) {
      return;
    }
    state = AsyncData(days);
    unawaited(ref.read(averagePeriodStoreProvider).save(days));
  }
}

// -- How much history there is -----------------------------------------------

/// What an answer says about the history behind an average: the days asked
/// for, the days that really have a measurement (and since when) and the
/// complete days the average is made of. Every field is optional (an old
/// cached answer has none of the new ones).
class AverageHistory {
  const AverageHistory({
    this.name,
    this.requested,
    this.withData,
    this.firstDay,
    this.used,
  });

  factory AverageHistory.fromInverter(Map<String, dynamic> inverter) {
    int? whole(Object? value) => parseNumber(value)?.round();
    return AverageHistory(
      name: inverter['name']?.toString(),
      requested: whole(inverter['days_requested']),
      withData: whole(inverter['days_with_data']),
      firstDay: _isoDay(inverter['first_day']),
      // The complete days of the sun hours, as the website says it.
      used: whole(asJsonMap(inverter['day'])['complete_periods']),
    );
  }

  /// The inverter (said when more than one is on the screen).
  final String? name;
  final int? requested;
  final int? withData;

  /// yyyy-MM-dd of the first day with a measurement.
  final String? firstDay;

  /// The complete days the average is made of.
  final int? used;

  /// Fewer days with a measurement than the period asked for.
  bool get isShort {
    final asked = requested;
    final had = withData;
    return asked != null && had != null && had < asked;
  }

  static String? _isoDay(Object? value) =>
      value is String && RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)
      ? value
      : null;
}

String _days(int count) => '$count ${count == 1 ? 'dia' : 'dias'}';

/// "12/10", with the year when it is not this one ("12/10/2025").
String _since(String? iso, DateTime now) {
  if (iso == null) {
    return '';
  }
  final year = int.parse(iso.substring(0, 4));
  return year == now.year ? dayMonth(iso) : '${dayMonth(iso)}/$year';
}

/// "Este inversor tem medição desde 12/10: 47 dias. A média usa os 46 dias
/// completos." Null when the history covers the period (or the answer does
/// not say). [named] says the inverter's name instead of "Este inversor"
/// ("127v: medição desde 12/10 (47 dias). …"), as the website does when more
/// than one inverter is on the screen.
String? shortHistoryNotice(
  AverageHistory history, {
  bool named = false,
  DateTime? now,
}) {
  if (!history.isShort) {
    return null;
  }
  final had = history.withData!;
  final used = history.used;
  final usedText = used == null
      ? ''
      : used > 0
      ? ' A média usa ${used == 1 ? 'o' : 'os'} ${_days(used)} completo${used == 1 ? '' : 's'}.'
      : ' Ainda não há dia completo para a média.';
  final since = _since(history.firstDay, now ?? DateTime.now());
  final from = since.isEmpty ? '' : ' desde $since';
  final name = history.name ?? '';
  if (had == 0) {
    return named && name.isNotEmpty
        ? '$name: ainda sem medição neste período.'
        : 'Este inversor ainda não tem medição neste período.';
  }
  if (named && name.isNotEmpty) {
    return '$name: medição$from (${_days(had)}).$usedText';
  }
  return 'Este inversor tem medição$from: ${_days(had)}.$usedText';
}

/// The notices of Planejamento and Simulações, from the `planning_summary` of
/// the answer: one per inverter that has less history than the period. With an
/// [inverterId] only that inverter speaks; null is the whole plant, where each
/// inverter is called by its name when there is more than one.
List<String> averageHistoryNotices(
  Map<String, dynamic>? report, {
  int? inverterId,
}) {
  final all = asJsonMaps(asJsonMap(report?['planning_summary'])['inverters']);
  final chosen = inverterId == null
      ? all
      : all.where((item) => '${item['inverter_id']}' == '$inverterId').toList();
  final named = inverterId == null && chosen.length > 1;
  return [
    for (final inverter in chosen)
      ?shortHistoryNotice(AverageHistory.fromInverter(inverter), named: named),
  ];
}

/// The notice of Modos, from the fields at the top of its answer; [complete]
/// is the number of complete days the average used (`provenance.days_used`).
String? modesHistoryNotice({
  int? requested,
  int? withData,
  String? firstDay,
  int? complete,
}) => shortHistoryNotice(
  AverageHistory(
    requested: requested,
    withData: withData,
    firstDay: firstDay,
    used: complete,
  ),
);
