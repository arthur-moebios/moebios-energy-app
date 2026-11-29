import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../common/sun_rest_style.dart';
import 'whatif_controller.dart';
import 'whatif_models.dart';

/// What can be changed in "Simular um dia": the shortcuts, the grid failure,
/// the batteries and the panels to add, the consumption and, folded, the sky,
/// the way the inverter works, the day used as the base and the panels already
/// owned. Every limit, step, label and choice comes from the server's
/// `options`; the app invents none (the four hours a grid failure lasts when
/// only its hour is chosen apart).
class WhatIfControls extends StatelessWidget {
  const WhatIfControls({
    required this.options,
    required this.params,
    required this.controller,
    required this.panelsConnected,
    super.key,
  });

  final WhatIfOptions options;
  final WhatIfParams params;
  final WhatIfController controller;

  /// What the box of the panels already owned shows now: what was chosen, or
  /// else what the server used.
  final bool panelsConnected;

  @override
  Widget build(BuildContext context) {
    final colors = SunRestColors.of(context);
    final o = options;
    final label = Theme.of(context).textTheme.bodyMedium?.copyWith(
      fontSize: 13,
      fontWeight: FontWeight.w700,
      color: colors.ink,
    );
    final help = Theme.of(context).textTheme.bodySmall
        ?.copyWith(fontSize: 11.5, color: colors.muted);
    final batteriesFull = o.extraBatteries.max < 1;
    final batteriesHelp = batteriesFull
        ? 'Não cabe mais nenhuma bateria neste inversor.'
        : o.extraBatteriesLabel;
    // A mode that is no longer in the list (the inverter changed its own, say)
    // is "Como está hoje".
    final modeChoices = [for (final m in o.modes.where((m) => !m.current)) m];
    final modeValue = modeChoices.any((m) => m.code == params.mode)
        ? params.mode!
        : 'current';
    final modeInfo = o.modes
        .where(
          (m) => m.code == (modeValue == 'current' ? o.modeCurrent : modeValue),
        )
        .firstOrNull;
    final modeNote = modeInfo == null
        ? o.modeHelp
        : '${modeInfo.label}: ${modeInfo.text}${modeValue == 'current' && !o.modeKnown ? ' (não deu para confirmar o modo atual do inversor)' : ''}';
    final skyValue = params.sky ?? o.skyDefault;
    final skyChoice = o.skyChoices
        .where((c) => c.value == skyValue)
        .firstOrNull;
    final dayValue = params.baseDay ?? 'typical';
    return Column(
      key: const ValueKey('whatif-controls'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        _Presets(options: o, params: params, controller: controller),
        _Group(
          title: 'Se a rede cair',
          label: label,
          child: _OutagePair(
            options: o,
            params: params,
            controller: controller,
          ),
        ),
        _Group(
          title: 'Baterias a mais',
          label: label,
          help: batteriesHelp,
          helpStyle: help,
          child: _Stepper(
            fieldKey: 'whatif-extra-batteries',
            semanticsLabel: 'Baterias a mais',
            lessLabel: 'Uma bateria a menos',
            moreLabel: 'Uma bateria a mais',
            value: params.extraBatteries,
            limit: o.extraBatteries,
            enabled: !batteriesFull,
            onChanged: controller.setExtraBatteries,
          ),
        ),
        _Group(
          title: 'Placas a mais',
          label: label,
          help: o.extraPanelsLabel,
          helpStyle: help,
          child: _Stepper(
            fieldKey: 'whatif-extra-panels',
            semanticsLabel: 'Placas a mais',
            lessLabel: 'Uma placa a menos',
            moreLabel: 'Uma placa a mais',
            value: params.extraPanels,
            limit: o.extraPanels,
            onChanged: controller.setExtraPanels,
          ),
        ),
        _ConsumptionGroup(
          options: o,
          params: params,
          controller: controller,
          label: label,
          help: help,
        ),
        const SizedBox(height: 6),
        _MoreOptions(
          children: [
            _Group(
              title: 'Como estará o céu',
              label: label,
              help: skyChoice?.note,
              helpStyle: help,
              child: _Select<String>(
                fieldKey: 'whatif-sky',
                semanticsLabel: 'Como estará o céu',
                value: o.skyChoices.any((c) => c.value == skyValue)
                    ? skyValue
                    : null,
                items: [
                  for (final c in o.skyChoices)
                    (
                      c.value,
                      c.available ? c.label : '${c.label} (indisponível)',
                      c.available,
                    ),
                ],
                onChanged: controller.chooseSky,
              ),
            ),
            _Group(
              title: o.modeLabel,
              label: label,
              help: modeNote,
              helpStyle: help,
              child: _Select<String>(
                fieldKey: 'whatif-mode',
                semanticsLabel: o.modeLabel,
                value: modeValue,
                items: [
                  ('current', 'Como está hoje', true),
                  for (final m in modeChoices) (m.code, m.label, true),
                ],
                onChanged: (value) =>
                    controller.chooseMode(value == 'current' ? null : value),
              ),
            ),
            _Group(
              title: 'Dia usado como base',
              label: label,
              child: _Select<String>(
                fieldKey: 'whatif-base-day',
                semanticsLabel: 'Dia usado como base',
                value: o.baseDays.any((c) => c.value == dayValue)
                    ? dayValue
                    : null,
                items: [
                  for (final c in o.baseDays) (c.value, c.label, c.available),
                ],
                onChanged: controller.chooseBaseDay,
              ),
            ),
            if (o.panelsApplicable)
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: _CheckBox(
                  value: panelsConnected,
                  title: o.panelsLabel,
                  help: o.panelsHelp,
                  onChanged: controller.setPanelsConnected,
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// A label, the control, and a line of help under it.
class _Group extends StatelessWidget {
  const _Group({
    required this.title,
    required this.child,
    this.label,
    this.help,
    this.helpStyle,
  });

  final String title;
  final Widget child;
  final TextStyle? label;
  final String? help;
  final TextStyle? helpStyle;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: label),
        const SizedBox(height: 6),
        child,
        if (help != null && help!.isNotEmpty) ...[
          const SizedBox(height: 5),
          Text(help!, style: helpStyle),
        ],
      ],
    ),
  );
}

// ---------------------------------------------------------------- shortcuts

/// The shortcuts: chips that turn a few controls on and off together, a grid
/// of two on a phone.
class _Presets extends StatelessWidget {
  const _Presets({
    required this.options,
    required this.params,
    required this.controller,
  });

  final WhatIfOptions options;
  final WhatIfParams params;
  final WhatIfController controller;

  @override
  Widget build(BuildContext context) {
    Widget chip(WhatIfPreset preset) => _PresetChip(
      key: ValueKey('whatif-preset-${preset.id}'),
      label: preset.label,
      on: preset.isOn(params),
      enabled: preset.fits(options),
      onTap: () => controller.togglePreset(preset.id),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 560) {
          return Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [for (final preset in whatIfPresets) chip(preset)],
          );
        }
        final rows = <Widget>[chip(whatIfPresets.first)];
        final rest = whatIfPresets.skip(1).toList();
        for (var i = 0; i < rest.length; i += 2) {
          rows.add(
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: chip(rest[i])),
                  const SizedBox(width: 8),
                  Expanded(
                    child: i + 1 < rest.length
                        ? chip(rest[i + 1])
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, row) in rows.indexed) ...[
              if (i > 0) const SizedBox(height: 8),
              row,
            ],
          ],
        );
      },
    );
  }
}

