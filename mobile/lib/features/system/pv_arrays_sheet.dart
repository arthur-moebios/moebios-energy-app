import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'registration_form.dart';
import 'registration_widgets.dart';
import 'system_format.dart';
import 'system_style.dart';

/// "Placas": the groups of panels of one inverter, to add, change and remove.
/// What is saved is the whole set, so the list on the screen is what the
/// inverter will have; taking all of them out saves an empty set.
class PvArraysSheet extends ConsumerStatefulWidget {
  const PvArraysSheet({
    required this.plantId,
    required this.inverterId,
    required this.inverterName,
    required this.arrays,
    super.key,
  });

  final int plantId;
  final int inverterId;
  final String inverterName;

  /// `pv_arrays` of the inverter, as the dashboard sent them.
  final List<Map<String, dynamic>> arrays;

  @override
  ConsumerState<PvArraysSheet> createState() => _PvArraysSheetState();
}

/// One group of panels while it is edited: a controller for each field.
class _Group {
  _Group(PvGroupText text, {this.open = false})
    : _controllers = {
        for (final field in PvField.values)
          field: TextEditingController(text: text.of(field)),
      };

  final Map<PvField, TextEditingController> _controllers;
  bool open;
  final touched = <PvField>{};

  /// What the server refused, by field.
  final refused = <PvField, String>{};

  TextEditingController of(PvField field) => _controllers[field]!;

  PvGroupText get text => PvGroupText(
    name: of(PvField.name).text,
    strings: of(PvField.strings).text,
    modules: of(PvField.modules).text,
    watts: of(PvField.watts).text,
    azimuth: of(PvField.azimuth).text,
    tilt: of(PvField.tilt).text,
    sun: of(PvField.sun).text,
  );

  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
  }
}

