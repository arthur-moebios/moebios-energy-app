import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/providers.dart';
import '../../../shared/clock_builder.dart';
import '../../../shared/formatters.dart';
import 'whatif_models.dart';

/// Asks the server for one simulated day. Tests put their own in its place.
typedef WhatIfFetcher = Future<JsonMap> Function(
  int plantId,
  Map<String, String> query,
  CancelToken cancel,
);

final whatIfFetcherProvider = Provider<WhatIfFetcher>((ref) {
  final api = ref.watch(apiClientProvider);
  return (plantId, query, cancel) =>
      api.whatIf(plantId, params: query, cancelToken: cancel);
});

/// The "Simular um dia" of a plant: what was chosen, the answer on screen and
/// what is going on. It lives as long as Relatórios shows the Simulações tab.
///
/// No request goes out behind the user's back (there is no automatic retry):
/// one goes out 600 ms after the last change, an answer is kept for five
/// minutes by what was chosen (at most 40), a request that was overtaken is
/// cancelled and its answer ignored, and a failure waits for "Tentar de novo".
final whatIfProvider = NotifierProvider.autoDispose
    .family<WhatIfController, WhatIfState, int>(WhatIfController.new);

enum WhatIfPhase {
  /// No inverter chosen yet (or the whole plant).
  idle,

  /// First answer of this inverter: the skeleton.
  loading,

  /// An answer is on screen and a new one is being worked out.
  waiting,

  /// The answer on screen is the one of what was chosen.
  ready,
  failed,
}

enum WhatIfFailureKind {
  /// 422: the server did not accept the choice; its own sentence, no retry.
  invalid,

  /// 429: too many requests; wait and ask again.
  busy,

  /// Anything else.
  error,
}

class WhatIfFailure {
  const WhatIfFailure({
    required this.kind,
    required this.title,
    required this.text,
  });

  final WhatIfFailureKind kind;
  final String title;
  final String text;

  /// "Tentar de novo" is offered unless the choice itself is the problem.
  bool get canRetry => kind != WhatIfFailureKind.invalid;
}

const _keep = Object();

class WhatIfState {
  const WhatIfState({
    this.inverterId,
    this.params = const WhatIfParams(),
    this.phase = WhatIfPhase.idle,
    this.answer,
    this.answerInverterId,
    this.options,
    this.failure,
  });

  /// Null while none is chosen (the whole plant).
  final int? inverterId;
  final WhatIfParams params;
  final WhatIfPhase phase;

  /// The last answer that arrived, of [answerInverterId].
  final WhatIfAnswer? answer;
  final int? answerInverterId;

  /// The limits of the chosen inverter, once any answer told them.
  final WhatIfOptions? options;
  final WhatIfFailure? failure;

  /// An answer of the chosen inverter is on screen.
  bool get showsAnswer =>
      answer != null &&
      answerInverterId == inverterId &&
      (phase == WhatIfPhase.ready || phase == WhatIfPhase.waiting);

  WhatIfState copyWith({
    Object? inverterId = _keep,
    WhatIfParams? params,
    WhatIfPhase? phase,
    Object? answer = _keep,
    Object? answerInverterId = _keep,
    Object? options = _keep,
    Object? failure = _keep,
  }) => WhatIfState(
    inverterId: identical(inverterId, _keep)
        ? this.inverterId
        : inverterId as int?,
    params: params ?? this.params,
    phase: phase ?? this.phase,
    answer: identical(answer, _keep) ? this.answer : answer as WhatIfAnswer?,
    answerInverterId: identical(answerInverterId, _keep)
        ? this.answerInverterId
        : answerInverterId as int?,
    options: identical(options, _keep)
        ? this.options
        : options as WhatIfOptions?,
    failure: identical(failure, _keep)
        ? this.failure
        : failure as WhatIfFailure?,
  );
}

class _Hit {
  const _Hit(this.answer, this.at);

  final WhatIfAnswer answer;
  final DateTime at;
}

class WhatIfController extends Notifier<WhatIfState> {
  WhatIfController(this.plantId);

  final int plantId;

  final Map<String, _Hit> _cache = {};
  final Map<int, WhatIfOptions> _options = {};
  Timer? _timer;
  Timer? _deadline;
  CancelToken? _cancel;
  int _seq = 0;

  /// Counts the times a request was scheduled: what was scheduled before the
  /// last time is dropped.
  int _ticket = 0;
  String _loadingKey = '';

  @override
  WhatIfState build() {
    ref.onDispose(() {
      _ticket++;
      _timer?.cancel();
      _timer = null;
      _deadline?.cancel();
      _deadline = null;
      _cancel?.cancel('disposed');
      _cancel = null;
    });
    return const WhatIfState();
  }