class _PresetChip extends StatelessWidget {
  const _PresetChip({
    required this.label,
    required this.on,
    required this.enabled,
    required this.onTap,
    super.key,
  });

  final String label;
  final bool on;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = SunRestColors.of(context);
    final ink = on ? scheme.primary : colors.ink;
    return Semantics(
      button: true,
      selected: on,
      enabled: enabled,
      label: label,
      onTap: enabled ? onTap : null,
      child: ExcludeSemantics(
        child: Opacity(
          opacity: enabled ? 1 : 0.45,
          child: Material(
            color: on ? scheme.primary.withValues(alpha: 0.12) : colors.soft,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
              side: BorderSide(color: on ? scheme.primary : colors.rule),
            ),
            child: InkWell(
              customBorder: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
              ),
              onTap: enabled ? onTap : null,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  child: Center(
                    widthFactor: 1,
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.25,
                        fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                        color: ink,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------- grid failure

/// "A rede cai às" (no failure, or an hour) and "e fica fora por (horas)": side
/// by side when there is room, one under the other when there is not.
class _OutagePair extends StatelessWidget {
  const _OutagePair({
    required this.options,
    required this.params,
    required this.controller,
  });

  final WhatIfOptions options;
  final WhatIfParams params;
  final WhatIfController controller;

  @override
  Widget build(BuildContext context) {
    final colors = SunRestColors.of(context);
    final sub = Theme.of(context).textTheme.bodySmall
        ?.copyWith(fontSize: 12.5, color: colors.muted);
    final o = options;
    final hasStart = params.outageStartHour != null;
    final hours = [
      for (
        var h = o.outageStart.min;
        h <= o.outageStart.max;
        h += o.outageStart.step
      )
        h,
    ];
    final start = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(o.outageStartLabel, style: sub),
        const SizedBox(height: 5),
        _Select<int>(
          fieldKey: 'whatif-outage-start',
          semanticsLabel: o.outageStartLabel,
          value: params.outageStartHour ?? -1,
          items: [
            (-1, 'Sem queda', true),
            for (final h in hours) (h, '${h}h', true),
          ],
          onChanged: (value) =>
              controller.setOutageStart(value < 0 ? null : value),
        ),
      ],
    );
    final duration = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text.rich(
          TextSpan(
            text: o.outageHoursLabel,
            children: [
              TextSpan(text: ' (horas)', style: sub?.copyWith(fontSize: 11.5)),
            ],
          ),
          style: sub,
        ),
        const SizedBox(height: 5),
        _Stepper(
          fieldKey: 'whatif-outage-hours',
          semanticsLabel: 'Duração da queda, em horas',
          lessLabel: 'Uma hora a menos',
          moreLabel: 'Uma hora a mais',
          value: params.outageHours ?? o.outageHours.min,
          limit: o.outageHours,
          enabled: hasStart,
          blank: !hasStart,
          onChanged: controller.setOutageHours,
        ),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(1);
        if (constraints.maxWidth >= 300 && scale <= 1.2) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: start),
              const SizedBox(width: 10),
              Expanded(child: duration),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [start, const SizedBox(height: 12), duration],
        );
      },
    );
  }
}

