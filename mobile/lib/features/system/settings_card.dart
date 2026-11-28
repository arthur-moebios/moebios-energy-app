import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../shared/app_widgets.dart';
import '../../shared/formatters.dart';
import 'settings_words.dart';

const _onOffSettingKeys = {
  'overload_bypass',
  'overload_restart',
  'temperature_restart',
  'backlight',
  'buzzer',
};

const _openCommandStatuses = {'pending', 'sent'};

class InverterSettingsCard extends ConsumerStatefulWidget {
  const InverterSettingsCard({
    super.key,
    required this.plantId,
    required this.inverterId,
    required this.inverterName,
    required this.snapshot,
    required this.writeEnabled,
    required this.canWrite,
  });

  final int plantId;
  final int inverterId;
  final String inverterName;
  final Map<String, dynamic> snapshot;
  final bool writeEnabled;
  final bool canWrite;

  @override
  ConsumerState<InverterSettingsCard> createState() =>
      _InverterSettingsCardState();
}

class _InverterSettingsCardState extends ConsumerState<InverterSettingsCard> {
  Timer? _timer;
  final Map<int, String> _knownStatuses = {};

  SettingCommandsQuery get _query =>
      SettingCommandsQuery(widget.plantId, widget.inverterId);

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _syncPolling(List<Map<String, dynamic>> commands) {
    final hasOpen = commands.any(
      (command) => _openCommandStatuses.contains(command['status']),
    );
    var applied = false;
    for (final command in commands) {
      final id = int.tryParse('${command['id']}');
      final status = command['status']?.toString() ?? '';
      if (id == null) {
        continue;
      }
      final previous = _knownStatuses[id];
      if (previous != null && previous != status && status == 'applied') {
        applied = true;
      }
      _knownStatuses[id] = status;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      if (hasOpen && _timer == null) {
        _timer = Timer.periodic(const Duration(seconds: 8), (_) {
          if (mounted) {
            ref.invalidate(inverterSettingCommandsProvider(_query));
          }
        });
      } else if (!hasOpen && _timer != null) {
        _timer?.cancel();
        _timer = null;
      }
      if (applied) {
        ref.invalidate(dashboardProvider(widget.plantId));
      }
    });
  }

  Map<String, Map<String, dynamic>> _latestByKey(
    List<Map<String, dynamic>> commands,
  ) {
    final latest = <String, Map<String, dynamic>>{};
    final cutoff = DateTime.now().subtract(const Duration(minutes: 30));
    for (final command in commands) {
      final key = command['setting_key']?.toString();
      final status = command['status']?.toString();
      if (key == null || status == 'cancelled' || latest.containsKey(key)) {
        continue;
      }
      final completed = DateTime.tryParse('${command['completed_at']}');
      if (!_openCommandStatuses.contains(status) &&
          (completed == null || completed.isBefore(cutoff))) {
        continue;
      }
      latest[key] = command;
    }
    return latest;
  }

  /// The change in words, the one the inverter shows next to it in small type:
  /// "Solar, depois bateria, depois rede  →  Solar e rede" and, under it, "no
  /// inversor: SBU  →  no inversor: SNU".
  List<Widget> _change(
    BuildContext context,
    Map<String, dynamic> setting,
    num newValue,
  ) {
    final theme = Theme.of(context);
    final now = plainSettingValue(setting);
    final next = plainChoice(setting, newValue);
    return [
      Text(
        '${now.value}  →  ${next?.words ?? settingValueLabel(setting, newValue)}',
        style: theme.textTheme.titleSmall,
      ),
      if (next != null && (now.tag != null || next.tag != null))
        Text(
          '${now.tag ?? '—'}  →  ${next.tag ?? '—'}',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
    ];
  }

  Future<void> _edit(Map<String, dynamic> setting) async {
    final newValue = await showDialog<num>(
      context: context,
      builder: (context) => SettingEditorDialog(setting: setting),
    );
    if (newValue == null || !mounted) {
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirmar alteração'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.inverterName),
            const SizedBox(height: 8),
            Text(plainApiText('${setting['label'] ?? setting['key']}')),
            const SizedBox(height: 4),
            ..._change(context, setting, newValue),
            const SizedBox(height: 12),
            Text(
              'O agente aplica a alteração em cerca de 1 minuto e lê o valor '
              'de volta do inversor para confirmar.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Alterar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref
          .read(apiClientProvider)
          .requestInverterSetting(
            widget.plantId,
            widget.inverterId,
            settingKey: setting['key'].toString(),
            value: newValue,
          );
      ref.invalidate(inverterSettingCommandsProvider(_query));
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Alteração enviada. Aguardando o agente do inversor.'),
        ),
      );
    } catch (error) {
      messenger.showSnackBar(SnackBar(content: Text(friendlyError(error))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final snapshot = widget.snapshot;
    final values = asJsonMaps(snapshot['values']);
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final value in values) {
      final group = value['group']?.toString() ?? 'Outros';
      groups.putIfAbsent(group, () => []).add(value);
    }
    final model = snapshot['model']?.toString();
    var commands = const <Map<String, dynamic>>[];
    if (widget.canWrite) {
      final response = ref.watch(inverterSettingCommandsProvider(_query));
      final data = response.value;
      if (data != null) {
        commands = asJsonMaps(data['commands']);
        _syncPolling(commands);
      }
    }
    final latest = _latestByKey(commands);
    final role = ref.watch(bootstrapProvider).value?.user['role']?.toString();
    final isAdmin = role == 'admin' || role == 'super_admin';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Configurações do inversor',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                if (model != null && model.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Flexible(
                    child: StatusBadge(label: model, color: AppTheme.green),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 6),
            Text(
              widget.canWrite
                  ? 'Toque em uma configuração para alterá-la. Os programas 12 '
                        'e 13 só têm efeito quando a prioridade de uso '
                        '(programa 04) é solar, depois bateria, depois rede '
                        '(no inversor: SBU).'
                  : 'Somente leitura. Os programas 12 e 13 só têm efeito '
                        'quando a prioridade de uso (programa 04) é solar, '
                        'depois bateria, depois rede (no inversor: SBU).',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (!widget.writeEnabled && isAdmin) ...[
              const SizedBox(height: 4),
              Text(
                'Alteração desativada no painel',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ],
            if (snapshot['available'] != true || values.isEmpty) ...[
              const SizedBox(height: 12),
              const Text('Configurações ainda não recebidas deste inversor.'),
            ] else
              for (final entry in groups.entries) ...[
                const SizedBox(height: 14),
                Text(
                  plainApiText(entry.key),
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: 6),
                for (final value in entry.value)
                  SettingRow(
                    value: value,
                    command: latest[value['key']?.toString()],
                    onEdit:
                        widget.canWrite &&
                            widget.writeEnabled &&
                            value['writable'] == true &&
                            !_openCommandStatuses.contains(
                              latest[value['key']?.toString()]?['status'],
                            )
                        ? () => _edit(value)
                        : null,
                  ),
              ],
          ],
        ),
      ),
    );
  }
}