  // ---------------------------------------------------------------- inverter

  /// The inverter the tab is on (null: the whole plant, which has no
  /// simulation). Another inverter has other batteries, panels, mode and days,
  /// so those go back to the default; the grid failure, the consumption and
  /// the sky stay.
  void selectInverter(int? inverterId) {
    if (inverterId == state.inverterId) {
      return;
    }
    _timer?.cancel();
    _ticket++;
    _abort();
    state = WhatIfState(
      inverterId: inverterId,
      params: state.params.forAnotherInverter(),
      options: inverterId == null ? null : _options[inverterId],
    );
    if (inverterId != null) {
      _schedule(immediate: true);
    }
  }

  // ------------------------------------------------------------- the choices

  void _change(WhatIfParams params) {
    if (params == state.params) {
      return;
    }
    state = state.copyWith(params: params);
    if (state.inverterId != null) {
      _schedule();
    }
  }

  void togglePreset(String id) {
    final preset = whatIfPresets.where((p) => p.id == id).firstOrNull;
    if (preset != null) {
      _change(preset.toggle(state.params));
    }
  }

  /// "Voltar ao padrão".
  void reset() => _change(const WhatIfParams());

  /// One step up or down in a field of the controls, inside the limits.
  void setExtraBatteries(int value) {
    final limit = state.options?.extraBatteries;
    _change(
      state.params.copyWith(
        extraBatteries: limit == null ? value : limit.clamp(value),
      ),
    );
  }

  void setExtraPanels(int value) {
    final limit = state.options?.extraPanels;
    _change(
      state.params.copyWith(
        extraPanels: limit == null ? value : limit.clamp(value),
      ),
    );
  }

  void setConsumption(int value) {
    final limit = state.options?.consumption;
    _change(
      state.params.copyWith(
        consumptionPercent: limit == null ? value : limit.clamp(value),
      ),
    );
  }

  /// The hour the grid goes away, null for "Sem queda" (which also forgets
  /// how long it stays away). Choosing an hour without a duration gives it four
  /// hours, inside the limits.
  void setOutageStart(int? hour) {
    final o = state.options;
    if (hour == null) {
      _change(state.params.copyWith(outageStartHour: null, outageHours: null));
      return;
    }
    final start = o == null ? hour : o.outageStart.clamp(hour);
    final hours =
        state.params.outageHours ??
        (o == null
            ? whatIfDefaultOutageHours
            : o.outageHours.clamp(whatIfDefaultOutageHours));
    _change(state.params.copyWith(outageStartHour: start, outageHours: hours));
  }

  void setOutageHours(int value) {
    if (state.params.outageStartHour == null) {
      return;
    }
    final limit = state.options?.outageHours;
    _change(
      state.params.copyWith(
        outageHours: limit == null ? value : limit.clamp(value),
      ),
    );
  }

  /// A sky that is the server's default is not asked for (null).
  void chooseSky(String value) => _change(
    state.params.copyWith(
      sky: value == state.options?.skyDefault ? null : value,
    ),
  );

  /// "Como está hoje" is null.
  void chooseMode(String? code) =>
      _change(state.params.copyWith(mode: code == 'current' ? null : code));

  /// "Dia típico" is null.
  void chooseBaseDay(String value) => _change(
    state.params.copyWith(baseDay: value == 'typical' ? null : value),
  );

  void setPanelsConnected(bool value) =>
      _change(state.params.copyWith(panelsConnected: value));

  /// "Tentar de novo": asks again, whatever was kept for these choices.
  void retry() {
    if (state.inverterId == null) {
      return;
    }
    _cache.remove(_key());
    _schedule(immediate: true);
  }

  // ---------------------------------------------------------------- requests

  String _key() => state.params.key(state.inverterId ?? 0);

  void _abort() {
    _deadline?.cancel();
    _deadline = null;
    if (_cancel != null) {
      _seq++;
      _cancel!.cancel('overtaken');
      _cancel = null;
    }
    _loadingKey = '';
  }

  void _remember(String key, WhatIfAnswer answer) {
    _cache[key] = _Hit(answer, ref.read(deviceClockProvider)());
    while (_cache.length > whatIfCacheMax) {
      _cache.remove(_cache.keys.first);
    }
  }

