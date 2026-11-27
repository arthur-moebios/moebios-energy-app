import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:moebios_mobile/features/reports/day/day_timeline_models.dart';
import 'package:moebios_mobile/features/reports/day/day_timeline_provider.dart';

/// Relatórios opens on "Meu dia", which asks the server for the day. Tests of
/// the other views answer that call with an empty day, so nothing waits on the
/// network and the page has no words of its own to get in their way.
List<Override> dayTimelineStandIn() => [
  dayTimelineProvider.overrideWith(
    (ref, query) async => const DayTimelineResult.empty(message: 'Sem dia.'),
  ),
];
