import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/core/network/api_client.dart';
import 'package:moebios_mobile/features/reports/simulations/whatif_controller.dart';
import 'package:moebios_mobile/features/reports/simulations/whatif_models.dart';
import 'package:moebios_mobile/shared/clock_builder.dart';

import 'support.dart';

/// "Simular um dia": what is asked of the server and when, what is kept, what
/// is dropped and what the screen is told when it goes wrong.

/// One call to the server that the test answers (or does not) by hand.
class _Call {
  _Call(this.plantId, this.query, this.cancel);

  final int plantId;
  final Map<String, String> query;
  final CancelToken cancel;
  final done = Completer<JsonMap>();

  void answer(String fixtureName) => done.complete(fixture(fixtureName));

  void fail(DioException error) => done.completeError(error);
}

DioException _http(int status, {Object? body, Map<String, String>? headers}) {
  final options = RequestOptions(path: '/what-if');
  return DioException(
    requestOptions: options,
    type: DioExceptionType.badResponse,
    response: Response(
      requestOptions: options,
      statusCode: status,
      data: body,
      headers: Headers.fromMap({
        for (final entry in (headers ?? const <String, String>{}).entries)
          entry.key: [entry.value],
      }),
    ),
  );
}

class _Harness {
  _Harness() {
    container = ProviderContainer(
      overrides: [
        whatIfFetcherProvider.overrideWithValue((plantId, query, cancel) {
          final call = _Call(plantId, query, cancel);
          calls.add(call);
          return call.done.future;
        }),
        deviceClockProvider.overrideWithValue(() => now),
      ],
    );
    container.listen(whatIfProvider(1), (previous, next) {});
  }

  late final ProviderContainer container;
  final calls = <_Call>[];
  DateTime now = DateTime.utc(2026, 11, 28, 15);

  WhatIfController get controller => container.read(whatIfProvider(1).notifier);
  WhatIfState get state => container.read(whatIfProvider(1));

  /// What was asked in the last call, as "name=value&…".
  String get lastQuery =>
      calls.last.query.entries.map((e) => '${e.key}=${e.value}').join('&');

  /// Lets [duration] go by, for the timers of the controller and for its clock.
  Future<void> pass(WidgetTester tester, Duration duration) async {
    now = now.add(duration);
    await tester.pump(duration);
  }

  /// The first call of an inverter and its answer.
  Future<void> open(WidgetTester tester, {int inverter = 1}) async {
    controller.selectInverter(inverter);
    await tester.pump();
    calls.last.answer('whatif_default.json');
    await tester.pump();
  }
}

/// Runs [body] with a harness and drops it at the end, so no timer is left.
void _scenario(
  String name,
  Future<void> Function(WidgetTester tester, _Harness h) body,
) {
  testWidgets(name, (tester) async {
    final h = _Harness();
    try {
      await body(tester, h);
    } finally {
      h.container.dispose();
    }
  });
}

