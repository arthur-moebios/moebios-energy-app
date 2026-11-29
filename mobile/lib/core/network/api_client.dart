import 'package:dio/dio.dart';

import '../auth/auth_repository.dart';
import '../config/app_config.dart';
import 'report_query.dart';

typedef JsonMap = Map<String, dynamic>;

class ApiClient {
  /// [dio] is for tests, which hand in one with a fake adapter.
  ApiClient(AuthRepository authRepository, {Dio? dio})
    : _authRepository = authRepository,
      _dio =
          dio ??
          Dio(
            BaseOptions(
              baseUrl: AppConfig.apiBaseUrl,
              connectTimeout: const Duration(seconds: 15),
              receiveTimeout: const Duration(seconds: 20),
              headers: const {'Accept': 'application/json'},
            ),
          ) {
    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          try {
            final token = await _authRepository.validAccessToken();
            if (token != null) {
              options.headers['Authorization'] = 'Bearer $token';
            }
            handler.next(options);
          } catch (error) {
            handler.reject(DioException(requestOptions: options, error: error));
          }
        },
        onError: (error, handler) async {
          if (error.response?.statusCode == 401) {
            await _authRepository.clearSession();
          }
          handler.next(error);
        },
      ),
    );
  }

  /// The energy report and the modes work out averages of up to 12 months: on
  /// a cold cache that takes several seconds, more than the 20 the other
  /// requests are given.
  static const longReceiveTimeout = Duration(seconds: 45);

  final AuthRepository _authRepository;
  final Dio _dio;

  Future<JsonMap> me() => _get('/me');

  Future<JsonMap> plants() => _get('/plants');

  Future<JsonMap> updatePlantLocation(
    int plantId, {
    required double latitude,
    required double longitude,
  }) => _patch('/plants/$plantId/location', {
    'latitude': latitude,
    'longitude': longitude,
  });

  Future<JsonMap> dashboard(int plantId) => _get('/plants/$plantId/dashboard');

  Future<JsonMap> selectedDashboard({int? plantId}) =>
      _get('/dashboard', queryParameters: {'plant_id': plantId});

  Future<JsonMap> history(int plantId, int inverterId, String period) => _get(
    '/plants/$plantId/inverters/$inverterId/history',
    queryParameters: {'period': period},
  );

  /// Stats of one 16h→16h battery cycle (Brasília time). Without [date] the
  /// server answers with the last complete cycle.
  Future<JsonMap> batteryCycle(int plantId, {String? date}) => _get(
    '/plants/$plantId/reports/battery-cycle',
    queryParameters: {'date': ?date},
  );

  /// Last [minutes] of each inverter in 30 s buckets (load, sun, battery and
  /// grid), for the live "Última hora" chart.
  Future<JsonMap> liveRecent(int plantId, {int minutes = 60}) => _get(
    '/plants/$plantId/live/recent',
    queryParameters: {'minutes': minutes},
  );

  /// Plain-language advisories of the moment (grid down, reduce consumption,
  /// generator, weak sun tomorrow), per inverter.
  Future<JsonMap> advisories(int plantId) =>
      _get('/plants/$plantId/advisories');

  /// Grid outages of the last [days] days, per inverter.
  Future<JsonMap> gridOutages(int plantId, {int days = 30}) => _get(
    '/plants/$plantId/reports/grid-outages',
    queryParameters: {'days': days},
  );

  /// "Meu dia": the 24 hours of one local day per inverter (where the energy
  /// came from, consumption curve, grid and sun). Without [date], today.
  Future<JsonMap> dayTimeline(int plantId, {String? date, int? inverterId}) =>
      _get(
        '/plants/$plantId/reports/day-timeline',
        queryParameters: {'date': ?date, 'inverter_id': ?inverterId},
      );

  /// Sun forecast for the next days and what it means for each inverter.
  Future<JsonMap> solarOutlook(int plantId) =>
      _get('/plants/$plantId/reports/solar-outlook');

  /// Battery tab in charts: gauge, projection if the grid fails now, recent
  /// charge curve and outages, per inverter.
  ///
  /// [dayStartHour] and [dayEndHour] are the solar window the night block
  /// starts from (server default 10h–16h); [nightDate] (yyyy-MM-dd) asks for
  /// another night than the last one.
  Future<JsonMap> batteryView(
    int plantId, {
    int? dayStartHour,
    int? dayEndHour,
    String? nightDate,
  }) => _get(
    '/plants/$plantId/reports/battery-view',
    queryParameters: {
      'day_start_hour': ?dayStartHour,
      'day_end_hour': ?dayEndHour,
      'night_date': ?nightDate,
    },
  );

  /// "E se…": simulates a scenario (more panels, more batteries, another mode,
  /// an outage) against the way the system runs today. [params] are the query
  /// parameters of the endpoint; null values are left out.
  ///
  /// [cancelToken] drops a request the screen no longer wants (the answer of a
  /// choice that was changed again), and the answer may take up to 45 s.
  Future<JsonMap> whatIf(
    int plantId, {
    Map<String, Object?> params = const {},
    CancelToken? cancelToken,
  }) => _get(
    '/plants/$plantId/reports/what-if',
    queryParameters: {
      for (final entry in params.entries)
        if (entry.value != null) entry.key: entry.value,
    },
    receiveTimeout: longReceiveTimeout,
    cancelToken: cancelToken,
  );

  Future<JsonMap> modes(
    int plantId,
    int inverterId, {
    int? panels,
    int? moduleWp,
    int days = 7,
  }) => _get(
    '/plants/$plantId/inverters/$inverterId/modes',
    queryParameters: {
      'panels': ?(panels != null && panels > 0 ? panels : null),
      'module_wp': ?moduleWp,
      'days': days,
    },
    receiveTimeout: longReceiveTimeout,
  );

  Future<JsonMap> inverterSettingCommands(int plantId, int inverterId) =>
      _get('/plants/$plantId/inverters/$inverterId/settings/commands');

  Future<JsonMap> requestInverterSetting(
    int plantId,
    int inverterId, {
    required String settingKey,
    required num value,
  }) => _post('/plants/$plantId/inverters/$inverterId/settings/commands', {
    'setting_key': settingKey,
    'value': value,
  });

  Future<JsonMap> cancelInverterSetting(
    int plantId,
    int inverterId,
    int commandId,
  ) => _post(
    '/plants/$plantId/inverters/$inverterId/settings/commands/$commandId/cancel',
    {},
  );

  Future<JsonMap> electricalDiagram(int plantId) =>
      _get('/plants/$plantId/electrical-diagram');

  Future<JsonMap> saveElectricalDiagramDraft(
    int plantId,
    JsonMap topology,
    JsonMap layout,
  ) => _put('/plants/$plantId/electrical-diagram/draft', {
    'topology': topology,
    'layout': layout,
  });

  /// Replaces the whole set of groups of panels of one inverter: what is sent
  /// is what the inverter will have, and an empty list erases them all.
  Future<JsonMap> savePvArrays(
    int plantId,
    int inverterId,
    List<Map<String, Object?>> arrays,
  ) => _post('/plants/$plantId/inverters/$inverterId/pv-arrays', {
    'arrays': arrays,
  });

  /// Saves the batteries of one inverter. The answer carries the validation of
  /// the way they are wired (`topology_validation`), also when it is not
  /// "valid": it is saved all the same.
  Future<JsonMap> saveBatteryConfig(
    int plantId,
    int inverterId,
    Map<String, Object?> body,
  ) => _post('/plants/$plantId/inverters/$inverterId/battery-config', body);

  /// The name and model of an inverter. Both are always sent: what is left
  /// out would be erased.
  Future<JsonMap> saveInverterIdentity(
    int plantId,
    int inverterId, {
    required String nickname,
    required String model,
  }) => _patch('/plants/$plantId/inverters/$inverterId/identity', {
    'nickname': nickname,
    'model': model,
  });

  Future<JsonMap> events(int plantId) => _get('/plants/$plantId/events');

  Future<JsonMap> notificationStatus() => _get('/notifications/status');

  Future<JsonMap> registerPushDevice({
    required String installationId,
    required String platform,
    required String token,
  }) => _post('/notifications/devices', {
    'installation_id': installationId,
    'platform': platform,
    'token': token,
  });

  Future<JsonMap> unregisterPushDevice(String installationId) =>
      _delete('/notifications/devices/$installationId');

  /// Asks the server to send a test notification to this account's devices
  /// (only this installation when [installationId] is given).
  Future<JsonMap> sendPushTest({String? installationId}) =>
      _post('/notifications/test', {'installation_id': ?installationId});

  Future<JsonMap> energyReport(ReportQuery query) => _get(
    '/plants/${query.plantId}/reports/energy',
    queryParameters: {
      'plant_id': query.plantId,
      'scale': query.scale,
      if (query.scale == 'date') 'date': query.date,
      if (query.scale == 'date') 'date_mode': query.dateMode,
      'day_start_hour': query.dayStartHour,
      'day_end_hour': query.dayEndHour,
      'inverter_id': ?query.inverterId,
      'days': query.days,
      'summary_days': query.summaryDays,
    },
    receiveTimeout: longReceiveTimeout,
  );

  Future<void> logout() async {
    try {
      await _dio.post<void>('/auth/logout');
    } on DioException {
      // Local credentials are deleted even if the server is unreachable.
    }
  }

  Future<JsonMap> _get(
    String path, {
    Map<String, Object?>? queryParameters,
    Duration? receiveTimeout,
    CancelToken? cancelToken,
  }) async {
    final response = await _dio.get<Object?>(
      path,
      queryParameters: queryParameters,
      cancelToken: cancelToken,
      options: receiveTimeout == null
          ? null
          : Options(receiveTimeout: receiveTimeout),
    );
    final data = response.data;
    if (data is Map<String, dynamic>) {
      return data;
    }
    if (data is Map) {
      return data.map((key, value) => MapEntry(key.toString(), value));
    }
    return <String, dynamic>{};
  }

  Future<JsonMap> _post(String path, JsonMap body) async {
    final response = await _dio.post<Object?>(path, data: body);
    return _asJsonMap(response.data);
  }

  Future<JsonMap> _put(String path, JsonMap body) async {
    final response = await _dio.put<Object?>(path, data: body);
    return _asJsonMap(response.data);
  }

  Future<JsonMap> _patch(String path, JsonMap body) async {
    final response = await _dio.patch<Object?>(path, data: body);
    return _asJsonMap(response.data);
  }

  Future<JsonMap> _delete(String path) async {
    final response = await _dio.delete<Object?>(path);
    return _asJsonMap(response.data);
  }

  JsonMap _asJsonMap(Object? value) {
    if (value is Map<String, dynamic>) {
      return value;
    }
    if (value is Map) {
      return value.map((key, value) => MapEntry(key.toString(), value));
    }
    return <String, dynamic>{};
  }
}
