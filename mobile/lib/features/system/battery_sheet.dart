import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'registration_form.dart';
import 'registration_widgets.dart';
import 'system_format.dart';
import 'system_style.dart';

/// "Bateria": the batteries of one inverter. The essentials come first (the
/// model, how many, the voltage and capacity of each, how much can be used);
/// what only an installer knows is in a block that starts shut.
class BatterySheet extends ConsumerStatefulWidget {
  const BatterySheet({
    required this.plantId,
    required this.inverterId,
    required this.inverterName,
    required this.config,
    required this.models,
    super.key,
  });

  final int plantId;
  final int inverterId;
  final String inverterName;

  /// `battery_config` of the inverter, null when none is registered.
  final Map<String, dynamic>? config;

  /// The battery models of the list (`equipment_catalog`).
  final List<BatteryModelOption> models;

  @override
  ConsumerState<BatterySheet> createState() => _BatterySheetState();
}

class _BatterySheetState extends ConsumerState<BatterySheet>
    with RegistrationSaving {
  late final Map<BatteryField, TextEditingController> _controllers;
  late final BatteryText? _stored;
  late final String _opened;
  late final List<BatteryModelOption> _options;
  int? _catalogId;
  bool _installerOpen = false;

  /// The wiring was refused at Save for not adding up to the batteries: series
  /// and parallel are marked, and the sentence is shown, until it does.
  bool _mismatchShown = false;

  /// The wiring is the common one (1 in series, the rest side by side) and the
  /// person has not set series or parallel by hand: parallel follows how many
  /// batteries there are.
  bool _followQuantity = true;

  /// The wiring when the sheet opened was the common one, or none was
  /// registered.
  late final bool _commonWiring;
  final _touched = <BatteryField>{};
  final _refused = <BatteryField, String>{};

  @override
  int get plantId => widget.plantId;

  @override
  void initState() {
    super.initState();
    final config = widget.config;
    final start = config == null
        ? BatteryText.starting(widget.inverterId)
        : BatteryText.fromConfig(config, inverterId: widget.inverterId);
    // What is stored (no common values filled in) tells whether there is
    // something to save; what the sheet opened with, whether closing loses
    // something.
    _stored = config == null
        ? null
        : BatteryText.fromConfig(
            config,
            inverterId: widget.inverterId,
            defaults: false,
          );
    _opened = start.signature;
    _commonWiring =
        start.series.trim() == '1' &&
        start.parallel.trim() == start.quantity.trim();
    _followQuantity = _commonWiring;
    _catalogId = start.catalogId;
    _controllers = {
      for (final field in BatteryField.values)
        if (field != BatteryField.catalog)
          field: TextEditingController(text: start.of(field)),
    };
    // A model the config points to but the list does not hold stays chosen.
    _options = [
      if (start.catalogId != null &&
          !widget.models.any((option) => option.id == start.catalogId))
        BatteryModelOption(
          id: start.catalogId!,
          manufacturer: '',
          model: start.model,
        ),
      ...widget.models,
    ];
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  TextEditingController _c(BatteryField field) => _controllers[field]!;

  BatteryText get _text => BatteryText(
    catalogId: _catalogId,
    model: _c(BatteryField.model).text,
    quantity: _c(BatteryField.quantity).text,
    voltage: _c(BatteryField.voltage).text,
    capacity: _c(BatteryField.capacity).text,
    usable: _c(BatteryField.usable).text,
    series: _c(BatteryField.series).text,
    parallel: _c(BatteryField.parallel).text,
    bus: _c(BatteryField.bus).text,
    operatorCharge: _c(BatteryField.operatorCharge).text,
    minimumCharge: _c(BatteryField.minimumCharge).text,
    health: _c(BatteryField.health).text,
    effectiveKwh: _c(BatteryField.effectiveKwh).text,
    dischargeEfficiency: _c(BatteryField.dischargeEfficiency).text,
    chargeEfficiency: _c(BatteryField.chargeEfficiency).text,
    inverterToHouse: _c(BatteryField.inverterToHouse).text,
    houseToBattery: _c(BatteryField.houseToBattery).text,
  );

  BatteryModelOption? get _selected {
    for (final option in _options) {
      if (option.id == _catalogId) {
        return option;
      }
    }
    return null;
  }

  bool get _valid => _text.isValid;

  /// Different from what is stored: there is something to save.
  bool get _dirty {
    final stored = _stored;
    return stored == null || _text.signature != stored.signature;
  }

  /// Different from what the sheet opened with: closing would lose something.
  bool get _typed => _text.signature != _opened;

  String? get _reason {
    final errors = _text.errors();
    if (errors.isNotEmpty) {
      return 'Falta preencher ou corrigir: ${errors.keys.first.label}.';
    }
    return _dirty ? null : 'Faça uma alteração para poder salvar.';
  }

  void _edited(BatteryField field) {
    setState(() {
      _touched.add(field);
      _refused.remove(field);
      if (field == BatteryField.series || field == BatteryField.parallel) {
        // Set by hand: from now on the parallel is the person's.
        _followQuantity = false;
        _refused.remove(BatteryField.series);
        _refused.remove(BatteryField.parallel);
      } else if (field == BatteryField.quantity && _followQuantity) {
        _c(BatteryField.parallel).text = _c(BatteryField.quantity).text;
        _refused.remove(BatteryField.parallel);
      }
      if (_mismatchShown) {
        // The wiring was said not to add up: the marks and the sentence follow
        // what is typed, and go away when it adds up. While a number cannot be
        // read yet (half typed) they stay as they are.
        final addsUp = _text.wiringAddsUp;
        if (addsUp == true) {
          _mismatchShown = false;
          failure = null;
        } else if (addsUp == false) {
          failure = SaveFailure(FailureKind.invalid, _text.wiringMismatch!);
        }
      } else {
        failure = null;
      }
    });
  }

  void _touch(BatteryField field) => setState(() => _touched.add(field));

  String? _errorOf(BatteryField field) =>
      _refused[field] ??
      (_mismatchShown &&
              (field == BatteryField.series || field == BatteryField.parallel)
          ? 'Confira com a quantidade de baterias.'
          : null) ??
      (_touched.contains(field) ? _text.errors()[field] : null);

  /// Chooses a model of the list (or null for another one). The list's own
  /// voltage and capacity replace what was typed, and the use is held to what
  /// the maker allows, as the site does.
  void _pick(BatteryModelOption? option) {
    setState(() {
      _catalogId = option?.id;
      _refused.remove(BatteryField.catalog);
      if (!_mismatchShown) {
        failure = null;
      }
      if (option == null) {
        return;
      }
      _c(BatteryField.model).text = option.model;
      if (option.voltage != null) {
        _c(BatteryField.voltage).text = plainNumberText(option.voltage!);
      }
      if (option.capacity != null) {
        _c(BatteryField.capacity).text = plainNumberText(option.capacity!);
      }
      final top = option.maxUsablePercent;
      final typed = BatteryField.usable.rule!.read(
        _c(BatteryField.usable).text,
      );
      if (top != null && typed != null && typed > top) {
        _c(BatteryField.usable).text = plainNumberText(top);
      }
    });
  }

  Future<void> _save() async {
    // A wiring that does not add up to the batteries is not sent: the server
    // would take it and then call the whole wiring wrong.
    final mismatch = _text.wiringMismatch;
    if (mismatch != null) {
      setState(() {
        _installerOpen = true;
        _mismatchShown = true;
        failure = SaveFailure(FailureKind.invalid, mismatch);
      });
      return;
    }
    await submitRegistration(
      send: (api) => api.saveBatteryConfig(
        widget.plantId,
        widget.inverterId,
        _text.toBody(_stored),
      ),
      done: 'Bateria salva.',
      notice: (response) => savedBatteryNotice(
        response['topology_validation'],
        fromList: _catalogId != null,
      ),
      messageOnlyKey: BatteryField.catalog.key,
    );
  }

  @override
  SaveFailure markRefused(SaveFailure found) {
    var marked = 0;
    for (final key in found.keys) {
      final field = BatteryField.byKey(key);
      if (field != null) {
        _refused[field] = field.refusedMessage;
        if (field.forInstaller) {
          _installerOpen = true;
        }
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
    final selected = _selected;
    final locksVoltage = selected?.voltage != null;
    final locksCapacity = selected?.capacity != null;
    final other = _catalogId == null;
    final top = selected?.maxUsablePercent;
    final typedUsable = BatteryField.usable.rule!.read(text.usable);

    RegField field(
      BatteryField which, {
      required String label,
      required String help,
      String? hint,
      String? unit,
      bool numeric = true,
      bool locked = false,
      String? note,
      bool last = false,
    }) => RegField(
      key: ValueKey('battery-field-${which.key}'),
      controller: _c(which),
      label: label,
      help: help,
      hint: hint,
      unit: unit,
      numeric: numeric,
      enabled: !saving,
      locked: locked,
      note: note,
      last: last,
      error: _errorOf(which),
      onChanged: (_) => _edited(which),
      onBlur: () => _touch(which),
    );

    final showChooser = widget.models.isNotEmpty || _catalogId != null;
    return RegistrationFrame(
      title: widget.config == null ? 'Cadastrar bateria' : 'Alterar bateria',
      inverterName: widget.inverterName,
      summary: batterySummary(text) ?? 'Preencha os dados para ver o total',
      summaryNote: batteryUsableLine(text),
      saveLabel: 'Salvar bateria',
      canSave: _valid && _dirty,
      dirty: _typed,
      saving: saving,
      onSave: _save,
      failure: failure,
      disabledReason: _valid && _dirty ? null : _reason,
      children: [
        if (showChooser) ...[
          const RegHeading(
            'Modelo da bateria',
            help: 'Escolha na lista. Se a sua não estiver, use Outro modelo.',
          ),
          for (final option in _options)
            _ModelTile(
              key: ValueKey('battery-model-${option.id}'),
              title: option.title,
              detail: _detail(option),
              selected: _catalogId == option.id,
              enabled: !saving,
              onTap: () => _pick(option),
            ),
          _ModelTile(
            key: const ValueKey('battery-model-other'),
            title: 'Outro modelo',
            detail: 'Digite o nome e os dados que estão na etiqueta.',
            selected: other,
            enabled: !saving,
            onTap: () => _pick(null),
          ),
          if (_errorOf(BatteryField.catalog) case final problem?)
            Padding(
              padding: const EdgeInsets.only(left: 4, top: 2),
              child: Text(
                problem,
                key: const ValueKey('battery-catalog-error'),
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.4,
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            ),
          const SizedBox(height: 18),
        ],
        if (other)
          field(
            BatteryField.model,
            label: 'Nome do modelo',
            help: 'Como está escrito na etiqueta da bateria.',
            hint: 'Ex.: Lítio 48 V 100 Ah',
            numeric: false,
          ),
        field(
          BatteryField.quantity,
          label: 'Quantas baterias',
          help: 'Quantas baterias iguais estão ligadas a este inversor.',
          hint: 'Ex.: 2',
        ),
        field(
          BatteryField.voltage,
          label: 'Tensão de cada bateria (V)',
          help: 'Está na etiqueta da bateria.',
          hint: 'Ex.: 51,2',
          unit: 'V',
          locked: locksVoltage,
          note: locksVoltage ? 'Vem do modelo escolhido.' : null,
        ),
        field(
          BatteryField.capacity,
          label: 'Capacidade de cada bateria (Ah)',
          help: 'Também está na etiqueta.',
          hint: 'Ex.: 100',
          unit: 'Ah',
          locked: locksCapacity,
          note: locksCapacity ? 'Vem do modelo escolhido.' : null,
        ),
        field(
          BatteryField.usable,
          label: 'Quanto dá para usar da bateria (%)',
          help: 'Parte da carga que pode ser gasta sem prejudicar a bateria.',
          hint: 'Ex.: 90',
          unit: '%',
          note: top == null
              ? null
              : typedUsable != null && typedUsable > top
              ? 'Este modelo aceita no máximo ${plainNumberText(top)}%. '
                    'O sistema vai usar ${plainNumberText(top)}%.'
              : 'Para este modelo, o fabricante indica até '
                    '${plainNumberText(top)}%.',
        ),
        RegCollapsible(
          key: const ValueKey('battery-installer'),
          title: 'Para o instalador',
          subtitle: _commonWiring
              ? 'Já vem preenchido para baterias ligadas lado a lado. '
                    'Mude só se o instalador pedir.'
              : 'Já vem preenchido com a ligação cadastrada. '
                    'Mude só se o instalador pedir.',
          // Said once there is something to look at in it: a field the person
          // touched that is wrong, or one the server or the check refused.
          attention:
              _touched.any(
                    (f) => f.forInstaller && text.errors().containsKey(f),
                  ) ||
                  _mismatchShown ||
                  _refused.keys.any((f) => f.forInstaller)
              ? 'Há campos para preencher ou corrigir aqui.'
              : null,
          open: _installerOpen,
          onToggle: () => setState(() => _installerOpen = !_installerOpen),
          children: [
            const SizedBox(height: 8),
            field(
              BatteryField.series,
              label: 'Baterias ligadas em série',
              help:
                  'Quantas baterias ficam uma depois da outra, somando a '
                  'tensão. Se todas estão lado a lado, é 1.',
              hint: 'Ex.: 1',
            ),
            field(
              BatteryField.parallel,
              label: 'Grupos ligados lado a lado (em paralelo)',
              help:
                  'Quantos conjuntos iguais ficam lado a lado, somando a '
                  'capacidade. Série × paralelo tem de dar a quantidade de '
                  'baterias.',
              hint: 'Ex.: 2',
            ),
            field(
              BatteryField.bus,
              label:
                  'Identificação da ligação em corrente contínua '
                  '(barramento)',
              help:
                  'Nome da barra ou do cabo que liga as baterias a este '
                  'inversor. Cada inversor deve ter o seu.',
              hint: 'Ex.: banco A',
              numeric: false,
            ),
            field(
              BatteryField.operatorCharge,
              label: 'Carga atual, se você souber (%)',
              help: 'Deixe vazio se não souber.',
              hint: 'Ex.: 80',
              unit: '%',
            ),
            field(
              BatteryField.minimumCharge,
              label: 'Reserva mínima (%)',
              help:
                  'Carga que você quer guardar para quedas de energia. '
                  'Opcional.',
              hint: 'Ex.: 20',
              unit: '%',
            ),
            field(
              BatteryField.health,
              label: 'Saúde da bateria (%)',
              help: '100 é bateria nova. Opcional.',
              hint: 'Ex.: 97',
              unit: '%',
            ),
            field(
              BatteryField.effectiveKwh,
              label: 'Energia que a bateria entrega hoje (kWh)',
              help: 'Se você mediu ou souber. Opcional.',
              hint: 'Ex.: 9,5',
              unit: 'kWh',
            ),
            field(
              BatteryField.dischargeEfficiency,
              label: 'Rendimento ao descarregar (%)',
              help:
                  'Quanto da energia guardada chega à casa, sem se perder. '
                  'Opcional.',
              hint: 'Ex.: 95',
              unit: '%',
            ),
            field(
              BatteryField.chargeEfficiency,
              label: 'Rendimento ao carregar (%)',
              help: 'Quanto da energia que entra fica guardada. Opcional.',
              hint: 'Ex.: 95',
              unit: '%',
            ),
            field(
              BatteryField.inverterToHouse,
              label: 'Rendimento do inversor, da bateria para a casa (%)',
              help: 'Parte da energia que passa pelo inversor sem se perder.',
              hint: 'Ex.: 90',
              unit: '%',
            ),
            field(
              BatteryField.houseToBattery,
              label: 'Rendimento do inversor, ao carregar a bateria (%)',
              help: 'Parte da energia que passa pelo inversor sem se perder.',
              hint: 'Ex.: 90',
              unit: '%',
              last: true,
            ),
          ],
        ),
      ],
    );
  }

  String _detail(BatteryModelOption option) {
    final parts = [
      if (option.voltage != null && option.capacity != null)
        '${plainNumberText(option.voltage!)} V · '
            '${plainNumberText(option.capacity!)} Ah por bateria'
      else if (option.voltage != null)
        '${plainNumberText(option.voltage!)} V por bateria',
    ];
    return parts.isEmpty ? 'Modelo da lista.' : parts.join(' · ');
  }
}

/// One choice of the model list: a box that says which is the chosen one.
class _ModelTile extends StatelessWidget {
  const _ModelTile({
    required this.title,
    required this.detail,
    required this.selected,
    required this.enabled,
    required this.onTap,
    super.key,
  });

  final String title;
  final String detail;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = SystemColors.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Semantics(
        button: true,
        selected: selected,
        inMutuallyExclusiveGroup: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: enabled ? onTap : null,
          child: Container(
            constraints: const BoxConstraints(minHeight: 56),
            padding: const EdgeInsets.fromLTRB(12, 10, 14, 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              color: selected ? colors.inverterSoft : Colors.transparent,
              border: Border.all(
                color: selected
                    ? colors.inverter.withValues(alpha: 0.7)
                    : theme.dividerColor,
                width: selected ? 1.6 : 1,
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Icon(
                    selected
                        ? Icons.radio_button_checked_rounded
                        : Icons.radio_button_unchecked_rounded,
                    size: 22,
                    color: selected ? colors.inverter : muted,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 15,
                          height: 1.3,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        detail,
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.4,
                          color: muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
