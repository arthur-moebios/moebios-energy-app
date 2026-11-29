import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../../core/providers.dart';
import '../../shared/formatters.dart';
import '../advisor/advisor_models.dart';
import 'live_models.dart';

/// Least time between two rounds of "Última hora" + "Avisos do momento".
/// The overview refreshes every 5 s; the last hour (30 s buckets) and the
/// advisories do not need that, so they follow it no faster than this: two
/// requests every 30 s, as before the overview went to 5 s.
final liveMinRefreshProvider = Provider<Duration>(
  (ref) => const Duration(seconds: 30),
);

/// What the live parts of the overview show. A failed call keeps the last
/// good answer, so the screen never blinks or loses a block.
class LiveBundle {
  const LiveBundle({this.recent, this.advisories});

  /// The last hour of every inverter; null until one call succeeded.
  final LiveRecent? recent;

  /// The advisories of the moment; null until one call succeeded.
  final Advisories? advisories;

  /// When the grid of [inverterId] went away (epoch seconds): the server's
  /// own start of the outage, else the change seen in the last hour.
  double? noGridSince(Object? inverterId) {
    final advisory = advisories?.forInverter(inverterId);
    if (advisory != null &&
        advisory.grid == 'absent' &&
        advisory.gridSince != null) {
      return advisory.gridSince;
    }
    return recent?.forInverter(inverterId)?.noGridSince;
  }
}

final liveFeedProvider = NotifierProvider.autoDispose
    .family<LiveFeed, LiveBundle, int>(LiveFeed.new);

/// Loads the last hour and the advisories of a plant, together with the
/// overview: once on opening and whenever the overview itself refreshes
/// (every 5 s, pull to refresh, button), at most every
/// [liveMinRefreshProvider]. The two calls are independent: one failing never
/// takes the other down.
class LiveFeed extends Notifier<LiveBundle> {
  LiveFeed(this.plantId);

  final int plantId;
  DateTime? _lastStart;
  bool _busy = false;

  @override
  LiveBundle build() {
    ref.listen<AsyncValue<JsonMap>>(dashboardProvider(plantId), (
      previous,
      next,
    ) {
      // An answer that arrived; a failed round (the old data stays on screen)
      // is no reason to ask more.
      if (next is AsyncData<JsonMap>) {
        unawaited(refresh());
      }
    });
    unawaited(Future<void>.microtask(refresh));
    return const LiveBundle();
  }

  Future<void> refresh() async {
    if (!ref.mounted || _busy) {
      return;
    }
    // A plant with no inverter and nothing that generates has no last hour and
    // no advisories: do not ask. One that only generates (a grid-tied inverter
    // without battery) has no last hour either, but its advisories carry the
    // alert "sem leitura": ask only for those.
    final dashboard = ref.read(dashboardProvider(plantId)).value;
    final withInverters =
        dashboard == null || asJsonMaps(dashboard['inverters']).isNotEmpty;
    final generates =
        dashboard != null &&
        asJsonMaps(dashboard['generation_devices']).isNotEmpty;
    if (!withInverters && !generates) {
      return;
    }
    final now = DateTime.now();
    final last = _lastStart;
    if (last != null &&
        now.difference(last) < ref.read(liveMinRefreshProvider)) {
      return;
    }
    _busy = true;
    _lastStart = now;
    final api = ref.read(apiClientProvider);
    try {
      await Future.wait([
        if (withInverters) _loadRecent(api),
        _loadAdvisories(api),
      ]);
    } finally {
      _busy = false;
    }
  }

  Future<void> _loadRecent(ApiClient api) async {
    try {
      final data = LiveRecent.fromJson(await api.liveRecent(plantId));
      if (ref.mounted) {
        state = LiveBundle(recent: data, advisories: state.advisories);
      }
    } catch (_) {
      // Keep what is on screen; the next round tries again.
    }
  }

  Future<void> _loadAdvisories(ApiClient api) async {
    try {
      final data = Advisories.fromJson(await api.advisories(plantId));
      if (data.status == 'unavailable') {
        return;
      }
      if (ref.mounted) {
        state = LiveBundle(recent: state.recent, advisories: data);
      }
    } catch (_) {
      // Same: the last advisories stay.
    }
  }
}
