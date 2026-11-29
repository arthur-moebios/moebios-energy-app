import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The clock of the device. Tests put their own in its place, so the age of a
/// reading and the refresh rhythm can be driven without waiting.
final deviceClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

/// Looks at the clock once a second and rebuilds [builder] only when what
/// [select] reads from it changed: a line of text that counts seconds, or a
/// flag that flips when a reading gets old. The screen around it is not
/// rebuilt by the clock.
///
/// The second is not counted while the widget is off screen (a tab that is
/// not showing).
class ClockBuilder<T> extends ConsumerStatefulWidget {
  const ClockBuilder({required this.select, required this.builder, super.key});

  /// What the widget shows, worked out from the time of the device.
  final T Function(DateTime now) select;

  final Widget Function(BuildContext context, T value) builder;

  @override
  ConsumerState<ClockBuilder<T>> createState() => _ClockBuilderState<T>();
}

class _ClockBuilderState<T> extends ConsumerState<ClockBuilder<T>> {
  Timer? _timer;
  late T _shown;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (TickerMode.valuesOf(context).enabled) {
      _timer ??= Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    } else {
      _timer?.cancel();
      _timer = null;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _tick() {
    if (!mounted) {
      return;
    }
    final next = widget.select(ref.read(deviceClockProvider)());
    if (next != _shown) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    _shown = widget.select(ref.watch(deviceClockProvider)());
    return widget.builder(context, _shown);
  }
}
