import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/features/dashboard/reading_age.dart';
import 'package:moebios_mobile/shared/clock_builder.dart';

import 'fake_clock.dart';

void main() {
  group('ageInWords', () {
    test('"agora" for the first seconds', () {
      expect(ageInWords(0), 'agora');
      expect(ageInWords(0.4), 'agora');
      expect(ageInWords(4.4), 'agora');
      expect(ageInWords(-3), 'agora', reason: 'a clock a bit ahead');
    });

    test('seconds, then minutes, then hours', () {
      expect(ageInWords(5), 'há 5 s');
      expect(ageInWords(8), 'há 8 s');
      expect(ageInWords(8.4), 'há 8 s');
      expect(ageInWords(59), 'há 59 s');
      expect(ageInWords(60), 'há 1 min');
      expect(ageInWords(120), 'há 2 min');
      expect(ageInWords(185), 'há 3 min');
      expect(ageInWords(3900), 'há 1 h 5 min');
      expect(ageInWords(7 * 3600), 'há 7 h');
      expect(ageInWords(3 * 86400), 'há 3 dia(s)');
    });
  });

  group('ReadingClock', () {
    final received = DateTime.fromMillisecondsSinceEpoch(1000000 * 1000);

    test('the age the server saw, plus what went by on the device', () {
      final clock = ReadingClock(receivedAt: received, serverTime: 1000000);
      // A reading taken 3 s before the server answered.
      expect(clock.ageOf(999997, received), 3);
      expect(clock.ageOf(999997, received.add(const Duration(seconds: 5))), 8);
      expect(
        clock.ageOf(999997, received.add(const Duration(minutes: 2))),
        123,
      );
      expect(clock.sinceReceived(received.add(const Duration(seconds: 7))), 7);
    });

    test('never negative, and null without a usable timestamp', () {
      final clock = ReadingClock(receivedAt: received, serverTime: 1000000);
      expect(clock.ageOf(1000002, received), 0, reason: 'taken "later"');
      expect(clock.ageOf(null, received), isNull);
      expect(clock.ageOf('x', received), isNull);
    });

    test('without the server time it counts from the device clock', () {
      final clock = ReadingClock(receivedAt: received);
      expect(clock.ageOf(999990, received), 10);
    });
  });

  group('ClockBuilder', () {
    Widget host({
      required FakeClock clock,
      required String Function(DateTime now) select,
      required void Function() onParentBuild,
      required void Function(String value) onBuild,
    }) => ProviderScope(
      overrides: [deviceClockProvider.overrideWithValue(clock.call)],
      child: MaterialApp(
        home: Builder(
          builder: (context) {
            onParentBuild();
            return ClockBuilder<String>(
              select: select,
              builder: (context, value) {
                onBuild(value);
                return Text(value);
              },
            );
          },
        ),
      ),
    );

    testWidgets('counts seconds in its own text, not in the parent', (
      tester,
    ) async {
      final clock = FakeClock();
      final start = clock.now;
      var parentBuilds = 0;
      await tester.pumpWidget(
        host(
          clock: clock,
          select: (now) => ageInWords(now.difference(start).inSeconds),
          onParentBuild: () => parentBuilds++,
          onBuild: (_) {},
        ),
      );
      expect(find.text('agora'), findsOneWidget);

      await clock.pass(tester, const Duration(seconds: 8));
      expect(find.text('há 8 s'), findsOneWidget);
      await clock.pass(tester, const Duration(seconds: 112));
      expect(find.text('há 2 min'), findsOneWidget);
      expect(parentBuilds, 1, reason: 'the clock never rebuilds the parent');
    });

    testWidgets('draws again only when what it shows changes', (tester) async {
      final clock = FakeClock();
      final start = clock.now;
      final shown = <String>[];
      await tester.pumpWidget(
        host(
          clock: clock,
          select: (now) => ageInWords(now.difference(start).inSeconds),
          onParentBuild: () {},
          onBuild: shown.add,
        ),
      );
      await clock.pass(tester, const Duration(seconds: 4));
      expect(shown, ['agora'], reason: 'four ticks, still "agora"');

      await clock.pass(tester, const Duration(seconds: 3));
      expect(shown, ['agora', 'há 5 s', 'há 6 s', 'há 7 s']);
    });

    testWidgets('does not count while it is off screen', (tester) async {
      final clock = FakeClock();
      final start = clock.now;
      final shown = <String>[];
      final onScreen = ValueNotifier<bool>(true);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [deviceClockProvider.overrideWithValue(clock.call)],
          child: MaterialApp(
            home: ValueListenableBuilder<bool>(
              valueListenable: onScreen,
              builder: (context, visible, child) =>
                  TickerMode(enabled: visible, child: child!),
              child: ClockBuilder<String>(
                select: (now) => ageInWords(now.difference(start).inSeconds),
                builder: (context, value) {
                  shown.add(value);
                  return Text(value);
                },
              ),
            ),
          ),
        ),
      );
      onScreen.value = false;
      await tester.pump();
      shown.clear();

      await clock.pass(tester, const Duration(seconds: 30));
      expect(shown, isEmpty);

      onScreen.value = true;
      await tester.pump();
      expect(find.text('há 30 s'), findsOneWidget, reason: 'caught up');
    });
  });
}
