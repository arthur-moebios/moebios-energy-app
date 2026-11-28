import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import 'battery_view_models.dart';

/// Plant, solar window (start and end hour) and, when the user walked to
/// another night, its date (yyyy-MM-dd).
typedef BatteryViewQuery = (
  int plantId,
  int dayStartHour,
  int dayEndHour,
  String? nightDate,
);

/// The "Bateria" tab of every inverter with a battery. The server always
/// answers 200 here; a plant without battery or a failure to build the screen
/// come as a `status`.
final batteryViewProvider = FutureProvider.autoDispose
    .family<BatteryViewData, BatteryViewQuery>(
      (ref, query) async => BatteryViewData.fromJson(
        await ref
            .watch(apiClientProvider)
            .batteryView(
              query.$1,
              dayStartHour: query.$2,
              dayEndHour: query.$3,
              nightDate: query.$4,
            ),
      ),
    );