class _PvArraysSheetState extends ConsumerState<PvArraysSheet>
    with RegistrationSaving {
  final _groups = <_Group>[];
  late final String _initial;
  late final String _opened;

  @override
  int get plantId => widget.plantId;

  @override
  void initState() {
    super.initState();
    final saved = [
      for (final array in widget.arrays) PvGroupText.fromJson(array),
    ];
    _initial = saved.map((group) => group.signature).join('#');
    for (final group in saved) {
      _groups.add(_Group(group));
    }
    if (_groups.isEmpty) {
      _groups.add(_Group(const PvGroupText(), open: true));
    }
    _opened = _signature;
  }

  @override
  void dispose() {
    for (final group in _groups) {
      group.dispose();
    }
    super.dispose();
  }

  List<PvGroupText> get _texts => [for (final group in _groups) group.text];

  String get _signature => _texts.map((g) => g.signature).join('#');

  /// Different from what is saved: there is something to save.
  bool get _dirty => _signature != _initial;

  /// Different from what the sheet opened with: closing would lose something.
  bool get _typed => _signature != _opened;

  bool get _valid => _texts.every((group) => group.isValid);

  /// The first thing keeping Save off, by the name of the field.
  String? get _reason {
    for (var i = 0; i < _groups.length; i++) {
      final errors = _groups[i].text.errors();
      if (errors.isNotEmpty) {
        final title = _titleOf(i);
        return 'Falta preencher ou corrigir: ${errors.keys.first.label} '
            '($title).';
      }
    }
    return _dirty ? null : 'Faça uma alteração para poder salvar.';
  }

  String _titleOf(int index) {
    final name = _groups[index].of(PvField.name).text.trim();
    return name.isEmpty ? 'Grupo ${index + 1}' : name;
  }

  void _touch(_Group group, PvField field) {
    setState(() => group.touched.add(field));
  }

  void _edited(_Group group, PvField field) {
    setState(() {
      group.touched.add(field);
      group.refused.remove(field);
      failure = null;
    });
  }

  String? _errorOf(_Group group, PvField field) =>
      group.refused[field] ??
      (group.touched.contains(field) ? group.text.errors()[field] : null);

  void _add() {
    setState(() {
      for (final group in _groups) {
        group.open = false;
      }
      _groups.add(_Group(const PvGroupText(), open: true));
    });
  }

  Future<void> _remove(int index) async {
    final remove = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remover este grupo de placas?'),
        content: Text(
          '"${_titleOf(index)}" sai da lista. A mudança só vale depois '
          'de salvar.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            key: const ValueKey('pv-confirm-remove'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Remover'),
          ),
        ],
      ),
    );
    if (remove != true || !mounted) {
      return;
    }
    setState(() {
      _groups.removeAt(index).dispose();
      failure = null;
    });
  }

  void _pointTo(_Group group, int degrees) {
    group.of(PvField.azimuth).text = '$degrees';
    _edited(group, PvField.azimuth);
  }

  Future<void> _save() => submitRegistration(
    send: (api) => api.savePvArrays(widget.plantId, widget.inverterId, [
      for (final group in _texts) group.toBody(),
    ]),
    done: 'Placas salvas.',
  );

  @override
  SaveFailure markRefused(SaveFailure found) {
    var marked = 0;
    var message = found.message;
    for (final key in found.keys) {
      final match = RegExp(r'^arrays\.(\d+)\.(\w+)$').firstMatch(key);
      if (match != null) {
        final index = int.parse(match.group(1)!);
        final field = PvField.byKey(match.group(2)!);
        if (field != null && index < _groups.length) {
          _groups[index]
            ..refused[field] = field.refusedMessage
            ..open = true;
          marked++;
        }
      } else if (key == 'arrays') {
        message = 'Use no máximo $maxPvGroups grupos de placas.';
        marked++;
      }
    }
    return marked == 0
        ? const SaveFailure(
            FailureKind.invalid,
            'Os dados não foram aceitos. Confira o que foi digitado.',
          )
        : SaveFailure(FailureKind.invalid, message, keys: found.keys);
  }

  @override
  Widget build(BuildContext context) {
    final texts = _texts;
    final summary = pvSummary(texts);
    final hadGroups = _initial.isNotEmpty;
    return RegistrationFrame(
      title: hadGroups ? 'Alterar placas' : 'Cadastrar placas',
      inverterName: widget.inverterName,
      summary:
          summary ??
          (_groups.isEmpty
              ? 'Nenhum grupo de placas'
              : 'Preencha um grupo para ver o total'),
      summaryHelp:
          'Um grupo é um conjunto de placas iguais, no mesmo lugar '
          'do telhado.',
      saveLabel: 'Salvar placas',
      canSave: _valid && _dirty,
      dirty: _typed,
      saving: saving,
      onSave: _save,
      failure: failure,
      disabledReason: _valid && _dirty ? null : _reason,
      children: [
        if (_groups.isEmpty)
          _EmptyNote(
            hadGroups
                ? 'Sem grupos. Ao salvar assim, as placas deste inversor '
                      'serão apagadas.'
                : 'Nenhum grupo de placas ainda.',
          ),
        for (var i = 0; i < _groups.length; i++) ...[
          _GroupCard(
            key: ValueKey('pv-group-$i'),
            index: i,
            group: _groups[i],
            title: _titleOf(i),
            text: texts[i],
            enabled: !saving,
            errorOf: (field) => _errorOf(_groups[i], field),
            onEdited: (field) => _edited(_groups[i], field),
            onBlur: (field) => _touch(_groups[i], field),
            onToggle: () => setState(() => _groups[i].open = !_groups[i].open),
            onRemove: () => _remove(i),
            onPoint: (degrees) => _pointTo(_groups[i], degrees),
          ),
          const SizedBox(height: 12),
        ],
        if (_groups.length < maxPvGroups)
          OutlinedButton.icon(
            key: const ValueKey('pv-add'),
            onPressed: saving ? null : _add,
            icon: const Icon(Icons.add_rounded),
            label: const Text('Adicionar grupo de placas'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
          )
        else
          _EmptyNote('Você chegou ao limite de $maxPvGroups grupos de placas.'),
      ],
    );
  }
}

class _EmptyNote extends StatelessWidget {
  const _EmptyNote(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 13.5,
        height: 1.45,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );
}

class _GroupCard extends StatelessWidget {
  const _GroupCard({
    required this.index,
    required this.group,
    required this.title,
    required this.text,
    required this.enabled,
    required this.errorOf,
    required this.onEdited,
    required this.onBlur,
    required this.onToggle,
    required this.onRemove,
    required this.onPoint,
    super.key,
  });

  final int index;
  final _Group group;
  final String title;
  final PvGroupText text;
  final bool enabled;
  final String? Function(PvField field) errorOf;
  final ValueChanged<PvField> onEdited;
  final ValueChanged<PvField> onBlur;
  final VoidCallback onToggle;
  final VoidCallback onRemove;
  final ValueChanged<int> onPoint;