void main() {
  group('the first request', () {
    _scenario('goes out at once, with the inverter and nothing else', (
      tester,
      h,
    ) async {
      h.controller.selectInverter(3);
      expect(h.state.phase, WhatIfPhase.loading);
      await tester.pump();
      expect(h.calls, hasLength(1));
      expect(h.calls.single.plantId, 1);
      expect(h.lastQuery, 'inverter_id=3');
    });

    _scenario('shows the answer and the limits the controls are made from', (
      tester,
      h,
    ) async {
      await h.open(tester);
      expect(h.state.phase, WhatIfPhase.ready);
      expect(h.state.answer!.isOk, isTrue);
      expect(h.state.options!.extraBatteries.max, 8);
      expect(h.state.options!.consumption.step, 5);
      expect(h.state.options!.outageStart.max, 23);
    });

    _scenario('the whole plant asks for nothing', (tester, h) async {
      h.controller.selectInverter(null);
      await tester.pump(const Duration(seconds: 2));
      expect(h.calls, isEmpty);
      expect(h.state.phase, WhatIfPhase.idle);
    });

    _scenario('an answer that is not ok keeps the sentence of the server', (
      tester,
      h,
    ) async {
      h.controller.selectInverter(1);
      await tester.pump();
      h.calls.last.answer('whatif_no_battery.json');
      await tester.pump();
      expect(h.state.phase, WhatIfPhase.ready);
      expect(h.state.answer!.status, 'no_battery');
      expect(h.state.answer!.message, contains('não tem bateria'));
      // No limits came with it: no controls.
      expect(h.state.options, isNull);
    });

    _scenario('"sem dados" keeps the limits, so the controls stay', (
      tester,
      h,
    ) async {
      h.controller.selectInverter(1);
      await tester.pump();
      h.calls.last.answer('whatif_insufficient.json');
      await tester.pump();
      expect(h.state.answer!.status, 'insufficient_history');
      expect(h.state.options, isNotNull);
    });
  });

  group('an answer that is not the answer of the server', () {
    // An empty body, a page of a Wi-Fi portal (200 text/html) or JSON that is
    // not an object comes out of the API client as {}.
    for (final (name, body) in <(String, Map<String, dynamic>)>[
      ('{}', <String, dynamic>{}),
      ('an unknown status', {'status': 'banana', 'message': 'x'}),
      ('a status that is not text', {'status': 3}),
    ]) {
      _scenario('$name is a failure to try again, and is not kept', (
        tester,
        h,
      ) async {
        h.controller.selectInverter(1);
        await tester.pump();
        h.calls.last.done.complete(body);
        await tester.pump();
        expect(h.state.phase, WhatIfPhase.failed);
        expect(h.state.failure!.kind, WhatIfFailureKind.error);
        expect(h.state.failure!.title, 'Não foi possível simular agora');
        expect(h.state.failure!.canRetry, isTrue);
        expect(h.state.answer, isNull);
        // Back to the same choices: asked again, not taken from the cache.
        h.controller.selectInverter(null);
        h.controller.selectInverter(1);
        await tester.pump();
        expect(h.calls, hasLength(2));
        h.calls.last.answer('whatif_default.json');
        await tester.pump();
        expect(h.state.phase, WhatIfPhase.ready);
        // The good answer is kept.
        h.controller.selectInverter(null);
        h.controller.selectInverter(1);
        await tester.pump();
        expect(h.calls, hasLength(2));
      });
    }

    _scenario('"Tentar de novo" asks again after it', (tester, h) async {
      h.controller.selectInverter(1);
      await tester.pump();
      h.calls.last.done.complete(<String, dynamic>{});
      await tester.pump();
      h.controller.retry();
      await tester.pump();
      expect(h.calls, hasLength(2));
      h.calls.last.answer('whatif_default.json');
      await tester.pump();
      expect(h.state.phase, WhatIfPhase.ready);
    });
  });

  group('only what differs from the default is asked', () {
    _scenario('each control, and the way back', (tester, h) async {
      await h.open(tester);
      Future<String> ask(void Function() change) async {
        change();
        await tester.pump(whatIfDebounce);
        final query = h.lastQuery;
        h.calls.last.answer('whatif_default.json');
        await tester.pump();
        return query;
      }

      expect(
        await ask(() => h.controller.setExtraBatteries(2)),
        'extra_batteries=2&inverter_id=1',
      );
      expect(
        await ask(() => h.controller.setExtraPanels(4)),
        'extra_batteries=2&extra_panels=4&inverter_id=1',
      );
      expect(
        await ask(() => h.controller.setConsumption(-20)),
        'consumption_percent=-20&extra_batteries=2&extra_panels=4&inverter_id=1',
      );
      // Back to zero: gone from the request (and the answer of the default is
      // still kept, so nothing is asked).
      final calls = h.calls.length;
      h.controller.setExtraBatteries(0);
      h.controller.setExtraPanels(0);
      h.controller.setConsumption(0);
      expect(h.state.params.query(1), {'inverter_id': '1'});
      await tester.pump(whatIfDebounce * 2);
      expect(h.calls, hasLength(calls));
    });

    _scenario('the grid failure goes with its duration, both or none', (
      tester,
      h,
    ) async {
      await h.open(tester);
      // Only the hour was chosen: four hours, inside the limits.
      h.controller.setOutageStart(23);
      await tester.pump(whatIfDebounce);
      expect(h.lastQuery, 'inverter_id=1&outage_hours=4&outage_start_hour=23');
      h.calls.last.answer('whatif_default.json');
      await tester.pump();
      h.controller.setOutageHours(30);
      await tester.pump(whatIfDebounce);
      expect(h.lastQuery, 'inverter_id=1&outage_hours=30&outage_start_hour=23');
      h.calls.last.answer('whatif_default.json');
      await tester.pump();
      // "Sem queda": both go.
      h.controller.setOutageStart(null);
      expect(h.state.params.query(1), {'inverter_id': '1'});
    });

    _scenario('a duration without an hour is not a failure', (tester, h) async {
      await h.open(tester);
      h.controller.setOutageHours(5);
      await tester.pump(whatIfDebounce * 2);
      expect(h.calls, hasLength(1));
      expect(h.state.params.isDefault, isTrue);
    });

    _scenario('sky, mode and day: the default is not sent', (tester, h) async {
      await h.open(tester);
      h.controller.chooseSky('sunny');
      h.controller.chooseMode('uti');
      h.controller.chooseBaseDay('2026-11-27');
      await tester.pump(whatIfDebounce);
      expect(
        h.lastQuery,
        'base_day=2026-11-27&inverter_id=1&mode=uti&sky=sunny',
      );
      h.calls.last.answer('whatif_default.json');
      await tester.pump();
      h.controller.chooseSky('forecast');
      h.controller.chooseMode('current');
      h.controller.chooseBaseDay('typical');
      expect(h.state.params.query(1), {'inverter_id': '1'});
    });

    _scenario('the panels already owned: sent only once touched', (
      tester,
      h,
    ) async {
      await h.open(tester);
      h.controller.setPanelsConnected(true);
      await tester.pump(whatIfDebounce);
      expect(h.lastQuery, 'inverter_id=1&panels_connected=1');
      h.calls.last.answer('whatif_default.json');
      await tester.pump();
      h.controller.setPanelsConnected(false);
      await tester.pump(whatIfDebounce);
      expect(h.lastQuery, 'inverter_id=1&panels_connected=0');
    });

    _scenario('the shortcuts turn controls on and off', (tester, h) async {
      await h.open(tester);
      h.controller.togglePreset('outage');
      h.controller.togglePreset('battery');
      h.controller.togglePreset('panels');
      h.controller.togglePreset('less');
      expect(h.state.params.outageStartHour, 18);
      expect(h.state.params.outageHours, 6);
      expect(h.state.params.extraBatteries, 1);
      expect(h.state.params.extraPanels, 4);
      expect(h.state.params.consumptionPercent, -20);
      // "Gastar 20% mais" replaces "menos"; pressing it again turns it off.
      h.controller.togglePreset('more');
      expect(h.state.params.consumptionPercent, 20);
      h.controller.togglePreset('more');
      expect(h.state.params.consumptionPercent, 0);
      h.controller.togglePreset('outage');
      expect(h.state.params.outageStartHour, isNull);
      expect(h.state.params.outageHours, isNull);
      h.controller.reset();
      expect(h.state.params.isDefault, isTrue);
      await tester.pump(whatIfDebounce * 2);
    });

    _scenario('the numbers stay inside the limits of the server', (
      tester,
      h,
    ) async {
      await h.open(tester);
      h.controller.setExtraBatteries(99);
      h.controller.setExtraPanels(-3);
      h.controller.setConsumption(1000);
      h.controller.setOutageStart(40);
      h.controller.setOutageHours(500);
      expect(h.state.params.extraBatteries, 8);
      expect(h.state.params.extraPanels, 0);
      expect(h.state.params.consumptionPercent, 100);
      expect(h.state.params.outageStartHour, 23);
      expect(h.state.params.outageHours, 48);
      await tester.pump(whatIfDebounce);
    });
  });

  group('one request 600 ms after the last change', () {
    _scenario('changes in a row make one', (tester, h) async {
      await h.open(tester);
      h.controller.setExtraBatteries(1);
      await tester.pump(const Duration(milliseconds: 400));
      h.controller.setExtraPanels(4);
      await tester.pump(const Duration(milliseconds: 400));
      h.controller.setConsumption(10);
      await tester.pump(const Duration(milliseconds: 599));
      expect(h.calls, hasLength(1));
      await tester.pump(const Duration(milliseconds: 1));
      expect(h.calls, hasLength(2));
      expect(
        h.lastQuery,
        'consumption_percent=10&extra_batteries=1&extra_panels=4&inverter_id=1',
      );
    });

    _scenario('the answer on screen waits, and is the one of the last choice', (
      tester,
      h,
    ) async {
      await h.open(tester);
      h.controller.setExtraBatteries(1);
      expect(h.state.phase, WhatIfPhase.waiting);
      // The old answer stays while the new one is worked out.
      expect(h.state.answer, isNotNull);
      expect(h.state.showsAnswer, isTrue);
      await tester.pump(whatIfDebounce);
      h.calls.last.answer('whatif_less.json');
      await tester.pump();
      expect(h.state.phase, WhatIfPhase.ready);
      expect(h.state.answer!.single, isFalse);
    });

    _scenario(
      'the first answer of an inverter shows the skeleton, not waiting',
      (tester, h) async {
        h.controller.selectInverter(1);
        await tester.pump();
        h.controller.setExtraBatteries(1);
        expect(h.state.phase, WhatIfPhase.loading);
        expect(h.state.answer, isNull);
        await tester.pump(whatIfDebounce);
      },
    );
  });

  group('what is kept', () {
    _scenario('going back to a choice already made asks for nothing', (
      tester,
      h,
    ) async {
      await h.open(tester);
      h.controller.setExtraBatteries(1);
      await tester.pump(whatIfDebounce);
      h.calls.last.answer('whatif_less.json');
      await tester.pump();
      expect(h.calls, hasLength(2));
      // Back to the default: the answer of the first request, at once.
      h.controller.setExtraBatteries(0);
      expect(h.state.phase, WhatIfPhase.ready);
      expect(h.state.answer!.single, isTrue);
      await tester.pump(whatIfDebounce * 3);
      expect(h.calls, hasLength(2));
      // And forward again.
      h.controller.setExtraBatteries(1);
      expect(h.state.answer!.single, isFalse);
      await tester.pump(whatIfDebounce * 3);
      expect(h.calls, hasLength(2));
    });

    _scenario('five minutes is as long as an answer is kept', (
      tester,
      h,
    ) async {
      await h.open(tester);
      h.controller.setExtraBatteries(1);
      await tester.pump(whatIfDebounce);
      h.calls.last.answer('whatif_less.json');
      await tester.pump();
      await h.pass(tester, const Duration(minutes: 4, seconds: 59));
      h.controller.setExtraBatteries(0);
      await tester.pump(whatIfDebounce);
      expect(h.calls, hasLength(2), reason: 'still kept at 4 min 59 s');
      await h.pass(tester, const Duration(seconds: 2));
      h.controller.setExtraBatteries(1);
      await tester.pump(whatIfDebounce);
      expect(h.calls, hasLength(3), reason: 'gone after 5 min');
      expect(h.lastQuery, 'extra_batteries=1&inverter_id=1');
    });

    _scenario('forty answers at most', (tester, h) async {
      await h.open(tester);
      for (var panels = 1; panels <= 40; panels++) {
        h.controller.setExtraPanels(panels);
        await tester.pump(whatIfDebounce);
        h.calls.last.answer('whatif_default.json');
        await tester.pump();
      }
      // The default answer (the oldest of 41) was dropped to make room.
      expect(h.calls, hasLength(41));
      h.controller.setExtraPanels(0);
      await tester.pump(whatIfDebounce);
      expect(h.calls, hasLength(42), reason: 'the oldest was dropped');
      h.calls.last.answer('whatif_default.json');
      await tester.pump();
      // The newest is still there.
      h.controller.setExtraPanels(40);
      await tester.pump(whatIfDebounce * 2);
      expect(h.calls, hasLength(42));
    });
  });

  group('a request that was overtaken', () {
    _scenario('is cancelled, and its answer is ignored', (tester, h) async {
      await h.open(tester);
      h.controller.setExtraBatteries(1);
      await tester.pump(whatIfDebounce);
      final old = h.calls.last;
      expect(old.cancel.isCancelled, isFalse);
      h.controller.setExtraBatteries(2);
      expect(old.cancel.isCancelled, isTrue);
      await tester.pump(whatIfDebounce);
      final current = h.calls.last;
      expect(h.calls, hasLength(3));
      // The old one answers late, the other way round than it was asked.
      current.answer('whatif_long_outage.json');
      await tester.pump();
      old.answer('whatif_default.json');
      await tester.pump();
      expect(h.state.answer!.windowHours, 48);
      expect(h.state.phase, WhatIfPhase.ready);
    });

    _scenario('a late failure of the old one is ignored too', (
      tester,
      h,
    ) async {
      await h.open(tester);
      h.controller.setExtraBatteries(1);
      await tester.pump(whatIfDebounce);
      final old = h.calls.last;
      h.controller.setExtraBatteries(2);
      await tester.pump(whatIfDebounce);
      old.fail(_http(500));
      await tester.pump();
      expect(h.state.phase, isNot(WhatIfPhase.failed));
      h.calls.last.answer('whatif_less.json');
      await tester.pump();
      expect(h.state.phase, WhatIfPhase.ready);
    });

    _scenario('a change that changes nothing asks nothing more', (
      tester,
      h,
    ) async {
      await h.open(tester);
      h.controller.setExtraBatteries(1);
      await tester.pump(whatIfDebounce);
      expect(h.calls, hasLength(2));
      // The same number again (typed over, say), while the request is out.
      h.controller.setExtraBatteries(1);
      await tester.pump(whatIfDebounce * 2);
      expect(h.calls, hasLength(2));
      expect(h.calls.last.cancel.isCancelled, isFalse);
      h.calls.last.answer('whatif_less.json');
      await tester.pump();
      expect(h.state.answer!.single, isFalse);
    });

    _scenario(
      'going back to what is on its way asks again, the other was dropped',
      (tester, h) async {
        await h.open(tester);
        h.controller.setExtraBatteries(1);
        await tester.pump(whatIfDebounce);
        final first = h.calls.last;
        h.controller.setExtraBatteries(2);
        h.controller.setExtraBatteries(1);
        expect(first.cancel.isCancelled, isTrue);
        await tester.pump(whatIfDebounce);
        expect(h.calls, hasLength(3));
        expect(h.lastQuery, 'extra_batteries=1&inverter_id=1');
      },
    );

    _scenario('the answer of a choice that was changed again is not shown', (
      tester,
      h,
    ) async {
      await h.open(tester);
      h.controller.setExtraBatteries(1);
      await tester.pump(whatIfDebounce);
      final old = h.calls.last;
      // Changed while the request is out, before the next one goes.
      h.controller.setExtraBatteries(2);
      old.answer('whatif_less.json');
      await tester.pump();
      expect(h.state.answer!.single, isTrue, reason: 'the first answer stays');
      await tester.pump(whatIfDebounce);
    });

    _scenario('leaving the tab cancels what is out and sets no timer', (
      tester,
      h,
    ) async {
      await h.open(tester);
      h.controller.setExtraBatteries(1);
      await tester.pump(whatIfDebounce);
      final out = h.calls.last;
      h.controller.setExtraBatteries(2);
      h.container.dispose();
      expect(out.cancel.isCancelled, isTrue);
    });
  });

  group('another inverter', () {
    _scenario('starts over on batteries, panels, mode, day and own panels', (
      tester,
      h,
    ) async {
      await h.open(tester);
      h.controller.setExtraBatteries(2);
      h.controller.setExtraPanels(8);
      h.controller.chooseMode('uti');
      h.controller.chooseBaseDay('2026-11-27');
      h.controller.setPanelsConnected(true);
      h.controller.setConsumption(-20);
      h.controller.setOutageStart(23);
      h.controller.setOutageHours(30);
      h.controller.chooseSky('cloudy');
      await tester.pump(whatIfDebounce);
      h.calls.last.answer('whatif_default.json');
      await tester.pump();
      h.controller.selectInverter(2);
      await tester.pump();
      // At once (it is the first request of this inverter), and with what
      // stays: the grid failure, the consumption and the sky.
      expect(
        h.lastQuery,
        'consumption_percent=-20&inverter_id=2&outage_hours=30&outage_start_hour=23&sky=cloudy',
      );
      expect(h.state.answer, isNull);
      expect(h.state.phase, WhatIfPhase.loading);
    });

    _scenario('drops the request that was out', (tester, h) async {
      await h.open(tester);
      h.controller.setExtraBatteries(1);
      await tester.pump(whatIfDebounce);
      final old = h.calls.last;
      h.controller.selectInverter(2);
      expect(old.cancel.isCancelled, isTrue);
      await tester.pump();
      old.answer('whatif_less.json');
      await tester.pump();
      expect(h.state.answer, isNull);
      h.calls.last.answer('whatif_default.json');
      await tester.pump();
      expect(h.state.inverterId, 2);
      expect(h.state.answer, isNotNull);
    });

    _scenario('the whole plant forgets what was on screen', (tester, h) async {
      await h.open(tester);
      h.controller.selectInverter(null);
      expect(h.state.answer, isNull);
      expect(h.state.phase, WhatIfPhase.idle);
      // What was asked is kept for five minutes: back to the inverter, back
      // to its answer, with nothing asked.
      h.controller.selectInverter(1);
      await tester.pump();
      expect(h.calls, hasLength(1));
      expect(h.state.phase, WhatIfPhase.ready);
      expect(h.state.answer, isNotNull);
    });

    _scenario(
      'limits that do not fit the new inverter bring the numbers back',
      (tester, h) async {
        await h.open(tester);
        h.controller.setExtraPanels(30);
        await tester.pump(whatIfDebounce);
        expect(h.lastQuery, 'extra_panels=30&inverter_id=1');
        // The server says this one takes 10 panels at most.
        final small = fixture('whatif_default.json');
        ((small['options'] as Map)['extra_panels'] as Map)['max'] = 10;
        h.calls.last.done.complete(small);
        await tester.pump();
        expect(h.state.params.extraPanels, 10);
        await tester.pump(whatIfDebounce);
        expect(h.lastQuery, 'extra_panels=10&inverter_id=1');
      },
    );
  });

  group('when it goes wrong', () {
    _scenario('422: the sentence of the server, and no "Tentar de novo"', (
      tester,
      h,
    ) async {
      h.controller.selectInverter(1);
      await tester.pump();
      h.calls.last.fail(
        _http(
          422,
          body: {
            'message': 'The given data was invalid.',
            'errors': {
              'extra_panels': ['O máximo de placas a mais é 40.'],
            },
          },
        ),
      );
      await tester.pump();
      expect(h.state.phase, WhatIfPhase.failed);
      expect(h.state.failure!.kind, WhatIfFailureKind.invalid);
      expect(h.state.failure!.text, 'O máximo de placas a mais é 40.');
      expect(h.state.failure!.canRetry, isFalse);
    });

    _scenario('422 with only a message', (tester, h) async {
      h.controller.selectInverter(1);
      await tester.pump();
      h.calls.last.fail(_http(422, body: {'message': 'Outra frase.'}));
      await tester.pump();
      expect(h.state.failure!.text, 'Outra frase.');
    });

    _scenario('429: waits as long as the server says, and may try again', (
      tester,
      h,
    ) async {
      h.controller.selectInverter(1);
      await tester.pump();
      h.calls.last.fail(_http(429, headers: {'retry-after': '12'}));
      await tester.pump();
      expect(h.state.failure!.kind, WhatIfFailureKind.busy);
      expect(h.state.failure!.title, 'Muitos pedidos em pouco tempo');
      expect(h.state.failure!.text, 'Espere 12 segundos e tente de novo.');
      expect(h.state.failure!.canRetry, isTrue);
    });

    _scenario('429: one second, rounded up, and no header', (tester, h) async {
      h.controller.selectInverter(1);
      await tester.pump();
      h.calls.last.fail(_http(429, headers: {'retry-after': '0.4'}));
      await tester.pump();
      expect(h.state.failure!.text, 'Espere 1 segundo e tente de novo.');
      h.controller.retry();
      await tester.pump();
      h.calls.last.fail(_http(429));
      await tester.pump();
      expect(h.state.failure!.text, 'Espere alguns segundos e tente de novo.');
    });

    _scenario('anything else: "Não foi possível simular agora"', (
      tester,
      h,
    ) async {
      for (final error in [
        _http(500),
        _http(404),
        DioException(
          requestOptions: RequestOptions(path: '/x'),
          type: DioExceptionType.connectionError,
        ),
      ]) {
        h.controller.selectInverter(null);
        h.controller.selectInverter(1);
        await tester.pump();
        h.calls.last.fail(error);
        await tester.pump();
        expect(h.state.phase, WhatIfPhase.failed);
        expect(h.state.failure!.title, 'Não foi possível simular agora');
        expect(h.state.failure!.canRetry, isTrue);
      }
    });

    _scenario('no answer in 45 s is a failure, and the request is dropped', (
      tester,
      h,
    ) async {
      h.controller.selectInverter(1);
      await tester.pump();
      await tester.pump(const Duration(seconds: 44));
      expect(h.state.phase, WhatIfPhase.loading);
      await tester.pump(const Duration(seconds: 1));
      expect(h.state.phase, WhatIfPhase.failed);
      expect(h.state.failure!.title, 'Não foi possível simular agora');
      expect(h.calls.single.cancel.isCancelled, isTrue);
    });

    _scenario('nothing is asked again behind the back of the user', (
      tester,
      h,
    ) async {
      h.controller.selectInverter(1);
      await tester.pump();
      h.calls.last.fail(_http(500));
      await tester.pump();
      await tester.pump(const Duration(minutes: 10));
      expect(h.calls, hasLength(1));
    });

    _scenario('"Tentar de novo" asks again at once, and an answer replaces the '
        'failure', (tester, h) async {
      h.controller.selectInverter(1);
      await tester.pump();
      h.calls.last.fail(_http(500));
      await tester.pump();
      h.controller.retry();
      expect(h.state.phase, WhatIfPhase.loading);
      expect(h.state.failure, isNull);
      await tester.pump();
      expect(h.calls, hasLength(2));
      expect(h.lastQuery, 'inverter_id=1');
      h.calls.last.answer('whatif_default.json');
      await tester.pump();
      expect(h.state.phase, WhatIfPhase.ready);
    });

    _scenario('a change after a failure asks again too', (tester, h) async {
      await h.open(tester);
      h.controller.setExtraBatteries(1);
      await tester.pump(whatIfDebounce);
      h.calls.last.fail(_http(500));
      await tester.pump();
      expect(h.state.phase, WhatIfPhase.failed);
      h.controller.setExtraBatteries(2);
      await tester.pump(whatIfDebounce);
      expect(h.calls, hasLength(3));
      // A failure left no answer for these choices: the skeleton, not "waiting".
      expect(h.state.phase, WhatIfPhase.loading);
    });
  });
}
