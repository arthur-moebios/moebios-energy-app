import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/advisor/advisor_models.dart';
import '../features/alerts/alerts_screen.dart';
import '../features/auth/login_screen.dart';
import '../features/dashboard/battery_cycle_models.dart';
import '../features/dashboard/dashboard_screen.dart';
import '../features/reports/reports_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/shell/app_shell.dart';
import '../features/system/system_screen.dart';
import '../features/reports/modes/mode_models.dart';
import '../features/reports/modes/mode_prefs.dart';
import 'app_state.dart';
import 'auth/auth_repository.dart';
import 'notifications/push_notification_service.dart';
import 'network/api_client.dart';
import 'network/report_query.dart';

final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => AuthRepository(),
);

final apiClientProvider = Provider<ApiClient>(
  (ref) => ApiClient(ref.watch(authRepositoryProvider)),
);

final pushNotificationServiceProvider = Provider<PushNotificationService>((
  ref,
) {
  final service = PushNotificationService(ref.watch(apiClientProvider));
  unawaited(service.syncIfEnabled());
  ref.onDispose(() => unawaited(service.dispose()));
  return service;
});

final pushPreferenceStatusProvider = FutureProvider.autoDispose(
  (ref) => ref.watch(pushNotificationServiceProvider).status(),
);

final routerProvider = Provider<GoRouter>((ref) {
  final authRepository = ref.read(authRepositoryProvider);
  final router = GoRouter(
    initialLocation: '/dashboard',
    redirect: (context, state) async {
      final session = await authRepository.restore();
      final isLogin = state.matchedLocation == '/login';
      if (session == null && !isLogin) {
        return '/login';
      }
      if (session != null && isLogin) {
        return '/dashboard';
      }
      return null;
    },
    routes: [
      GoRoute(path: '/login', builder: (context, state) => const LoginScreen()),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) =>
            AppShell(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/dashboard',
                builder: (context, state) => const DashboardScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/reports',
                builder: (context, state) => const ReportsScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/system',
                builder: (context, state) => const SystemScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/alerts',
                builder: (context, state) => const AlertsScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/account',
                builder: (context, state) => const SettingsScreen(),
              ),
            ],
          ),
        ],
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});

final bootstrapProvider = FutureProvider.autoDispose<AppBootstrap>((ref) async {
  final api = ref.watch(apiClientProvider);
  final responses = await Future.wait([api.me(), api.plants()]);
  return AppBootstrap.fromResponses(responses[0], responses[1]);
});

final selectedPlantProvider = NotifierProvider<SelectedPlantNotifier, int?>(
  SelectedPlantNotifier.new,
);

class SelectedPlantNotifier extends Notifier<int?> {
  @override
  int? build() => null;

  void select(int? plantId) {
    state = plantId;
  }
}

final themeModeProvider = NotifierProvider<ThemeModeNotifier, ThemeMode>(
  ThemeModeNotifier.new,
);

class ThemeModeNotifier extends Notifier<ThemeMode> {
  @override
  ThemeMode build() => ThemeMode.system;

  void setMode(ThemeMode value) {
    state = value;
  }
}

/// The overview of a plant. The screen asks for it again every 5 s while it is
/// showing, and slows down by itself after a failure (see `LiveRefresher`):
/// Riverpod's own retries would answer an error or a 429 with up to ten more
/// requests, so there are none.
final dashboardProvider = FutureProvider.autoDispose.family<JsonMap, int>(
  (ref, plantId) => ref.watch(apiClientProvider).dashboard(plantId),
  retry: noAutomaticRetry,
);

final diagramProvider = FutureProvider.autoDispose.family<JsonMap, int>(
  (ref, plantId) => ref.watch(apiClientProvider).electricalDiagram(plantId),
);

/// The advisories of a plant, asked for the Alertas tab of a plant that only
/// generates: its alert card "sem leitura" comes from here.
final generationAdvisoriesProvider = FutureProvider.autoDispose
    .family<Advisories, int>(
      (ref, plantId) async => Advisories.fromJson(
        await ref.watch(apiClientProvider).advisories(plantId),
      ),
      retry: noAutomaticRetry,
    );

final eventsProvider = FutureProvider.autoDispose.family<JsonMap, int>(
  (ref, plantId) => ref.watch(apiClientProvider).events(plantId),
);

/// The reports ask the server for averages of up to 12 months, which on a cold
/// cache takes seconds: a request that failed is not sent again behind the
/// user's back (Riverpod would, up to ten times). The screen says what
/// happened and offers "Tentar de novo".
Duration? noAutomaticRetry(int retryCount, Object error) => null;

