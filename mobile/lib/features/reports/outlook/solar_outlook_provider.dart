import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import 'solar_outlook_models.dart';

/// Sun forecast of the plant and what it means for each inverter. The server
/// always answers 200 here: missing location or an unreachable weather
/// service come as a `status`, not as an error.
final solarOutlookProvider = FutureProvider.autoDispose
    .family<SolarOutlook, int>(
      (ref, plantId) async => SolarOutlook.fromJson(
        await ref.watch(apiClientProvider).solarOutlook(plantId),
      ),
    );