String settingValueLabel(Map<String, dynamic> setting, num newValue) {
  final options = asJsonMaps(setting['options']);
  if (options.isNotEmpty) {
    for (final option in options) {
      if (parseNumber(option['code']) == newValue.toDouble()) {
        return option['label']?.toString() ?? '$newValue';
      }
    }
  }
  final scale = parseNumber(setting['scale']) ?? 1;
  final text = scale < 1
      ? newValue.toStringAsFixed(1).replaceAll('.', ',')
      : newValue.toStringAsFixed(0);
  final unit = setting['unit']?.toString() ?? '';
  return unit.isEmpty ? text : '$text $unit';
}

class SettingEditorDialog extends StatefulWidget {
  const SettingEditorDialog({required this.setting, super.key});

  final Map<String, dynamic> setting;

  @override
  State<SettingEditorDialog> createState() => _SettingEditorDialogState();
}

class _SettingEditorDialogState extends State<SettingEditorDialog> {
  late final List<Map<String, dynamic>> _options;
  late final bool _isOptions;
  late final bool _isOnOff;
  late final double _min;
  late final double _max;
  late final double _step;
  late final bool _decimal;
  late final TextEditingController _controller;
  num? _selected;
  String? _error;

  @override
  void initState() {
    super.initState();
    final setting = widget.setting;
    _options = asJsonMaps(setting['options']);
    _isOptions = _options.isNotEmpty;
    _isOnOff = _isOptions && _onOffSettingKeys.contains(setting['key']);
    final scale = parseNumber(setting['scale']) ?? 1;
    _decimal = scale < 1;
    _min = parseNumber(setting['min']) ?? 0;
    _max = parseNumber(setting['max']) ?? 0;
    _step = parseNumber(setting['step']) ?? scale;
    final current = parseNumber(setting['value']);
    _selected = current;
    _controller = TextEditingController(text: _format(current ?? _min));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String _format(double value) => _decimal
      ? value.toStringAsFixed(1).replaceAll('.', ',')
      : value.toStringAsFixed(0);

  double? _parse() =>
      double.tryParse(_controller.text.trim().replaceAll(',', '.'));

  void _bump(int direction) {
    final current = _parse() ?? _min;
    final next = (current + direction * _step).clamp(_min, _max).toDouble();
    setState(() {
      _error = null;
      _controller.text = _format(next);
    });
  }

  void _submit() {
    if (_isOptions) {
      final selected = _selected;
      if (selected == null) {
        return;
      }
      Navigator.of(context).pop(selected);
      return;
    }
    final value = _parse();
    if (value == null) {
      setState(() => _error = 'Informe um número válido.');
      return;
    }
    if (value < _min - 1e-9 || value > _max + 1e-9) {
      setState(
        () =>
            _error = 'Use um valor entre ${_format(_min)} e ${_format(_max)}.',
      );
      return;
    }
    final steps = (value - _min) / _step;
    if ((steps - steps.round()).abs() > 1e-6) {
      setState(() => _error = 'Use incrementos de ${_format(_step)}.');
      return;
    }
    Navigator.of(context)
        .pop(_decimal ? double.parse(value.toStringAsFixed(1)) : value.round());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final setting = widget.setting;
    final current = parseNumber(setting['value']);
    Map<String, dynamic>? selectedOption;
    for (final option in _options) {
      if (parseNumber(option['code']) == _selected?.toDouble()) {
        selectedOption = option;
      }
    }
    final unit = setting['unit']?.toString() ?? '';
    return AlertDialog(
      title: Text(plainApiText('${setting['label'] ?? setting['key']}')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Atual: ${plainSettingValue(setting).value}',
              style: theme.textTheme.bodySmall,
            ),
            if (plainSettingValue(setting).tag != null)
              Text(
                plainSettingValue(setting).tag!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            const SizedBox(height: 12),
            if (_isOnOff)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(_selected == 1 ? 'Ativado' : 'Desativado'),
                value: _selected == 1,
                onChanged: (value) => setState(() => _selected = value ? 1 : 0),
              )
            else if (_isOptions)
              DropdownButtonFormField<int>(
                key: ValueKey('setting-${setting['key']}'),
                initialValue:
                    _options.any(
                      (option) => parseNumber(option['code']) == current,
                    )
                    ? current?.toInt()
                    : null,
                isExpanded: true,
                // A line as tall as the words need: a choice is never cut (the
                // "dense" field is one line high).
                itemHeight: null,
                isDense: false,
                decoration: const InputDecoration(labelText: 'Novo valor'),
                items: _options.map((option) {
                  return DropdownMenuItem(
                    value: parseNumber(option['code'])?.toInt() ?? 0,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: _OptionText(setting['key']?.toString(), option),
                    ),
                  );
                }).toList(),
                selectedItemBuilder: (context) => _options
                    .map(
                      (option) => Align(
                        alignment: Alignment.centerLeft,
                        child: _OptionText(setting['key']?.toString(), option),
                      ),
                    )
                    .toList(),
                onChanged: (value) => setState(() => _selected = value),
              )
            else ...[
              Row(
                children: [
                  IconButton.outlined(
                    tooltip: 'Diminuir',
                    onPressed: () => _bump(-1),
                    icon: const Icon(Icons.remove),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      textAlign: TextAlign.center,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        suffixText: unit,
                        errorText: _error,
                      ),
                      onChanged: (_) => setState(() => _error = null),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.outlined(
                    tooltip: 'Aumentar',
                    onPressed: () => _bump(1),
                    icon: const Icon(Icons.add),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Entre ${_format(_min)} e ${_format(_max)} $unit, '
                'em passos de ${_format(_step)}.',
                style: theme.textTheme.bodySmall,
              ),
            ],
            if (selectedOption != null && selectedOption['inferred'] == true)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  'Este código foi inferido pelo manual e não foi confirmado '
                  'no equipamento. Confira o resultado no visor do inversor.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: AppTheme.orange,
                  ),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _isOptions && _selected == current ? null : _submit,
          child: const Text('Continuar'),
        ),
      ],
    );
  }
}

