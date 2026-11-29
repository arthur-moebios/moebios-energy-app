import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/network/api_client.dart' show JsonMap;
import '../../core/providers.dart';
import '../../shared/app_widgets.dart';
import '../../shared/formatters.dart';
import '../generation/generation_freshness.dart';
import 'details_tab.dart';
import 'diagram_tab.dart';
import 'equipment_facts.dart';
import 'equipment_tab.dart';
import 'system_format.dart';
import 'system_header.dart';

/// "Sistema": how the installation is, in three parts that carry the names of
/// the website. "Equipamentos" (the first) says what is installed in each
/// inverter and what is still to register; "Diagrama" is the electrical
/// diagram with the board of the house and its circuits; "Detalhes" holds the
/// readings and the settings of the inverter.
class SystemScreen extends ConsumerStatefulWidget {
  const SystemScreen({super.key, this.onOpenReports});

  /// Where "Ver relatórios" goes (the Relatórios tab by default).
  final VoidCallback? onOpenReports;

  @override
  ConsumerState<SystemScreen> createState() => _SystemScreenState();
}

class _SystemScreenState extends ConsumerState<SystemScreen> {
  SystemTab _tab = SystemTab.equipment;
  int? _inverterId;

  void _openReports() {
    final custom = widget.onOpenReports;
    if (custom != null) {
      custom();
      return;
    }
    GoRouter.maybeOf(context)?.go('/reports');
  }

  /// One of the three parts: drawn only when it is the chosen one. The others
  /// stay built (and keep reading what they are waiting for).
  Widget _part(SystemTab tab, Widget child) =>
      Offstage(offstage: _tab != tab, child: child);

  @override
  Widget build(BuildContext context) {
    final plantId = ref.watch(selectedPlantProvider);
    if (plantId == null) {
      return const SizedBox.shrink();
    }

    final dashboard = ref.watch(dashboardProvider(plantId));
    // A plant that only generates has no diagram to draw: its tab is a fixed
    // message, so the diagram is not asked for (nor before the overview says
    // which kind of plant this is: it is already loaded by the home screen).
    // The last overview that arrived, even if the last round failed: an
    // error does not make the screen forget which kind of plant this is.
    final known = dashboard.value;
    final diagram = known == null || isGenerationOnly(known)
        ? const AsyncLoading<JsonMap>()
        : ref.watch(diagramProvider(plantId));
    return dashboard.when(
      loading: () => const LoadingPanel(),
      error: (error, stackTrace) => Padding(
        padding: const EdgeInsets.all(20),
        child: ErrorPanel(
          error: error,
          onRetry: () => ref.invalidate(dashboardProvider(plantId)),
        ),
      ),
      data: (dashboardData) {
        final inverters = asJsonMaps(dashboardData['inverters']);
        final gridDevices = asJsonMaps(dashboardData['generation_devices']);
        final ids = inverters
            .map((item) => int.tryParse('${item['id']}') ?? 0)
            .where((id) => id > 0)
            .toSet();
        final int? chosenId = ids.isEmpty
            ? null
            : (ids.contains(_inverterId) ? _inverterId : ids.first);
        if (chosenId != null && _inverterId != chosenId) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              setState(() => _inverterId = chosenId);
            }
          });
        }
        final now = serverNow(dashboardData);
        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 30),
          children: [
            SystemHeader(
              tab: _tab,
              onTab: (tab) => setState(() => _tab = tab),
              health: systemHealthText(inverters, gridDevices.isNotEmpty, now),
            ),
            const SizedBox(height: 16),
            // The three parts stay in place while one is shown, so what the
            // settings are waiting for (a command being applied) is not lost
            // when someone looks at another part.
            _part(
              SystemTab.equipment,
              EquipmentTab(
                inverters: inverters,
                gridDevices: gridDevices,
                now: now,
                onOpenReports: _openReports,
                plantId: plantId,
                catalog: dashboardData['equipment_catalog'],
              ),
            ),
            _part(
              SystemTab.diagram,
              DiagramTab(
                plantId: plantId,
                inverters: inverters,
                inverterId: chosenId,
                onInverter: (id) => setState(() => _inverterId = id),
                diagram: diagram,
                onRetry: () => ref.invalidate(diagramProvider(plantId)),
                onlyGridInverters: inverters.isEmpty && gridDevices.isNotEmpty,
              ),
            ),
            _part(
              SystemTab.details,
              DetailsTab(
                plantId: plantId,
                inverters: inverters,
                inverterId: chosenId,
                onInverter: (id) => setState(() => _inverterId = id),
                gridDevices: gridDevices,
                now: now,
              ),
            ),
          ],
        );
      },
    );
  }
}
