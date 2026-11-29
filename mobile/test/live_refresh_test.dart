import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/core/providers.dart';
import 'package:moebios_mobile/features/shell/live_refresh.dart';
import 'package:moebios_mobile/shared/clock_builder.dart';

import 'fake_clock.dart';
import 'support.dart';

DioException _tooMany() => DioException(
  requestOptions: RequestOptions(path: '/plants/1/dashboard'),
  response: Response(
    requestOptions: RequestOptions(path: '/plants/1/dashboard'),
    statusCode: 429,
  ),
  type: DioExceptionType.badResponse,
);

void main() {
  setUpAll(initPtBr);

  group('LiveRefresher', () {
    testWidgets('asks every 5 seconds, never before', (tester) async {
      var calls = 0;
      final refresher = LiveRefresher(
        poll: () async {
          calls++;
          return PollResult.ok;
        },
      )..start();

      await tester.pump(const Duration(milliseconds: 4900));
      expect(calls, 0);
      await tester.pump(const Duration(milliseconds: 200));
      expect(calls, 1);
      await tester.pump(const Duration(seconds: 5));
      expect(calls, 2);
      await tester.pump(const Duration(seconds: 5));
      expect(calls, 3);
      refresher.dispose();
    });

    testWidgets('never has a second request on top of one still on its way', (
      tester,
    ) async {
      var calls = 0;
      final answer = Completer<PollResult>();
      final refresher = LiveRefresher(
        poll: () {
          calls++;
          return answer.future;
        },
      )..start();

      await tester.pump(const Duration(seconds: 5));
      expect(calls, 1);
      expect(refresher.inFlight, isTrue);
      await tester.pump(const Duration(seconds: 55));
      expect(calls, 1, reason: 'a minute went by and the answer is not here');

      answer.complete(PollResult.ok);
      await tester.pump();
      expect(refresher.inFlight, isFalse);
      await tester.pump(const Duration(seconds: 4));
      expect(calls, 1, reason: 'the next round counts from the answer');
      await tester.pump(const Duration(seconds: 1));
      expect(calls, 2);
      refresher.dispose();
    });

    testWidgets('waits twice as long after each failure, up to 60 s, and '
        'goes back to 5 s with the first success', (tester) async {
      final results = <PollResult>[
        PollResult.failed,
        PollResult.failed,
        PollResult.failed,
        PollResult.failed,
        PollResult.failed,
        PollResult.failed,
        PollResult.ok,
        PollResult.ok,
      ];
      var calls = 0;
      final refresher = LiveRefresher(poll: () async => results[calls++])
        ..start();

      final waits = <int>[];
      // The wait that follows each of the first eight rounds.
      for (var round = 1; round <= 8; round++) {
        await tester.pump(refresher.wait);
        expect(calls, round);
        await tester.pump();
        waits.add(refresher.wait.inSeconds);
      }
      expect(waits, [10, 20, 40, 60, 60, 60, 5, 5]);
      refresher.dispose();
    });

    testWidgets('a round with nothing to ask leaves the rhythm alone', (
      tester,
    ) async {
      var calls = 0;
      final results = [PollResult.failed, PollResult.skipped, PollResult.ok];
      final refresher = LiveRefresher(poll: () async => results[calls++])
        ..start();

      await tester.pump(const Duration(seconds: 5));
      await tester.pump();
      expect(refresher.wait, const Duration(seconds: 10));
      await tester.pump(const Duration(seconds: 10));
      await tester.pump();
      expect(refresher.wait, const Duration(seconds: 10));
      await tester.pump(const Duration(seconds: 10));
      await tester.pump();
      expect(refresher.wait, const Duration(seconds: 5));
      refresher.dispose();
    });

    testWidgets('a quiet answer waits a minute, the next ordinary one is '
        'back to 5 s', (tester) async {
      var calls = 0;
      final results = [
        PollResult.quiet,
        PollResult.quiet,
        PollResult.ok,
        PollResult.ok,
      ];
      final refresher = LiveRefresher(poll: () async => results[calls++])
        ..start();

      await tester.pump(const Duration(seconds: 5));
      await tester.pump();
      expect(calls, 1);
      expect(refresher.wait, const Duration(seconds: 60));
      await tester.pump(const Duration(seconds: 59));
      expect(calls, 1);
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(calls, 2);
      expect(refresher.wait, const Duration(seconds: 60));
      await tester.pump(const Duration(seconds: 60));
      await tester.pump();
      expect(calls, 3);
      expect(refresher.wait, const Duration(seconds: 5));
      refresher.dispose();
    });

    testWidgets('a failure after a quiet answer stays at the minute', (
      tester,
    ) async {
      var calls = 0;
      final results = [PollResult.quiet, PollResult.failed, PollResult.ok];
      final refresher = LiveRefresher(poll: () async => results[calls++])
        ..start();
      await tester.pump(const Duration(seconds: 5));
      await tester.pump();
      await tester.pump(const Duration(seconds: 60));
      await tester.pump();
      expect(calls, 2);
      expect(
        refresher.wait,
        const Duration(seconds: 60),
        reason: 'the ceiling',
      );
      refresher.dispose();
    });

    testWidgets('reset: the rhythm is forgotten, a round comes at once and '
        'the answer on its way is thrown away', (tester) async {
      var calls = 0;
      final gates = <Completer<PollResult>>[];
      final refresher = LiveRefresher(
        poll: () {
          calls++;
          final gate = Completer<PollResult>();
          gates.add(gate);
          return gate.future;
        },
      )..start();

      await tester.pump(const Duration(seconds: 5));
      expect(calls, 1);

      refresher.reset();
      await tester.pump(Duration.zero);
      expect(calls, 2, reason: 'at once, even with the first still on its way');

      // The old answer says "quiet": it is not about this round.
      gates[0].complete(PollResult.quiet);
      await tester.pump();
      expect(refresher.wait, const Duration(seconds: 5));
      expect(refresher.inFlight, isTrue, reason: 'the new round is still out');

      gates[1].complete(PollResult.ok);
      await tester.pump();
      await tester.pump(const Duration(seconds: 5));
      expect(calls, 3);
      refresher.dispose();
    });

    testWidgets('reset while stopped keeps it stopped, and 5 s waiting', (
      tester,
    ) async {
      var calls = 0;
      final refresher = LiveRefresher(
        poll: () async {
          calls++;
          return PollResult.quiet;
        },
      )..start();
      await tester.pump(const Duration(seconds: 5));
      await tester.pump();
      expect(refresher.wait, const Duration(seconds: 60));
      refresher.stop();
      refresher.reset();
      await tester.pump(const Duration(minutes: 2));
      expect(calls, 1, reason: 'nothing is asked while it is stopped');
      expect(refresher.wait, const Duration(seconds: 5));
      refresher.dispose();
    });

    testWidgets('an exception is a failure, not the end of the rounds', (
      tester,
    ) async {
      var calls = 0;
      final refresher = LiveRefresher(
        poll: () async {
          calls++;
          if (calls == 1) {
            throw StateError('no signal');
          }
          return PollResult.ok;
        },
      )..start();

      await tester.pump(const Duration(seconds: 5));
      await tester.pump();
      expect(refresher.wait, const Duration(seconds: 10));
      await tester.pump(const Duration(seconds: 10));
      expect(calls, 2);
      refresher.dispose();
    });

    testWidgets('stop() ends the rounds, even for a request on its way', (
      tester,
    ) async {
      var calls = 0;
      final answer = Completer<PollResult>();
      final refresher = LiveRefresher(
        poll: () {
          calls++;
          return answer.future;
        },
      )..start();

      await tester.pump(const Duration(seconds: 5));
      expect(calls, 1);
      refresher.stop();
      answer.complete(PollResult.ok);
      await tester.pump(const Duration(minutes: 2));
      expect(calls, 1);
      expect(refresher.running, isFalse);
      refresher.dispose();
    });

    testWidgets('back from the background it asks at once, unless it just '
        'did', (tester) async {
      final clock = FakeClock();
      var calls = 0;
      final refresher = LiveRefresher(
        now: clock.call,
        poll: () async {
          calls++;
          return PollResult.ok;
        },
      )..start();

      await clock.pass(tester, const Duration(seconds: 5));
      expect(calls, 1);

      refresher.stop();
      await clock.pass(tester, const Duration(minutes: 3));
      expect(calls, 1, reason: 'in the background nothing is asked');

      refresher.start(pollNow: true);
      await tester.pump(Duration.zero);
      expect(calls, 2, reason: 'the last answer is old: ask at once');

      // A quick away-and-back: the last round was a moment ago.
      refresher
        ..stop()
        ..start(pollNow: true);
      await clock.pass(tester, const Duration(seconds: 2));
      expect(calls, 2);
      await clock.pass(tester, const Duration(seconds: 3));
      expect(calls, 3, reason: '5 s after the last round');
      refresher.dispose();
    });

    testWidgets('start() twice does not double the rounds', (tester) async {
      var calls = 0;
      final refresher = LiveRefresher(
        poll: () async {
          calls++;
          return PollResult.ok;
        },
      )..start();
      refresher.start();
      await tester.pump(const Duration(seconds: 5));
      expect(calls, 1);
      refresher.dispose();
    });
  });

  group('LiveRefreshScope', () {
    var asked = 0;
    late FakeClock clock;
    Future<Map<String, dynamic>> Function() answer = () async => {};
    final flag = ValueNotifier<bool>(true);

    Widget scope({bool? initiallyActive, int? plantId = 1}) {
      flag.value = initiallyActive ?? true;
      return ProviderScope(
        overrides: [
          if (plantId != null)
            selectedPlantProvider.overrideWith(() => FixedPlant(plantId)),
          deviceClockProvider.overrideWithValue(clock.call),
          dashboardProvider(1).overrideWith((ref) {
            asked++;
            return answer();
          }),
        ],
        child: MaterialApp(
          home: ValueListenableBuilder<bool>(
            valueListenable: flag,
            builder: (context, active, _) => LiveRefreshScope(
              active: active,
              // What the overview screen does: it watches the answer.
              child: Consumer(
                builder: (context, ref, _) {
                  final id = ref.watch(selectedPlantProvider);
                  if (id != null) {
                    ref.watch(dashboardProvider(id));
                  }
                  return const SizedBox();
                },
              ),
            ),
          ),
        ),
      );
    }

    setUp(() {
      asked = 0;
      clock = FakeClock();
      answer = () async => {'server_time': 1.0};
    });

    tearDown(() {
      TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      );
    });

    testWidgets('on the overview, in front: one request every 5 seconds', (
      tester,
    ) async {
      await tester.pumpWidget(scope());
      await tester.pump();
      expect(asked, 1, reason: 'the first load of the screen');

      await clock.pass(tester, const Duration(seconds: 4));
      expect(asked, 1);
      await clock.pass(tester, const Duration(seconds: 1));
      expect(asked, 2);
      await clock.pass(tester, const Duration(seconds: 25));
      expect(asked, 7, reason: 'six rounds in 30 s, after the load');
    });

    testWidgets('on any other tab nothing is asked', (tester) async {
      await tester.pumpWidget(scope(initiallyActive: false));
      await tester.pump();
      expect(asked, 1);
      await clock.pass(tester, const Duration(minutes: 2));
      expect(asked, 1);
    });

    testWidgets('going to another tab stops it, coming back starts it', (
      tester,
    ) async {
      await tester.pumpWidget(scope());
      await tester.pump();
      await clock.pass(tester, const Duration(seconds: 5));
      expect(asked, 2);

      flag.value = false;
      await tester.pump();
      await clock.pass(tester, const Duration(minutes: 1));
      expect(asked, 2);

      flag.value = true;
      await tester.pump();
      await clock.pass(tester, const Duration(seconds: 4));
      expect(asked, 2);
      await clock.pass(tester, const Duration(seconds: 1));
      expect(asked, 3);
    });

    testWidgets('in the background nothing is asked; back in front, at once', (
      tester,
    ) async {
      await tester.pumpWidget(scope());
      await tester.pump();
      await clock.pass(tester, const Duration(seconds: 5));
      expect(asked, 2);

      final binding = TestWidgetsFlutterBinding.instance;
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await clock.pass(tester, const Duration(minutes: 5));
      expect(asked, 2);

      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(Duration.zero);
      expect(asked, 3, reason: 'the data on screen is old: ask at once');
      await clock.pass(tester, const Duration(seconds: 5));
      expect(asked, 4);
    });

    testWidgets('without a chosen plant it asks for nothing', (tester) async {
      await tester.pumpWidget(scope(plantId: null));
      await tester.pump();
      await clock.pass(tester, const Duration(minutes: 1));
      expect(asked, 0);
    });

    testWidgets('a slow answer is waited for, not asked again', (tester) async {
      final pending = Completer<Map<String, dynamic>>();
      var first = true;
      answer = () {
        if (first) {
          first = false;
          return Future.value({'server_time': 1.0});
        }
        return pending.future;
      };
      await tester.pumpWidget(scope());
      await tester.pump();
      await clock.pass(tester, const Duration(seconds: 5));
      expect(asked, 2, reason: 'the round that is now waiting');

      await clock.pass(tester, const Duration(minutes: 1));
      expect(asked, 2, reason: 'a minute and still one request');

      pending.complete({'server_time': 2.0});
      await tester.pump();
      await clock.pass(tester, const Duration(seconds: 5));
      expect(asked, 3);
    });

    testWidgets('a pull to refresh already on its way is not doubled', (
      tester,
    ) async {
      await tester.pumpWidget(scope());
      await tester.pump();
      final pending = Completer<Map<String, dynamic>>();
      answer = () => pending.future;
      ProviderScope.containerOf(tester.element(find.byType(LiveRefreshScope)))
          .invalidate(dashboardProvider(1));
      await tester.pump();
      expect(asked, 2);

      await clock.pass(tester, const Duration(seconds: 20));
      expect(asked, 2, reason: 'the manual refresh is still the only one');
      pending.complete({'server_time': 2.0});
      await tester.pump();
    });

    testWidgets('429 and errors slow it down; the first success is back to '
        '5 s', (tester) async {
      var failing = false;
      answer = () async {
        if (failing) {
          throw _tooMany();
        }
        return {'server_time': 1.0};
      };
      await tester.pumpWidget(scope());
      await tester.pump();
      expect(asked, 1);

      failing = true;
      // Rounds at 5 s (fails), +10 s, +20 s, +40 s, +60 s.
      await clock.pass(tester, const Duration(seconds: 5));
      expect(asked, 2);
      await clock.pass(tester, const Duration(seconds: 9));
      expect(asked, 2);
      await clock.pass(tester, const Duration(seconds: 1));
      expect(asked, 3);
      await clock.pass(tester, const Duration(seconds: 19));
      expect(asked, 3);
      await clock.pass(tester, const Duration(seconds: 1));
      expect(asked, 4);
      await clock.pass(tester, const Duration(seconds: 39));
      expect(asked, 4);
      await clock.pass(tester, const Duration(seconds: 1));
      expect(asked, 5);
      await clock.pass(tester, const Duration(seconds: 59));
      expect(asked, 5, reason: 'the ceiling is 60 s');
      await clock.pass(tester, const Duration(seconds: 1));
      expect(asked, 6);

      failing = false;
      await clock.pass(tester, const Duration(seconds: 60));
      expect(asked, 7, reason: 'this one succeeds');
      await clock.pass(tester, const Duration(seconds: 5));
      expect(asked, 8);
      await clock.pass(tester, const Duration(seconds: 5));
      expect(asked, 9, reason: 'back to every 5 s');
    });
  });
}
