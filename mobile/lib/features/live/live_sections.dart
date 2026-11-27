import 'package:flutter/material.dart';

import 'live_chart.dart';
import 'live_feed.dart';
import 'live_situation.dart';

/// The "Ao vivo" sentence of one inverter card of the overview. It comes from
/// the reading of that inverter alone; the server's own start of an outage is
/// used for "sem rede desde ...".
class LiveSituationSection extends StatelessWidget {
  const LiveSituationSection({
    required this.inverter,
    required this.bundle,
    this.serverTime,
    super.key,
  });

  final Map<String, dynamic> inverter;
  final LiveBundle bundle;
  final double? serverTime;

  @override
  Widget build(BuildContext context) => LiveSituationBlock(
    situation: LiveSituation.fromInverter(
      inverter,
      serverTime: serverTime,
      noGridSince: bundle.noGridSince(inverter['id']),
    ),
  );
}

/// "Última hora" of one inverter card. Nothing is shown until the first
/// answer arrives, or when the server has no series for the inverter; an
/// answer that later fails keeps the last chart.
class LiveChartSection extends StatelessWidget {
  const LiveChartSection({
    required this.inverter,
    required this.bundle,
    this.serverTime,
    super.key,
  });

  final Map<String, dynamic> inverter;
  final LiveBundle bundle;
  final double? serverTime;

  @override
  Widget build(BuildContext context) {
    final recent = bundle.recent;
    final series = recent?.forInverter(inverter['id']);
    final live =
        LiveSituation.fromInverter(inverter, serverTime: serverTime).status ==
        LiveStatus.live;
    return AnimatedSize(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 220),
      alignment: Alignment.topCenter,
      child: recent == null || series == null
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: const EdgeInsets.only(top: 16),
              child: LastHourChart(
                key: ValueKey('last-hour-${series.inverterId}'),
                series: series,
                serverTime: recent.serverTime,
                minutes: recent.minutes,
                bucketSeconds: recent.bucketSeconds,
                live: live,
              ),
            ),
    );
  }
}
