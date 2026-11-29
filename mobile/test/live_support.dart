import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moebios_mobile/core/auth/auth_repository.dart';
import 'package:moebios_mobile/core/network/api_client.dart';
import 'package:moebios_mobile/core/providers.dart';
import 'package:moebios_mobile/core/theme/app_theme.dart';
import 'package:moebios_mobile/features/dashboard/battery_cycle_models.dart';
import 'package:moebios_mobile/features/dashboard/dashboard_screen.dart';
import 'package:moebios_mobile/features/live/live_feed.dart';

import 'support.dart';

/// A server for the live parts of the overview: the last hour and the
/// advisories. Each answer can be replaced by an error, and calls are counted.
class FakeLiveApi extends ApiClient {
  FakeLiveApi({this.recent, this.advisoriesData}) : super(AuthRepository());

  /// What `live/recent` answers; null makes the call fail.
  JsonMap? recent;

  /// What `advisories` answers; null makes the call fail.
  JsonMap? advisoriesData;

  int recentCalls = 0;
  int advisoriesCalls = 0;
  final minutesAsked = <int>[];

  DioException _failure(String path) => DioException(
    requestOptions: RequestOptions(path: path),
    type: DioExceptionType.connectionError,
  );

  @override
  Future<JsonMap> liveRecent(int plantId, {int minutes = 60}) async {
    recentCalls++;
    minutesAsked.add(minutes);
    final data = recent;
    if (data == null) {
      throw _failure('/plants/$plantId/live/recent');
    }
    return data;
  }

  @override
  Future<JsonMap> advisories(int plantId) async {
    advisoriesCalls++;
    final data = advisoriesData;
    if (data == null) {
      throw _failure('/plants/$plantId/advisories');
    }
    return data;
  }
}

Future<BatteryCycle> _noCycleRoute() async {
  final options = RequestOptions(path: '/plants/1/reports/battery-cycle');
  throw DioException(
    requestOptions: options,
    type: DioExceptionType.badResponse,
    response: Response<Object?>(requestOptions: options, statusCode: 404),
  );
}

/// The overview with a fixed dashboard answer and a fake live server.
/// [minRefresh] defaults to zero so a test can refresh at will; a test about
/// the throttle passes the real 30 s.
Widget liveScreen(
  Map<String, dynamic> dashboard,
  FakeLiveApi api, {
  int plantId = 1,
  Duration minRefresh = Duration.zero,
  ThemeData? theme,
}) => ProviderScope(
  overrides: [
    selectedPlantProvider.overrideWith(() => FixedPlant(plantId)),
    dashboardProvider(plantId).overrideWith((ref) async => dashboard),
    batteryCycleProvider.overrideWith((ref, query) => _noCycleRoute()),
    apiClientProvider.overrideWithValue(api),
    liveMinRefreshProvider.overrideWithValue(minRefresh),
  ],
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: theme ?? AppTheme.light(),
    home: const Scaffold(body: DashboardScreen()),
  ),
);

/// Renames the inverters of a dashboard fixture, so it speaks of the same
/// "Inversor A" / "Inversor B" the advisories fixtures use.
Map<String, dynamic> renamedInverters(Map<String, dynamic> dashboard) {
  const names = ['Inversor A', 'Inversor B'];
  final inverters = (dashboard['inverters'] as List)
      .cast<Map<String, dynamic>>();
  for (var i = 0; i < inverters.length; i++) {
    inverters[i]['name'] = names[i];
    inverters[i]['nickname'] = names[i];
    inverters[i]['plant_name'] = 'Planta Exemplo';
  }
  return dashboard;
}