  /// A change: what was asked before is dropped, the answer already kept shows
  /// at once, and otherwise the request goes out after the pause.
  void _schedule({bool immediate = false}) {
    _timer?.cancel();
    final key = _key();
    final hit = _cache[key];
    final now = ref.read(deviceClockProvider)();
    if (hit != null && now.difference(hit.at) < whatIfCacheTtl) {
      _abort();
      _show(hit.answer);
      return;
    }
    if (_loadingKey == key && _cancel != null) {
      return;
    }
    if (_cancel != null && _loadingKey != key) {
      _abort();
    }
    final waiting =
        state.showsAnswer &&
        state.answer!.isOk &&
        state.answerInverterId == state.inverterId;
    state = state.copyWith(
      phase: waiting ? WhatIfPhase.waiting : WhatIfPhase.loading,
      failure: null,
    );
    final ticket = ++_ticket;
    if (immediate) {
      scheduleMicrotask(() {
        if (ticket == _ticket) {
          unawaited(_run(key));
        }
      });
    } else {
      _timer = Timer(whatIfDebounce, () {
        _timer = null;
        if (ticket == _ticket) {
          unawaited(_run(key));
        }
      });
    }
  }

  Future<void> _run(String key) async {
    if (!ref.mounted || _key() != key) {
      return;
    }
    final cancel = CancelToken();
    final seq = ++_seq;
    _cancel = cancel;
    _loadingKey = key;
    final query = state.params.query(state.inverterId!);
    // 45 seconds at most: then the request is dropped and it is a failure.
    final timedOut = Completer<JsonMap>();
    _deadline?.cancel();
    _deadline = Timer(whatIfTimeout, () {
      cancel.cancel('timeout');
      if (!timedOut.isCompleted) {
        timedOut.completeError(TimeoutException('what-if', whatIfTimeout));
      }
    });
    try {
      final json = await Future.any([
        ref.read(whatIfFetcherProvider)(plantId, query, cancel),
        timedOut.future,
      ]);
      if (!ref.mounted || seq != _seq) {
        return;
      }
      _deadline?.cancel();
      _deadline = null;
      _cancel = null;
      _loadingKey = '';
      final answer = WhatIfAnswer.fromJson(json);
      // Not an answer of the server (the page of a Wi-Fi portal, an empty body,
      // a status nobody knows): a failure to try again, and nothing is kept.
      if (!answer.isKnown) {
        throw FormatException('what-if answer with status "${answer.status}"');
      }
      _remember(key, answer);
      if (_key() == key) {
        _show(answer);
      }
    } on Object catch (error) {
      if (!ref.mounted || seq != _seq) {
        return;
      }
      _deadline?.cancel();
      _deadline = null;
      _cancel = null;
      _loadingKey = '';
      state = state.copyWith(
        phase: WhatIfPhase.failed,
        failure: _failureOf(error),
      );
    }
  }

  /// The answer of what was chosen arrived. What no longer fits the limits of
  /// the inverter (another day, another inverter) goes back inside them, which
  /// is another question for the server.
  void _show(WhatIfAnswer answer) {
    final id = state.inverterId;
    if (id == null) {
      return;
    }
    final options = answer.options;
    if (options != null) {
      _options[id] = options;
      final clamped = state.params.clampedTo(options);
      if (clamped != null) {
        state = state.copyWith(params: clamped, options: options);
        _schedule();
        return;
      }
    }
    state = state.copyWith(
      phase: WhatIfPhase.ready,
      answer: answer,
      answerInverterId: id,
      options: _options[id],
      failure: null,
    );
  }

  WhatIfFailure _failureOf(Object error) {
    if (error is DioException) {
      final status = error.response?.statusCode;
      if (status == 422) {
        final body = asJsonMap(error.response?.data);
        final errors = body['errors'];
        String? first;
        if (errors is Map) {
          for (final value in errors.values) {
            final items = value is List ? value : [value];
            if (items.isNotEmpty && '${items.first}'.trim().isNotEmpty) {
              first = '${items.first}';
              break;
            }
          }
        }
        final message = '${body['message'] ?? ''}'.trim();
        return WhatIfFailure(
          kind: WhatIfFailureKind.invalid,
          title: 'Esta mudança não é possível',
          text:
              first ??
              (message.isEmpty
                  ? 'Ajuste os valores e tente de novo.'
                  : message),
        );
      }
      if (status == 429) {
        final header = error.response?.headers.value('retry-after') ?? '';
        final wait = double.tryParse(header.trim())?.ceil();
        return WhatIfFailure(
          kind: WhatIfFailureKind.busy,
          title: 'Muitos pedidos em pouco tempo',
          text: wait != null && wait > 0
              ? 'Espere $wait ${wait == 1 ? 'segundo' : 'segundos'} e tente de novo.'
              : 'Espere alguns segundos e tente de novo.',
        );
      }
    }
    return const WhatIfFailure(
      kind: WhatIfFailureKind.error,
      title: 'Não foi possível simular agora',
      text: 'A conexão falhou ou o servidor demorou a responder. Nada foi alterado.',
    );
  }
}
