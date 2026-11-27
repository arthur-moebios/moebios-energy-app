import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/app_state.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../shared/app_widgets.dart';

class AppShell extends ConsumerStatefulWidget {
  const AppShell({required this.navigationShell, super.key});

  final StatefulNavigationShell navigationShell;

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell>
    with WidgetsBindingObserver {
  Timer? _refreshTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startRefreshTimer();
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _startRefreshTimer();
    } else {
      _refreshTimer?.cancel();
      _refreshTimer = null;
    }
  }

  void _startRefreshTimer() {
    _refreshTimer?.cancel();
    _refreshTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!mounted || widget.navigationShell.currentIndex != 0) {
        return;
      }
      final plantId = ref.read(selectedPlantProvider);
      if (plantId != null) {
        ref.invalidate(dashboardProvider(plantId));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(bootstrapProvider, (previous, next) {
      next.whenData((bootstrap) {
        final selectedPlantId = ref.read(selectedPlantProvider);
        final hasSelectedPlant = bootstrap.plants.any(
          (plant) => plant.id == selectedPlantId,
        );
        // Open the account's own plant (super admins included) or its only
        // plant; the plant menu stays available to switch.
        final plantToOpen = bootstrap.plantToOpen(
          hasSelectedPlant ? selectedPlantId : null,
        );
        if ((selectedPlantId != null && !hasSelectedPlant) ||
            plantToOpen != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              ref.read(selectedPlantProvider.notifier).select(plantToOpen);
            }
          });
        }
      });
    });

    final bootstrapState = ref.watch(bootstrapProvider);
    final selectedPlantId = ref.watch(selectedPlantProvider);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Image.asset(
          'assets/brand/logo-energy.png',
          width: 168,
          height: 34,
          alignment: Alignment.centerLeft,
        ),
        actions: [
          bootstrapState.when(
            data: (bootstrap) =>
                _plantMenu(context, bootstrap.plants, selectedPlantId),
            loading: () => const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
            error: (error, stackTrace) => IconButton(
              tooltip: 'Recarregar conta',
              onPressed: () => ref.invalidate(bootstrapProvider),
              icon: const Icon(Icons.refresh),
            ),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: bootstrapState.when(
        loading: () => const LoadingPanel(),
        error: (error, stackTrace) => Padding(
          padding: const EdgeInsets.all(20),
          child: ErrorPanel(
            error: error,
            onRetry: () => ref.invalidate(bootstrapProvider),
          ),
        ),
        data: (bootstrap) {
          final selectedPlant = bootstrap.plants
              .where((plant) => plant.id == selectedPlantId)
              .firstOrNull;
          if (selectedPlant == null) {
            return _plantSelection(bootstrap);
          }
          return widget.navigationShell;
        },
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: widget.navigationShell.currentIndex,
        onDestinationSelected: (index) {
          widget.navigationShell.goBranch(
            index,
            initialLocation: index == widget.navigationShell.currentIndex,
          );
          if (index == 0 && selectedPlantId != null) {
            ref.invalidate(dashboardProvider(selectedPlantId));
          }
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded),
            label: 'Início',
          ),
          NavigationDestination(
            icon: Icon(Icons.bar_chart_outlined),
            selectedIcon: Icon(Icons.bar_chart_rounded),
            label: 'Relatórios',
          ),
          NavigationDestination(
            icon: Icon(Icons.electrical_services_outlined),
            selectedIcon: Icon(Icons.electrical_services),
            label: 'Sistema',
          ),
          NavigationDestination(
            icon: Icon(Icons.notifications_none_rounded),
            selectedIcon: Icon(Icons.notifications_rounded),
            label: 'Alertas',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline_rounded),
            selectedIcon: Icon(Icons.person_rounded),
            label: 'Conta',
          ),
        ],
      ),
      backgroundColor: theme.scaffoldBackgroundColor,
    );
  }

  Widget _plantMenu(
    BuildContext context,
    List<Plant> plants,
    int? selectedPlantId,
  ) {
    final selected = plants
        .where((plant) => plant.id == selectedPlantId)
        .firstOrNull;
    final label =
        selected?.name ?? (plants.isEmpty ? 'Sem planta' : 'Escolher planta');

    return PopupMenuButton<int>(
      tooltip: 'Selecionar planta',
      onSelected: (plantId) =>
          ref.read(selectedPlantProvider.notifier).select(plantId),
      itemBuilder: (context) => plants
          .map(
            (plant) => PopupMenuItem<int>(
              value: plant.id,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      plant.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (plant.id == selectedPlantId)
                    const Icon(
                      Icons.check_rounded,
                      color: AppTheme.green,
                      size: 18,
                    ),
                ],
              ),
            ),
          )
          .toList(),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 145),
        margin: const EdgeInsets.only(left: 4),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: AppTheme.green.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(99),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(width: 3),
            const Icon(Icons.expand_more, size: 18),
          ],
        ),
      ),
    );
  }

  Widget _plantSelection(AppBootstrap bootstrap) {
    if (bootstrap.plants.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(20),
        child: EmptyPanel(
          title: 'Nenhuma planta vinculada',
          message: 'Esta conta ainda não tem uma planta disponível. Peça ao administrador para conferir o acesso.',
          icon: Icons.solar_power_rounded,
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 26, 20, 32),
      children: [
        Text(
          'Escolha uma planta',
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        const SizedBox(height: 8),
        Text(
          'Os equipamentos e relatórios serão carregados somente depois da seleção.',
          style: Theme.of(context).textTheme.bodyLarge,
        ),
        const SizedBox(height: 20),
        ...bootstrap.plants.map(
          (plant) => Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Card(
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 12,
                ),
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFFEAF1E5),
                  child: Icon(Icons.solar_power_rounded, color: AppTheme.green),
                ),
                title: Text(
                  plant.name,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                subtitle: const Text('Toque para abrir'),
                trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 16),
                onTap: () =>
                    ref.read(selectedPlantProvider.notifier).select(plant.id),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