final energyReportProvider = FutureProvider.autoDispose
    .family<JsonMap, ReportQuery>(
      (ref, query) => ref.watch(apiClientProvider).energyReport(query),
      retry: noAutomaticRetry,
    );

/// Generation history of the on-grid devices of a plant (no inverter filter).
final generationReportProvider = FutureProvider.autoDispose
    .family<JsonMap, int>(
      (ref, plantId) => ref
          .watch(apiClientProvider)
          .energyReport(ReportQuery.generation(plantId)),
      retry: noAutomaticRetry,
    );

/// One battery cycle (16h→16h) of a plant; a null date asks for the last
/// complete one.
final batteryCycleProvider = FutureProvider.autoDispose
    .family<BatteryCycle, BatteryCycleQuery>(
      (ref, query) async => BatteryCycle.fromJson(
        await ref
            .watch(apiClientProvider)
            .batteryCycle(query.plantId, date: query.date),
      ),
    );

class BatteryCycleQuery {
  const BatteryCycleQuery(this.plantId, [this.date]);

  final int plantId;

  /// yyyy-MM-dd of the cycle's start, or null for the last complete cycle.
  final String? date;

  @override
  bool operator ==(Object other) =>
      other is BatteryCycleQuery &&
      other.plantId == plantId &&
      other.date == date;

  @override
  int get hashCode => Object.hash(plantId, date);
}

/// Asks Relatórios to open on a given battery cycle. The dashboard sets it
/// and goes to `/reports`; the screen applies it once and clears it.
final reportsLaunchProvider =
    NotifierProvider<ReportsLaunchNotifier, ReportsLaunch?>(
      ReportsLaunchNotifier.new,
    );

class ReportsLaunch {
  const ReportsLaunch({required this.date, this.inverterId});

  /// yyyy-MM-dd of the cycle's start (`date_mode=battery_cycle`).
  final String date;
  final int? inverterId;
}

class ReportsLaunchNotifier extends Notifier<ReportsLaunch?> {
  @override
  ReportsLaunch? build() => null;

  void open(ReportsLaunch launch) {
    state = launch;
  }

  void clear() {
    state = null;
  }
}

final inverterHistoryProvider = FutureProvider.autoDispose
    .family<JsonMap, HistoryQuery>(
      (ref, query) => ref
          .watch(apiClientProvider)
          .history(query.plantId, query.inverterId, query.period),
    );

final modesPrefsStoreProvider = Provider<ModesPrefsStore>(
  (ref) => const SecureModesPrefsStore(),
);

final modesProvider = FutureProvider.autoDispose
    .family<ModesReport, ModesQuery>((ref, query) async {
      final json = await ref
          .watch(apiClientProvider)
          .modes(
            query.plantId,
            query.inverterId,
            panels: query.panels,
            moduleWp: query.moduleWp,
            days: query.days,
          );
      return ModesReport.fromJson(json);
    }, retry: noAutomaticRetry);

class ModesQuery {
  const ModesQuery(
    this.plantId,
    this.inverterId,
    this.panels,
    this.moduleWp, [
    this.days = 7,
  ]);

  final int plantId;
  final int inverterId;

  /// 0 means the panel scenarios are off.
  final int panels;
  final int? moduleWp;

  /// The period the average day is made from (the "Período da média").
  final int days;

  @override
  bool operator ==(Object other) =>
      other is ModesQuery &&
      other.plantId == plantId &&
      other.inverterId == inverterId &&
      other.panels == panels &&
      other.moduleWp == moduleWp &&
      other.days == days;

  @override
  int get hashCode => Object.hash(plantId, inverterId, panels, moduleWp, days);
}

final inverterSettingCommandsProvider = FutureProvider.autoDispose
    .family<JsonMap, SettingCommandsQuery>(
      (ref, query) => ref
          .watch(apiClientProvider)
          .inverterSettingCommands(query.plantId, query.inverterId),
    );

class SettingCommandsQuery {
  const SettingCommandsQuery(this.plantId, this.inverterId);

  final int plantId;
  final int inverterId;

  @override
  bool operator ==(Object other) =>
      other is SettingCommandsQuery &&
      other.plantId == plantId &&
      other.inverterId == inverterId;

  @override
  int get hashCode => Object.hash(plantId, inverterId);
}

class HistoryQuery {
  const HistoryQuery(this.plantId, this.inverterId, this.period);

  final int plantId;
  final int inverterId;
  final String period;

  @override
  bool operator ==(Object other) =>
      other is HistoryQuery &&
      other.plantId == plantId &&
      other.inverterId == inverterId &&
      other.period == period;

  @override
  int get hashCode => Object.hash(plantId, inverterId, period);
}