// ------------------------------------------------------------- the controls

/// "−", a number you can type and "+": 48 dp each, the number kept inside the
/// limits of the server.
class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.fieldKey,
    required this.semanticsLabel,
    required this.lessLabel,
    required this.moreLabel,
    required this.value,
    required this.limit,
    required this.onChanged,
    this.enabled = true,
    this.blank = false,
  });

  final String fieldKey;
  final String semanticsLabel;
  final String lessLabel;
  final String moreLabel;
  final int value;
  final WhatIfLimit limit;
  final bool enabled;

  /// Shows no number (the grid does not fail, so there is no duration).
  final bool blank;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    Widget button(String key, String text, String label, int delta) => SizedBox(
      width: 48,
      height: 48,
      child: OutlinedButton(
        key: ValueKey('$fieldKey-$key'),
        onPressed: !enabled
            ? null
            : () => onChanged(limit.clamp(value + delta * limit.step)),
        style: OutlinedButton.styleFrom(
          padding: EdgeInsets.zero,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        child: Semantics(
          label: label,
          child: ExcludeSemantics(
            child: Text(text, style: const TextStyle(fontSize: 22)),
          ),
        ),
      ),
    );
    return Row(
      children: [
        button('less', '−', lessLabel, -1),
        const SizedBox(width: 6),
        Expanded(
          child: _NumberField(
            key: ValueKey(fieldKey),
            semanticsLabel: semanticsLabel,
            value: value,
            blank: blank,
            enabled: enabled,
            limit: limit,
            onChanged: onChanged,
          ),
        ),
        const SizedBox(width: 6),
        button('more', '+', moreLabel, 1),
      ],
    );
  }
}

/// A whole number typed with the keyboard. What is typed goes to the
/// simulation (inside the limits) as it is typed; when the field is left, it
/// shows the number that counts.
class _NumberField extends StatefulWidget {
  const _NumberField({
    required this.semanticsLabel,
    required this.value,
    required this.limit,
    required this.onChanged,
    required this.enabled,
    required this.blank,
    super.key,
  });