/// A choice of a setting: the words in front and, under them, what the
/// inverter calls it ("no inversor: SBU").
class _OptionText extends StatelessWidget {
  const _OptionText(this.settingKey, this.option);

  final String? settingKey;
  final Map<String, dynamic> option;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final plain = plainOption(settingKey, option);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          option['inferred'] == true
              ? '${plain.words} (inferido pelo manual)'
              : plain.words,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        if (plain.tag != null)
          Text(
            plain.tag!,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
      ],
    );
  }
}

class SettingRow extends StatelessWidget {
  const SettingRow({required this.value, this.command, this.onEdit, super.key});

  final Map<String, dynamic> value;
  final Map<String, dynamic>? command;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final program = parseNumber(value['program']);
    final prefix = program == null
        ? ''
        : 'Prog. ${program.toInt().toString().padLeft(2, '0')} · ';
    final note = value['note']?.toString();
    final plain = plainSettingValue(value);
    final status = command?['status']?.toString();
    final statusBadge = switch (status) {
      'pending' => StatusBadge(
        label: 'Aguardando o agente',
        color: AppTheme.orange,
      ),
      'sent' => StatusBadge(
        label: 'Enviado ao inversor',
        color: AppTheme.orange,
      ),
      'applied' => StatusBadge(label: 'Aplicado', color: AppTheme.green),
      'failed' => StatusBadge(
        label: 'Falhou ao aplicar',
        color: theme.colorScheme.error,
      ),
      'expired' => StatusBadge(
        label: 'Expirou sem confirmação',
        color: theme.colorScheme.error,
      ),
      _ => null,
    };
    return InkWell(
      onTap: onEdit,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 5,
                  child: Text(
                    '$prefix${plainApiText('${value['label'] ?? value['key']}')}',
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 4,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        plain.value,
                        textAlign: TextAlign.end,
                        style: theme.textTheme.titleSmall,
                      ),
                      if (plain.tag != null)
                        Text(
                          plain.tag!,
                          textAlign: TextAlign.end,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                if (onEdit != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: Icon(
                      Icons.edit_outlined,
                      size: 16,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
            if (value['verified'] == false ||
                value['active'] == false ||
                statusBadge != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    ?statusBadge,
                    if (value['verified'] == false)
                      StatusBadge(
                        label: 'Não confirmado',
                        color: AppTheme.orange,
                      ),
                    if (value['active'] == false)
                      StatusBadge(
                        label: 'Inativo com a prioridade atual',
                        color: theme.colorScheme.outline,
                      ),
                  ],
                ),
              ),
            if (status == 'failed' && command?['error'] != null)
              Text(
                '${command?['error']}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            if (note != null && note.isNotEmpty)
              Text(
                plainApiText(note),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
