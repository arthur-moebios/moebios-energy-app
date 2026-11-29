import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:moebios_mobile/features/reports/battery/battery_view_models.dart';
import 'package:moebios_mobile/features/reports/battery/battery_view_provider.dart';
import 'package:moebios_mobile/features/reports/day/day_timeline_models.dart';
import 'package:moebios_mobile/features/reports/day/day_timeline_provider.dart';
import 'package:moebios_mobile/features/reports/simulations/whatif_controller.dart';

import 'support.dart';

/// Relatórios opens on "Meu dia", which asks the server for the day. Tests of
/// the other views answer that call with an empty day, so nothing waits on the
/// network and the page has no words of its own to get in their way.
List<Override> dayTimelineStandIn({WhatIfFetcher? whatIf}) => [
  dayTimelineProvider.overrideWith(
    (ref, query) async => const DayTimelineResult.empty(message: 'Sem dia.'),
  ),
  ...whatIfStandIn(whatIf),
];

/// Simulações has "Simular um dia", which asks the server on its own when the
/// tab opens. Tests of the rest of the tab answer that call with the short
/// "inversor sem bateria" message, so no control of the card gets in their way.
List<Override> whatIfStandIn([WhatIfFetcher? fetcher]) => [
  whatIfFetcherProvider.overrideWithValue(
    fetcher ??
        (plantId, query, cancel) async => fixture('whatif_no_battery.json'),
  ),
];

/// The same for the charts of the Bateria tab: a plant with no battery is a
/// short answer that leaves the cycle below it to the test.
List<Override> batteryViewStandIn() => [
  batteryViewProvider.overrideWith(
    (ref, query) async =>
        BatteryViewData.fromJson(fixture('battery_view_on_grid.json')),
  ),
];