  final String semanticsLabel;
  final int value;
  final WhatIfLimit limit;
  final bool enabled;
  final bool blank;
  final ValueChanged<int> onChanged;

  @override
  State<_NumberField> createState() => _NumberFieldState();
}

class _NumberFieldState extends State<_NumberField> {
  late final TextEditingController _text = TextEditingController(text: _shown);
  final FocusNode _focus = FocusNode();

  String get _shown => widget.blank ? '' : '${widget.value}';

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) {
        _sync();
      }
    });
  }

  @override
  void didUpdateWidget(_NumberField old) {
    super.didUpdateWidget(old);
    if (!_focus.hasFocus) {
      _sync();
    }
  }

  void _sync() {
    if (_text.text != _shown) {
      _text.value = TextEditingValue(
        text: _shown,
        selection: TextSelection.collapsed(offset: _shown.length),
      );
    }
  }

  @override
  void dispose() {
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: widget.semanticsLabel,
    child: TextField(
      controller: _text,
      focusNode: _focus,
      enabled: widget.enabled,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      textAlign: TextAlign.center,
      style: const TextStyle(fontSize: 16),
      decoration: InputDecoration(
        // No duration without an hour for the grid to fail.
        hintText: widget.blank ? '—' : null,
        contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 14),
      ),
      onChanged: (text) {
        final typed = int.tryParse(text);
        if (typed != null) {
          widget.onChanged(widget.limit.clamp(typed));
        }
      },
      onSubmitted: (_) => _sync(),
    ),
  );
}

/// One choice out of a list, in a box that grows to the words (no ellipsis).
/// Items: value, text and whether it can be chosen.
class _Select<T> extends StatelessWidget {
  const _Select({
    required this.fieldKey,
    required this.semanticsLabel,
    required this.value,
    required this.items,
    required this.onChanged,
  });

  final String fieldKey;
  final String semanticsLabel;
  final T? value;
  final List<(T, String, bool)> items;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyLarge?.copyWith(fontSize: 16);
    return Semantics(
      container: true,
      label: semanticsLabel,
      child: InputDecorator(
        decoration: const InputDecoration(
          contentPadding: EdgeInsets.symmetric(horizontal: 14),
        ),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<T>(
            key: ValueKey(fieldKey),
            value: value,
            isExpanded: true,
            itemHeight: null,
            borderRadius: BorderRadius.circular(14),
            style: style,
            items: [
              for (final (v, text, enabled) in items)
                DropdownMenuItem<T>(
                  value: v,
                  enabled: enabled,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Text(text, style: style),
                      ),
                    ),
                  ),
                ),
            ],
            selectedItemBuilder: (context) => [
              for (final (_, text, _) in items)
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Text(text, style: style),
                    ),
                  ),
                ),
            ],
            onChanged: (v) {
              if (v != null) {
                onChanged(v);
              }
            },
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------- consumption

/// "Consumo da casa": a slider with what it says in words, the ends named and
/// a mark at zero (the consumption of today).
class _ConsumptionGroup extends StatelessWidget {
  const _ConsumptionGroup({
    required this.options,
    required this.params,
    required this.controller,
    required this.label,
    required this.help,
  });

