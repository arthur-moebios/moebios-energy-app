import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'registration_form.dart';
import 'registration_widgets.dart';

/// "Nome e modelo": what the inverter is called in the app and which model it
/// is. Both are always sent: what is left empty is saved as empty.
class IdentitySheet extends ConsumerStatefulWidget {
  const IdentitySheet({
    required this.plantId,
    required this.inverterId,
    required this.inverterName,
    required this.originalName,
    required this.inverter,
    super.key,
  });

  final int plantId;
  final int inverterId;

  /// What the inverter is called now (the nickname, else its own name).
  final String inverterName;

  /// The name it came with, shown when the nickname is left empty.
  final String originalName;
  final Map<String, dynamic> inverter;

  @override
  ConsumerState<IdentitySheet> createState() => _IdentitySheetState();
}

class _IdentitySheetState extends ConsumerState<IdentitySheet>
    with RegistrationSaving {
  late final TextEditingController _nickname;
  late final TextEditingController _model;
  late final String _initial;
  final _touched = <IdentityField>{};
  final _refused = <IdentityField, String>{};

  @override
  int get plantId => widget.plantId;

  @override
  void initState() {
    super.initState();
    final start = IdentityText.fromInverter(widget.inverter);
    _initial = start.signature;
    _nickname = TextEditingController(text: start.nickname);
    _model = TextEditingController(text: start.model);
  }

  @override
  void dispose() {
    _nickname.dispose();
    _model.dispose();
    super.dispose();
  }

  IdentityText get _text =>
      IdentityText(nickname: _nickname.text, model: _model.text);

  bool get _valid => _text.isValid;

  bool get _dirty => _text.signature != _initial;

  void _edited(IdentityField field) {
    setState(() {
      _touched.add(field);
      _refused.remove(field);
      failure = null;
    });
  }

  String? _errorOf(IdentityField field) =>
      _refused[field] ??
      (_touched.contains(field) ? _text.errors()[field] : null);

  Future<void> _save() => submitRegistration(
    send: (api) => api.saveInverterIdentity(
      widget.plantId,
      widget.inverterId,
      nickname: _text.toBody()['nickname']! as String,
      model: _text.toBody()['model']! as String,
    ),
    done: 'Nome e modelo salvos.',
  );

  @override
  SaveFailure markRefused(SaveFailure found) {
    var marked = 0;
    for (final key in found.keys) {
      final field = IdentityField.byKey(key);
      if (field != null) {
        _refused[field] = field.refusedMessage;
        marked++;
      }
    }
    return marked == 0
        ? const SaveFailure(
            FailureKind.invalid,
            'Os dados não foram aceitos. Confira o que foi digitado.',
          )
        : found;
  }

  @override
  Widget build(BuildContext context) {
    final text = _text;
    final shown = text.nickname.trim().isEmpty
        ? widget.originalName
        : text.nickname.trim();
    final model = text.model.trim();
    return RegistrationFrame(
      title: 'Nome e modelo',
      inverterName: widget.inverterName,
      summary: 'Vai aparecer como: $shown',
      summaryNote: model.isEmpty ? 'Modelo não informado.' : model,
      saveLabel: 'Salvar nome e modelo',
      canSave: _valid && _dirty,
      dirty: _dirty,
      saving: saving,
      onSave: _save,
      failure: failure,
      disabledReason: _valid && _dirty
          ? null
          : _valid
          ? 'Faça uma alteração para poder salvar.'
          : 'Falta corrigir: ${_text.errors().keys.first.label}.',
      fullHeight: false,
      children: [
        RegField(
          key: const ValueKey('identity-nickname'),
          controller: _nickname,
          label: 'Nome do inversor',
          help:
              'Como ele aparece no app, por exemplo Casa da praia. '
              'Se deixar vazio, aparece "${widget.originalName}".',
          hint: 'Ex.: Casa da praia',
          numeric: false,
          enabled: !saving,
          error: _errorOf(IdentityField.nickname),
          onChanged: (_) => _edited(IdentityField.nickname),
          onBlur: () => setState(() => _touched.add(IdentityField.nickname)),
        ),
        RegField(
          key: const ValueKey('identity-model'),
          controller: _model,
          label: 'Modelo do inversor',
          help: 'Está na etiqueta do inversor.',
          hint: 'Ex.: Felicity IVEM5048-LV',
          numeric: false,
          enabled: !saving,
          last: true,
          error: _errorOf(IdentityField.model),
          onChanged: (_) => _edited(IdentityField.model),
          onBlur: () => setState(() => _touched.add(IdentityField.model)),
        ),
      ],
    );
  }
}
