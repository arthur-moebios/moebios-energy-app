import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_state.dart';
import '../../core/config/app_config.dart';
import '../../core/notifications/push_notification_service.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../shared/app_widgets.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bootstrap = ref.watch(bootstrapProvider);
    final themeMode = ref.watch(themeModeProvider);

    return bootstrap.when(
      loading: () => const LoadingPanel(),
      error: (error, stackTrace) => Padding(
        padding: const EdgeInsets.all(20),
        child: ErrorPanel(
          error: error,
          onRetry: () => ref.invalidate(bootstrapProvider),
        ),
      ),
      data: (data) {
        final userName = data.user['name']?.toString() ?? 'Usuário Moebios';
        final selectedPlantId = ref.watch(selectedPlantProvider);
        Plant? selectedPlant;
        for (final plant in data.plants) {
          if (plant.id == selectedPlantId) {
            selectedPlant = plant;
            break;
          }
        }
        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          children: [
            Text(
              'CONTA',
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                letterSpacing: 2,
                color: Theme.of(context).colorScheme.primary,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 7),
            Text(
              'Tudo sob controle.',
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            const SizedBox(height: 18),
            Card(
              child: ListTile(
                contentPadding: const EdgeInsets.all(16),
                leading: CircleAvatar(
                  radius: 25,
                  child: Text(
                    userName.isEmpty ? 'M' : userName[0].toUpperCase(),
                  ),
                ),
                title: Text(
                  userName,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                subtitle: Text(_roleLabel(data.user['role']?.toString())),
              ),
            ),
            const SizedBox(height: 18),
            if (selectedPlant != null) ...[
              _PlantLocationCard(plant: selectedPlant),
              const SizedBox(height: 12),
            ] else if (data.requiresPlantSelection) ...[
              const Card(
                child: ListTile(
                  leading: Icon(Icons.location_on_outlined),
                  title: Text('Localização da planta'),
                  subtitle: Text(
                    'Selecione uma planta no topo para consultar ou atualizar as coordenadas.',
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
            const _NotificationsCard(),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Aparência',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 5),
                    Text(
                      'Escolha como prefere visualizar o aplicativo.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 12),
                    SegmentedButton<ThemeMode>(
                      segments: const [
                        ButtonSegment(
                          value: ThemeMode.system,
                          icon: Icon(Icons.brightness_auto_outlined),
                          label: Text('Sistema'),
                        ),
                        ButtonSegment(
                          value: ThemeMode.light,
                          icon: Icon(Icons.light_mode_outlined),
                          label: Text('Claro'),
                        ),
                        ButtonSegment(
                          value: ThemeMode.dark,
                          icon: Icon(Icons.dark_mode_outlined),
                          label: Text('Escuro'),
                        ),
                      ],
                      selected: {themeMode},
                      onSelectionChanged: (selection) => ref
                          .read(themeModeProvider.notifier)
                          .setMode(selection.first),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.lock_outline_rounded),
                    title: const Text('Trocar senha'),
                    subtitle: const Text(
                      'Abre o painel Moebios no navegador seguro.',
                    ),
                    trailing: const Icon(Icons.open_in_new_rounded, size: 18),
                    onTap: () => launchUrl(
                      Uri.parse('${AppConfig.siteBaseUrl}/senha/trocar'),
                      mode: LaunchMode.externalApplication,
                    ),
                  ),
                  const Divider(height: 1, indent: 16, endIndent: 16),
                  ListTile(
                    leading: const Icon(Icons.privacy_tip_outlined),
                    title: const Text('Privacidade e acesso'),
                    subtitle: const Text(
                      'O app só lê seus dados e envia alertas da sua planta.',
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            OutlinedButton.icon(
              onPressed: () => _signOut(context, ref),
              icon: const Icon(Icons.logout_rounded),
              label: const Text('Sair da conta'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              'Moebios Energy · Aplicativo de monitoramento',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        );
      },
    );
  }

  Future<void> _signOut(BuildContext context, WidgetRef ref) async {
    try {
      await ref.read(pushNotificationServiceProvider).disable();
      await ref.read(apiClientProvider).logout();
    } finally {
      await ref.read(authRepositoryProvider).signOut();
      if (context.mounted) {
        context.go('/login');
      }
    }
  }

  String _roleLabel(String? role) => switch (role) {
    'super_admin' => 'Administrador Moebios',
    'admin' => 'Administrador da planta',
    _ => 'Conta Moebios',
  };
}

class _NotificationsCard extends ConsumerStatefulWidget {
  const _NotificationsCard();

  @override
  ConsumerState<_NotificationsCard> createState() => _NotificationsCardState();
}

class _NotificationsCardState extends ConsumerState<_NotificationsCard> {
  bool _updating = false;
  bool _testing = false;

  @override
  Widget build(BuildContext context) {
    final status = ref.watch(pushPreferenceStatusProvider);
    return status.when(
      loading: () => const Card(
        child: ListTile(
          leading: Icon(Icons.notifications_none_rounded),
          title: Text('Notificações'),
          subtitle: Text('Verificando a configuração…'),
        ),
      ),
      error: (error, stackTrace) => const Card(
        child: ListTile(
          leading: Icon(Icons.notifications_off_outlined),
          title: Text('Notificações'),
          subtitle: Text('Não foi possível verificar o serviço.'),
        ),
      ),
      data: (preference) => Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 12, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                value: preference.enabled,
                onChanged:
                    _updating || (!preference.canEnable && !preference.enabled)
                    ? null
                    : _changeEnabled,
                secondary: const Icon(Icons.notifications_active_outlined),
                title: const Text('Alertas neste aparelho'),
                subtitle: Text(
                  preference.enabled
                      ? 'Avisaremos quando houver uma mudança confirmada.'
                      : preference.message ??
                            'Ative para receber alertas da sua instalação.',
                ),
              ),
              if (_updating || _testing) ...[
                const SizedBox(height: 8),
                const LinearProgressIndicator(),
              ],
              if (preference.enabled) ...[
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  key: const ValueKey('push-test-button'),
                  onPressed: _updating || _testing ? null : _sendTest,
                  icon: const Icon(Icons.notifications_active_outlined),
                  label: const Text('Enviar alerta de teste'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(46),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _sendTest() async {
    setState(() => _testing = true);
    final result = await ref.read(pushNotificationServiceProvider).sendTest();
    if (!mounted) {
      return;
    }
    setState(() => _testing = false);
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(pushTestMessage(result))));
  }

  Future<void> _changeEnabled(bool enabled) async {
    setState(() => _updating = true);
    final service = ref.read(pushNotificationServiceProvider);
    var message = enabled
        ? 'Notificações ativadas neste aparelho.'
        : 'Notificações desativadas neste aparelho.';
    var success = true;

    if (enabled) {
      final result = await service.enable();
      success = result == PushSetupResult.enabled;
      if (!success) {
        message = switch (result) {
          PushSetupResult.permissionDenied =>
            'A permissão de notificações não foi concedida.',
          PushSetupResult.apnsUnavailable =>
            'O envio para iPhone ainda aguarda a configuração da Apple.',
          PushSetupResult.firebaseUnavailable =>
            'As notificações ainda aguardam a configuração do Firebase.',
          PushSetupResult.serverUnavailable =>
            'O serviço de notificações ainda não foi configurado.',
          PushSetupResult.reauthorizationRequired =>
            'Entre novamente para liberar esta função.',
          _ => 'Não foi possível ativar as notificações. Tente novamente.',
        };
      }
    } else {
      await service.disable();
    }

    if (!mounted) {
      return;
    }
    setState(() => _updating = false);
    ref.invalidate(pushPreferenceStatusProvider);
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
}

class _PlantLocationCard extends ConsumerStatefulWidget {
  const _PlantLocationCard({required this.plant});

  final Plant plant;

  @override
  ConsumerState<_PlantLocationCard> createState() => _PlantLocationCardState();
}

class _PlantLocationCardState extends ConsumerState<_PlantLocationCard> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _latitudeController;
  late final TextEditingController _longitudeController;
  bool _saving = false;
  String? _status;
  bool _saved = false;

  @override
  void initState() {
    super.initState();
    _latitudeController = TextEditingController(
      text: _coordinateText(widget.plant.latitude),
    );
    _longitudeController = TextEditingController(
      text: _coordinateText(widget.plant.longitude),
    );
  }

  @override
  void didUpdateWidget(covariant _PlantLocationCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.plant.id != widget.plant.id) {
      _latitudeController.text = _coordinateText(widget.plant.latitude);
      _longitudeController.text = _coordinateText(widget.plant.longitude);
      _status = null;
      _saved = false;
    }
  }

  @override
  void dispose() {
    _latitudeController.dispose();
    _longitudeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.location_on_outlined),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Localização da planta',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                if (_saved)
                  const StatusBadge(label: 'Salva', color: AppTheme.green),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '${widget.plant.name} · usada nos cálculos de irradiação solar.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 14),
            LayoutBuilder(
              builder: (context, constraints) {
                final wide = constraints.maxWidth >= 420;
                final fieldWidth = wide
                    ? (constraints.maxWidth - 12) / 2
                    : constraints.maxWidth;
                return Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  children: [
                    SizedBox(
                      width: fieldWidth,
                      child: TextFormField(
                        controller: _latitudeController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                          signed: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Latitude',
                          hintText: '-22,4195504',
                        ),
                        validator: (value) => _validateCoordinate(
                          value,
                          minimum: -90,
                          maximum: 90,
                          label: 'Latitude',
                        ),
                        onChanged: (_) => setState(() {
                          _saved = false;
                          _status = null;
                        }),
                      ),
                    ),
                    SizedBox(
                      width: fieldWidth,
                      child: TextFormField(
                        controller: _longitudeController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                          signed: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Longitude',
                          hintText: '-43,1244482',
                        ),
                        validator: (value) => _validateCoordinate(
                          value,
                          minimum: -180,
                          maximum: 180,
                          label: 'Longitude',
                        ),
                        onChanged: (_) => setState(() {
                          _saved = false;
                          _status = null;
                        }),
                      ),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: _saving
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.save_outlined),
                label: Text(_saving ? 'Salvando…' : 'Salvar localização'),
              ),
            ),
            if (_status != null) ...[
              const SizedBox(height: 8),
              Text(
                _status!,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: _saved
                      ? AppTheme.green
                      : Theme.of(context).colorScheme.error,
                ),
              ),
            ],
          ],
        ),
      ),
    ),
  );

  String? _validateCoordinate(
    String? input, {
    required double minimum,
    required double maximum,
    required String label,
  }) {
    final normalized = input?.trim().replaceAll(',', '.') ?? '';
    final value = double.tryParse(normalized);
    if (value == null || !value.isFinite) {
      return 'Informe a $label.';
    }
    if (value < minimum || value > maximum) {
      return '$label fora do intervalo permitido.';
    }
    return null;
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }
    final latitude = double.parse(
      _latitudeController.text.trim().replaceAll(',', '.'),
    );
    final longitude = double.parse(
      _longitudeController.text.trim().replaceAll(',', '.'),
    );

    setState(() {
      _saving = true;
      _status = null;
    });
    try {
      await ref
          .read(apiClientProvider)
          .updatePlantLocation(
            widget.plant.id,
            latitude: latitude,
            longitude: longitude,
          );
      ref.invalidate(bootstrapProvider);
      ref.invalidate(dashboardProvider(widget.plant.id));
      if (mounted) {
        setState(() {
          _saved = true;
          _status =
              'Coordenadas salvas. As próximas estimativas usarão este local.';
        });
      }
    } on DioException catch (error) {
      final message = error.response?.statusCode == 403
          ? 'Acesso não autorizado. Saia e entre novamente para atualizar as permissões do app.'
          : error.response?.statusCode == 422
          ? 'Confira latitude e longitude e tente novamente.'
          : 'Não foi possível salvar. Verifique a conexão e tente de novo.';
      if (mounted) {
        setState(() => _status = message);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _status = 'Não foi possível salvar. Tente novamente.');
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  String _coordinateText(double? value) => value?.toString() ?? '';
}