  final WhatIfOptions options;
  final WhatIfParams params;
  final WhatIfController controller;
  final TextStyle? label;
  final TextStyle? help;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = SunRestColors.of(context);
    final limit = options.consumption;
    final percent = limit.clamp(params.consumptionPercent);
    final words = whatIfConsumptionWords(params.consumptionPercent);
    final (fill, ink) = params.consumptionPercent < 0
        ? (colors.okSoft, colors.okInk)
        : params.consumptionPercent > 0
        ? (colors.sunSoft, colors.sunInk)
        : (colors.soft, colors.ink);
    final track = colors.dark
        ? scheme.surfaceContainerHighest
        : const Color(0xFFDDE5D9);
    final span = limit.max - limit.min;
    final divisions = span > 0 && span % limit.step == 0
        ? span ~/ limit.step
        : null;
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(options.consumptionLabel, style: label),
              Container(
                key: const ValueKey('whatif-consumption-words'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 3,
                ),
                decoration: BoxDecoration(
                  color: fill,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  words,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: ink,
                  ),
                ),
              ),
            ],
          ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 8,
              trackShape: _ZeroMarkTrackShape(
                zero: span <= 0 ? 0 : ((0 - limit.min) / span).clamp(0.0, 1.0),
                markColor: colors.rest,
              ),
              tickMarkShape: SliderTickMarkShape.noTickMark,
              showValueIndicator: ShowValueIndicator.never,
              // One neutral bar: the thumb and the mark at zero say where it
              // is, a coloured half would say "less" is already chosen.
              activeTrackColor: track,
              inactiveTrackColor: track,
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
            ),
            child: SizedBox(
              height: 48,
              child: Slider(
                key: const ValueKey('whatif-consumption'),
                min: limit.min.toDouble(),
                max: limit.max.toDouble(),
                divisions: divisions,
                value: percent.toDouble(),
                semanticFormatterCallback: (value) =>
                    whatIfConsumptionWords(value.round()),
                onChanged: (value) => controller.setConsumption(value.round()),
              ),
            ),
          ),
          ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: Text('Gastar menos', style: help)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Gastar mais',
                      textAlign: TextAlign.end,
                      style: help,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The track of the slider with a thin mark where the value is zero.
class _ZeroMarkTrackShape extends RoundedRectSliderTrackShape {
  const _ZeroMarkTrackShape({required this.zero, required this.markColor});

  /// 0 to 1 along the track.
  final double zero;
  final Color markColor;

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isDiscrete = false,
    bool isEnabled = false,
    double additionalActiveTrackHeight = 2,
  }) {
    super.paint(
      context,
      offset,
      parentBox: parentBox,
      sliderTheme: sliderTheme,
      enableAnimation: enableAnimation,
      textDirection: textDirection,
      thumbCenter: thumbCenter,
      secondaryOffset: secondaryOffset,
      isDiscrete: isDiscrete,
      isEnabled: isEnabled,
      additionalActiveTrackHeight: additionalActiveTrackHeight,
    );
    final rect = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );
    final x = rect.left + rect.width * zero;
    context.canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(x, rect.center.dy),
          width: 2.5,
          height: 18,
        ),
        const Radius.circular(1.5),
      ),
      Paint()..color = markColor,
    );
  }
}

// -------------------------------------------------------------- more options

/// "Mais opções": folded, with a line over it.
class _MoreOptions extends StatelessWidget {
  const _MoreOptions({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = SunRestColors.of(context);
    return Container(
      margin: const EdgeInsets.only(top: 8),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: colors.rule)),
      ),
      child: Theme(
        data: theme.copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          key: const ValueKey('whatif-more'),
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(bottom: 4),
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          shape: const Border(),
          collapsedShape: const Border(),
          title: Text(
            'Mais opções',
            style: theme.textTheme.titleSmall?.copyWith(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: colors.ink,
            ),
          ),
          children: children,
        ),
      ),
    );
  }
}

/// A box to tick, with its sentence and a line of help.
class _CheckBox extends StatelessWidget {
  const _CheckBox({
    required this.value,
    required this.title,
    required this.help,
    required this.onChanged,
  });

  final bool value;
  final String title;
  final String help;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = SunRestColors.of(context);
    return Semantics(
      container: true,
      checked: value,
      label: title,
      child: InkWell(
        key: const ValueKey('whatif-panels-connected'),
        borderRadius: BorderRadius.circular(14),
        onTap: () => onChanged(!value),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.fromLTRB(4, 6, 12, 6),
          decoration: BoxDecoration(
            color: colors.soft,
            border: Border.all(color: colors.rule),
            borderRadius: BorderRadius.circular(14),
          ),
          child: ExcludeSemantics(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Checkbox(value: value, onChanged: (v) => onChanged(v ?? false)),
                const SizedBox(width: 2),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                height: 1.3,
                                color: colors.ink,
                              ),
                        ),
                        if (help.isNotEmpty)
                          Text(
                            help,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(fontSize: 11.5, color: colors.muted),
                          ),
                      ],
                    ),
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
