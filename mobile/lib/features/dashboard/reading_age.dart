import '../../shared/formatters.dart';
import '../live/live_situation.dart';

/// How old a reading is, in plain words: "agora", "há 8 s", "há 2 min",
/// "há 1 h 5 min". Under 5 seconds is "agora": the inverter itself reports
/// every 5 seconds.
String ageInWords(num seconds) {
  final whole = seconds < 0 ? 0 : seconds.round();
  return whole < 5 ? 'agora' : 'há ${LiveSituation.span(whole)}';
}

/// One answer of the overview, to tell how old things in it are at any
/// moment: the age the server saw when it answered, plus the time that went
/// by on the device since. The same arithmetic the web card does.
class ReadingClock {
  const ReadingClock({required this.receivedAt, this.serverTime});

  /// When the answer reached the device.
  final DateTime receivedAt;

  /// The `server_time` of the answer (epoch seconds), when it came.
  final double? serverTime;

  /// Seconds since the answer arrived.
  double sinceReceived(DateTime now) =>
      _clamp(now.difference(receivedAt).inMilliseconds / 1000);

  /// Seconds since the reading with [timestamp] (epoch seconds) was taken;
  /// null when there is no usable timestamp.
  double? ageOf(Object? timestamp, DateTime now) {
    final taken = parseNumber(timestamp);
    if (taken == null) {
      return null;
    }
    final server = serverTime ?? receivedAt.millisecondsSinceEpoch / 1000;
    return _clamp(server - taken + sinceReceived(now));
  }

  static double _clamp(double seconds) => seconds < 0 ? 0 : seconds;
}