  /// "8 placas de 550 W · Norte (0°) · inclinação 20°", or what is missing.
  String _line() {
    if (!text.isValid) {
      return 'Falta preencher ou corrigir os dados deste grupo.';
    }
    final watts = PvField.watts.rule!.read(text.watts)!;
    return '${pluralText(text.panels!, 'placa', 'placas')} de '
        '${shortNumber(watts)} W · '
        '${directionText(PvField.azimuth.rule!.read(text.azimuth)!.round())}'
        ' · inclinação ${text.tilt.trim()}°';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = SystemColors.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final incomplete = !text.isValid;
    final hasRefusal = group.refused.isNotEmpty;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        color: group.open
            ? Colors.transparent
            : colors.inverterSoft.withValues(alpha: 0.5),
        border: Border.all(
          color: hasRefusal
              ? colors.badBorder
              : group.open
              ? colors.inverter.withValues(alpha: 0.55)
              : theme.dividerColor,
          width: group.open || hasRefusal ? 1.4 : 1,
        ),
      ),
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 16,
                    height: 1.3,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _line(),
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.4,
                    color: incomplete ? colors.sunRest.warn : muted,
                  ),
                ),
              ],
            ),
          ),
          if (group.open) ...[
            const SizedBox(height: 14),
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: _fields(context),
            ),
          ],
          Wrap(
            alignment: WrapAlignment.end,
            children: [
              TextButton.icon(
                key: ValueKey('pv-edit-$index'),
                onPressed: enabled ? onToggle : null,
                icon: Icon(
                  group.open ? Icons.check_rounded : Icons.edit_outlined,
                  size: 18,
                ),
                label: Text(group.open ? 'Pronto' : 'Alterar'),
                style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
              ),
              TextButton.icon(
                key: ValueKey('pv-remove-$index'),
                onPressed: enabled ? onRemove : null,
                icon: const Icon(Icons.delete_outline_rounded, size: 18),
                label: const Text('Remover'),
                style: TextButton.styleFrom(
                  foregroundColor: theme.colorScheme.error,
                  minimumSize: const Size(0, 44),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _fields(BuildContext context) {
    RegField field(
      PvField which, {
      required String help,
      String? hint,
      String? unit,
      bool numeric = true,
      bool last = false,
    }) => RegField(
      key: ValueKey('pv-field-$index-${which.key}'),
      controller: group.of(which),
      label: which == PvField.watts
          ? 'Potência de cada placa (W)'
          : which == PvField.tilt
          ? 'Inclinação (graus)'
          : which == PvField.sun
          ? 'Horas de sol por dia'
          : which == PvField.azimuth
          ? 'Direção em graus'
          : which.label,
      help: help,
      hint: hint,
      unit: unit,
      numeric: numeric,
      enabled: enabled,
      last: last,
      error: errorOf(which),
      onChanged: (_) => onEdited(which),
      onBlur: () => onBlur(which),
    );

    final degrees = PvField.azimuth.rule!.read(text.azimuth);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        field(
          PvField.name,
          help: 'Um nome para você reconhecer o grupo.',
          hint: 'Ex.: Telhado principal',
          numeric: false,
        ),
        field(
          PvField.strings,
          help:
              'Fileira é um conjunto de placas ligadas em sequência. '
              '2 fileiras de 4 placas dão 8 placas.',
          hint: 'Ex.: 2',
        ),
        field(
          PvField.modules,
          help: 'Quantas placas há em cada fileira.',
          hint: 'Ex.: 4',
        ),
        field(
          PvField.watts,
          help: 'Está escrito na etiqueta atrás da placa.',
          hint: 'Ex.: 550',
          unit: 'W',
        ),
        const Padding(
          padding: EdgeInsets.only(bottom: 8),
          child: Text(
            'Direção para onde as placas apontam',
            style: TextStyle(
              fontSize: 14.5,
              height: 1.3,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final point in compassPoints)
              ChoiceChip(
                key: ValueKey('pv-point-$index-${point.degrees}'),
                label: Text(point.label),
                selected: degrees == point.degrees,
                onSelected: enabled ? (_) => onPoint(point.degrees) : null,
              ),
          ],
        ),
        const SizedBox(height: 12),
        field(
          PvField.azimuth,
          help: 'Ou digite os graus: 0 é Norte, 90 Leste, 180 Sul, 270 Oeste.',
          hint: 'Ex.: 0',
          unit: '°',
        ),
        field(
          PvField.tilt,
          help: '0 é a placa deitada, 90 é em pé.',
          hint: 'Ex.: 20',
          unit: '°',
        ),
        field(
          PvField.sun,
          help:
              'Quantas horas de sol forte o local recebe por dia. '
              'Em boa parte do Brasil, de 4 a 6.',
          hint: 'Ex.: 4,5',
          unit: 'h',
          last: true,
        ),
      ],
    );
  }
}
