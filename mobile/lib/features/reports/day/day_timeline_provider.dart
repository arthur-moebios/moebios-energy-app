import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers.dart';
import '../../../shared/formatters.dart';
import 'day_timeline_models.dart';

/// Plant and day (yyyy-MM-dd, null for today).
typedef DayQuery = (int plantId, String? date);

/// The day of every inverter with a battery. A 404/422 (no battery registered,
/// no readings that day, date in the future) is not an error for the user: the
/// server's own sentence is kept to be shown, with the neighbouring days.
final dayTimelineProvider = FutureProvider.autoDispose
    .family<DayTimelineResult, DayQuery>((ref, query) async {
      try {
        final json = await ref
            .watch(apiClientProvider)
            .dayTimeline(query.$1, date: query.$2);
        return DayTimelineResult.data(DayTimeline.fromJson(json));
      } on DioException catch (error) {
        final status = error.response?.statusCode;
        if (status != 404 && status != 422) {
          rethrow;
        }
        final body = asJsonMap(error.response?.data);
        final message = body['message']?.toString().trim();
        return DayTimelineResult.empty(
          message: message == null || message.isEmpty
              ? 'Não há leituras neste dia.'
              : message,
          previousDate: body['previous_date']?.toString(),
          nextDate: body['next_date']?.toString(),
        );
      }
    });
