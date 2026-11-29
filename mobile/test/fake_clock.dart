import 'package:flutter_test/flutter_test.dart';

/// A device clock the test moves together with the fake time of the widgets.
class FakeClock {
  FakeClock([DateTime? start]) : now = start ?? DateTime.utc(2026, 11, 28, 15);

  DateTime now;

  DateTime call() => now;

  /// Lets [duration] go by, one second at a time so that timers and the clock
  /// agree on every instant.
  Future<void> pass(WidgetTester tester, Duration duration) async {
    var left = duration;
    while (left > Duration.zero) {
      final step = left > const Duration(seconds: 1)
          ? const Duration(seconds: 1)
          : left;
      now = now.add(step);
      await tester.pump(step);
      left -= step;
    }
  }
}
