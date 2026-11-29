import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../shared/clock_builder.dart';

/// The inverter reports every 5 seconds: the overview asks as often while it
/// is on screen. (The web does the same.)
const liveRefreshInterval = Duration(seconds: 5);

/// The slowest it gets when the server does not answer or says "too many
/// requests".
const liveRefreshSlowest = Duration(seconds: 60);

/// What one round of the refresh came to.
enum PollResult {
  /// The answer arrived: back to the normal rhythm.
  ok,

  /// An error or a 429: wait twice as long, up to [liveRefreshSlowest].
  failed,

  /// There was nothing to ask (an answer is already on the way): the rhythm
  /// stays as it was.
  skipped,
}

/// Asks again and again while it is switched on, one request at a time.
///
/// The next round is only set up when the previous one is over, so a slow
/// answer never has another one on top of it. After a failure the wait
/// doubles (5, 10, 20, 40, 60 s) and goes back to [interval] with the first
/// success.
class LiveRefresher {
  LiveRefresher({
    required this.poll,
    DateTime Function()? now,
    this.interval = liveRefreshInterval,
    this.slowest = liveRefreshSlowest,
  }) : _now = now ?? DateTime.now,
       _wait = interval;

  /// One round: ask the server and say how it went.
  final Future<PollResult> Function() poll;

  final Duration interval;
  final Duration slowest;
  final DateTime Function() _now;

  Duration _wait;
  Timer? _timer;
  bool _running = false;
  bool _inFlight = false;
  bool _disposed = false;
  DateTime? _lastStart;

  /// How long until the next round, as things stand.
  Duration get wait => _wait;

  bool get running => _running;

  /// A request is on its way.
  bool get inFlight => _inFlight;

  /// Switches on. The first round comes [wait] from now, or, with [pollNow]
  /// (back from the background), as soon as the last round is older than
  /// that.
  void start({bool pollNow = false}) {
    if (_disposed || _running) {
      return;
    }
    _running = true;
    if (_inFlight) {
      // Its answer sets up the next round.
      return;
    }
    var delay = _wait;
    final last = _lastStart;
    if (pollNow) {
      delay = last == null ? Duration.zero : _wait - _now().difference(last);
      if (delay < Duration.zero) {
        delay = Duration.zero;
      }
    }
    _schedule(delay);
  }

  /// Switches off. A request already on its way finishes; nothing follows.
  void stop() {
    _running = false;
    _timer?.cancel();
    _timer = null;
  }

  void dispose() {
    _disposed = true;
    stop();
  }

  void _schedule(Duration delay) {
    _timer?.cancel();
    _timer = Timer(delay, _round);
  }

  Future<void> _round() async {
    _timer = null;
    if (_disposed || !_running || _inFlight) {
      return;
    }
    _inFlight = true;
    _lastStart = _now();
    PollResult result;
    try {
      result = await poll();
    } catch (_) {
      result = PollResult.failed;
    }
    _inFlight = false;
    if (_disposed) {
      return;
    }
    switch (result) {
      case PollResult.ok:
        _wait = interval;
      case PollResult.failed:
        final doubled = _wait * 2;
        _wait = doubled > slowest ? slowest : doubled;
      case PollResult.skipped:
        break;
    }
    if (_running) {
      _schedule(_wait);
    }
  }
}

/// Keeps the overview ("Início") fresh every 5 seconds while it is on screen
/// and the app is in front. On any other tab, and in the background, nothing
/// is asked.
class LiveRefreshScope extends ConsumerStatefulWidget {
  const LiveRefreshScope({
    required this.active,
    required this.child,
    super.key,
  });

  /// The overview is the tab on screen.
  final bool active;

  final Widget child;

  @override
  ConsumerState<LiveRefreshScope> createState() => _LiveRefreshScopeState();
}

class _LiveRefreshScopeState extends ConsumerState<LiveRefreshScope>
    with WidgetsBindingObserver {
  late final LiveRefresher _refresher;
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    _refresher = LiveRefresher(poll: _poll, now: ref.read(deviceClockProvider));
    WidgetsBinding.instance.addObserver(this);
    _sync();
  }

  @override
  void didUpdateWidget(LiveRefreshScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) {
      _sync();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _refresher.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (foreground == _foreground) {
      return;
    }
    _foreground = foreground;
    _sync(backFromBackground: foreground);
  }

  void _sync({bool backFromBackground = false}) {
    if (widget.active && _foreground) {
      _refresher.start(pollNow: backFromBackground);
    } else {
      _refresher.stop();
    }
  }

  Future<PollResult> _poll() async {
    final plantId = ref.read(selectedPlantProvider);
    if (!mounted || plantId == null) {
      return PollResult.skipped;
    }
    final overview = dashboardProvider(plantId);
    // A pull to refresh or the button is already asking.
    if (ref.read(overview).isLoading) {
      return PollResult.skipped;
    }
    try {
      ref.invalidate(overview);
      await ref.read(overview.future);
      return PollResult.ok;
    } catch (_) {
      return PollResult.failed;
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
