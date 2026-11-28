import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../shared/formatters.dart';
import '../common/sun_rest_style.dart';
import '../day/day_style.dart';
import '../history/history_models.dart';
import '../planning/planning_charts.dart';
import '../planning/planning_models.dart';
import 'simulation_calc.dart';
import 'simulation_models.dart';

/// The blocks of the Simulações tab, top to bottom: "E se eu mudar as
/// placas?", "Quantas placas dariam conta?", "A bateria aguenta?" and the
/// folded "De onde vêm esses números", with the words and the order of the
/// website. One question per card, one figure in big type, the premises
/// folded away. Every number comes from `simulation_calc.dart`.

TextStyle _body(BuildContext context, {double size = 13.5, Color? color}) =>
    (Theme.of(context).textTheme.bodyMedium ?? const TextStyle()).copyWith(
      fontSize: size,
      color: color ?? SunRestColors.of(context).muted,
    );

/// `fmt(value, decimals)` of the website: "—" without a number.
String fmt(Object? value, int decimals) =>
    formatValue(value, decimals: decimals);

/// Colors of this tab on top of the shared ones: the green of what the panels
/// give, the slate of the battery bank, the red of the goal line.
class SimColors {
  const SimColors._(this.base);

  factory SimColors.of(BuildContext context) =>
      SimColors._(SunRestColors.of(context));

  final SunRestColors base;

  Color get gen => base.palette.charging;
  Color get genInk =>
      base.dark ? base.palette.gridInk : const Color(0xFF00763A);
  Color get genSoft =>
      base.dark ? gen.withValues(alpha: 0.16) : const Color(0xFFE5F6EC);
  Color get genBorder =>
      base.dark ? gen.withValues(alpha: 0.42) : const Color(0xFFB9E3C9);
  Color get bank =>
      base.dark ? const Color(0xFF7F9086) : const Color(0xFF4A5B4F);
  Color get alert => base.palette.absentInk;
  Color get line => base.ink;
}

// ------------------------------------------------------------------ parts

/// A card of this tab: the title, the question under it, what answers it.
class SimCard extends StatelessWidget {
  const SimCard({
    required this.title,
    required this.children,
    super.key,
    this.sub,
    this.trailing,
  });

  final String title;
  final String? sub;
  final Widget? trailing;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ReportCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: theme.textTheme.titleMedium),
          if (sub != null && sub!.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(sub!, style: _body(context, size: 12.5)),
          ],
          if (trailing != null) ...[const SizedBox(height: 10), trailing!],
          ...children,
        ],
      ),
    );
  }
}

/// A message in place of the body of a card.
class SimState extends StatelessWidget {
  const SimState({required this.title, super.key, this.text});

  final String title;
  final String? text;

  @override
  Widget build(BuildContext context) {
    final colors = SunRestColors.of(context);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
      decoration: BoxDecoration(
        color: colors.soft,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Text(
            title,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (text != null) ...[
            const SizedBox(height: 4),
            Text(text!, textAlign: TextAlign.center, style: _body(context)),
          ],
        ],
      ),
    );
  }
}

/// A part of a card with its own heading, under a thin line.
class SimBlock extends StatelessWidget {
  const SimBlock({required this.title, required this.children, super.key});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colors = SunRestColors.of(context);
    return Container(
      margin: const EdgeInsets.only(top: 18),
      padding: const EdgeInsets.only(top: 14),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: colors.rule)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: colors.ink,
            ),
          ),
          ...children,
        ],
      ),
    );
  }
}

class SimNote extends StatelessWidget {
  const SimNote(this.text, {super.key, this.warn = false});

  final String text;
  final bool warn;

  @override
  Widget build(BuildContext context) {
    final colors = SunRestColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Text(
        text,
        style: _body(context, size: 12.5, color: warn ? colors.warn : null),
      ),
    );
  }
}

enum SimTone { gen, sun, rest, short, plain }

/// A figure in a tinted box: "Energia estimada das placas 12,22 kWh por dia".
class SimTile extends StatelessWidget {
  const SimTile({
    required this.tone,
    required this.label,
    required this.value,
    required this.unit,
    required this.lines,
    super.key,
    this.inlineUnit = false,
    this.meter,
    this.emptyText,
  });

  final SimTone tone;
  final String label;
  final String value;
  final String unit;
  final List<String> lines;

  /// Said instead of the figure when there are no complete days to average
  /// ("Ainda sem dias completos para a média."): no "—", no "0 dias".
  final String? emptyText;

  /// The unit after the figure (else under it).
  final bool inlineUnit;

  /// A bar under the figure, 0 to 1 (how much of the consumption is met).
  final double? meter;

  @override
  Widget build(BuildContext context) {
    final colors = SunRestColors.of(context);
    final sim = SimColors.of(context);
    final (fill, edge, dot) = switch (tone) {
      SimTone.gen => (sim.genSoft, sim.genBorder, sim.gen),
      SimTone.sun => (colors.sunSoft, colors.sunBorder, colors.sun),
      SimTone.rest => (colors.restSoft, colors.restBorder, colors.rest),
      SimTone.short => (colors.warnSoft, colors.warnBorder, colors.warn),
      SimTone.plain => (colors.surface, colors.rule, colors.ink),
    };
    final meterColor = switch (tone) {
      SimTone.gen => sim.gen,
      SimTone.short => colors.warn,
      _ => colors.sun,
    };
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 11),
      decoration: BoxDecoration(
        color: fill,
        border: Border.all(color: edge),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 10,
                height: 10,
                margin: const EdgeInsets.only(top: 4),
                decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  label,
                  style: _body(
                    context,
                    size: 13.5,
                    color: colors.ink,
                  ).copyWith(fontWeight: FontWeight.w700, height: 1.3),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (emptyText != null)
            Text(
              emptyText!,
              style: _body(
                context,
                size: 14,
                color: colors.ink,
              ).copyWith(fontWeight: FontWeight.w600, height: 1.3),
            )
          else ...[
            BigNumber(value: value, unit: inlineUnit ? unit : '', size: 28),
            if (!inlineUnit) Text(unit, style: _body(context, size: 13)),
          ],
          if (meter != null && emptyText == null)
            Container(
              height: 8,
              margin: const EdgeInsets.only(top: 10),
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: colors.ink.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(4),
              ),
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: meter!.clamp(0.0, 1.0),
                child: ColoredBox(
                  color: meterColor,
                  child: const SizedBox.expand(),
                ),
              ),
            ),
          for (final line in lines) ...[
            const SizedBox(height: 4),
            Text(line, style: _body(context, size: 12)),
          ],
        ],
      ),
    );
  }
}

/// Tiles side by side, two to a row (the last one alone takes the whole row).
class SimTiles extends StatelessWidget {
  const SimTiles({required this.tiles, super.key});

  final List<Widget> tiles;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < tiles.length; i += 2) {
      final pair = tiles.skip(i).take(2).toList();
      rows.add(
        Padding(
          padding: EdgeInsets.only(top: i == 0 ? 14 : 10),
          child: pair.length == 2
              ? IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: pair[0]),
                      const SizedBox(width: 10),
                      Expanded(child: pair[1]),
                    ],
                  ),
                )
              : pair[0],
        ),
      );
    }
    return Column(children: rows);
  }
}

/// "Contar a recarga da bateria": the switch that is the only choice of a card.
class SimToggle extends StatelessWidget {
  const SimToggle({
    required this.value,
    required this.onChanged,
    required this.sub,
    super.key,
  });

  final bool value;
  final ValueChanged<bool> onChanged;
  final String sub;

  @override
  Widget build(BuildContext context) {
    final colors = SunRestColors.of(context);
    return Semantics(
      container: true,
      toggled: value,
      label: 'Contar a recarga da bateria',
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => onChanged(!value),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
          decoration: BoxDecoration(
            color: colors.soft,
            border: Border.all(color: colors.rule),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              Expanded(
                child: ExcludeSemantics(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Contar a recarga da bateria',
                        style: _body(
                          context,
                          size: 13.5,
                          color: colors.ink,
                        ).copyWith(fontWeight: FontWeight.w700, height: 1.3),
                      ),
                      Text(sub, style: _body(context, size: 11.5)),
                    ],
                  ),
                ),
              ),
              ExcludeSemantics(
                child: Switch(value: value, onChanged: onChanged),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ icons

/// What one icon of a row is.
enum SimIcon {
  /// A panel that is there today (gold).
  panelOld,

  /// A panel that would be new (green).
  panelNew,

  /// A panel needed only to charge the battery too (pale).
  panelLight,

  /// A battery that is there today (slate).
  batteryOld,

  /// A battery that would be added (green).
  batteryNew,
}

class _BatteryPainter extends CustomPainter {
  const _BatteryPainter({required this.fill, required this.line});

  final Color fill;
  final Color line;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 24, size.height / 34);
    final body = RRect.fromRectAndRadius(
      const Rect.fromLTWH(3, 5, 18, 27),
      const Radius.circular(3),
    );
    canvas.drawRRect(body, Paint()..color = fill);
    final white = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..color = Colors.white.withValues(alpha: 0.75);
    for (final y in [14.0, 20.0, 26.0]) {
      canvas.drawLine(Offset(8, y), Offset(16, y), white);
    }
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round
      ..color = line;
    canvas.drawRRect(body, edge);
    canvas.drawLine(const Offset(9, 1.5), const Offset(15, 1.5), edge);
  }

  @override
  bool shouldRepaint(_BatteryPainter old) =>
      old.fill != fill || old.line != line;
}

/// A row of drawn panels or batteries, "+N" past [cap].
class SimIconRow extends StatelessWidget {
  const SimIconRow({
    required this.icons,
    required this.cap,
    required this.label,
    super.key,
  });

  final List<SimIcon> icons;
  final int cap;
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = SunRestColors.of(context);
    final sim = SimColors.of(context);
    final shown = icons.take(cap).toList();
    return Semantics(
      container: true,
      label: label,
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Wrap(
            key: const ValueKey('simulation-icon-row'),
            spacing: 7,
            runSpacing: 7,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final icon in shown)
                CustomPaint(
                  size: const Size(28, 40),
                  painter: switch (icon) {
                    SimIcon.panelOld => PanelIconPainter(
                      solid: true,
                      colors: colors,
                    ),
                    SimIcon.panelNew => PanelIconPainter(
                      solid: true,
                      colors: colors,
                      fill: sim.gen,
                      stroke: sim.genInk,
                    ),
                    SimIcon.panelLight => PanelIconPainter(
                      solid: false,
                      colors: colors,
                    ),
                    SimIcon.batteryOld => _BatteryPainter(
                      fill: sim.bank,
                      line: sim.line,
                    ),
                    SimIcon.batteryNew => _BatteryPainter(
                      fill: sim.gen,
                      line: sim.line,
                    ),
                  },
                ),
              if (icons.length > shown.length)
                Text(
                  '+${icons.length - shown.length}',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: colors.sunInk,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A square of the legend (or the key of a line of "As placas").
class _Key extends StatelessWidget {
  const _Key({
    required this.color,
    required this.border,
    required this.label,
    this.value,
    this.after,
  });

  final Color color;
  final Color border;
  final String label;
  final String? value;

  /// Words after the figure ("das 8 instaladas").
  final String? after;

  @override
  Widget build(BuildContext context) {
    final colors = SunRestColors.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 14,
          height: 14,
          decoration: BoxDecoration(
            color: color,
            border: Border.all(color: border, width: 1.5),
            borderRadius: BorderRadius.circular(4),
          ),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(text: label),
                if (value != null) ...[
                  const TextSpan(text: ' '),
                  TextSpan(
                    text: value,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: colors.ink,
                    ),
                  ),
                ],
                if (after != null) TextSpan(text: ' $after'),
              ],
            ),
            style: _body(context, size: 12.5),
          ),
        ),
      ],
    );
  }
}

/// Item of "Placas que dariam conta": the key, the figure, the line under it.
class _Need extends StatelessWidget {
  const _Need({
    required this.solid,
    required this.headline,
    required this.text,
  });

  final bool solid;
  final String headline;
  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = SunRestColors.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 16,
          height: 22,
          margin: const EdgeInsets.only(top: 2),
          decoration: BoxDecoration(
            color: solid ? colors.sun : colors.sun.withValues(alpha: 0.18),
            border: Border.all(
              color: solid ? colors.sunInk : colors.sun,
              width: 1.5,
            ),
            borderRadius: BorderRadius.circular(4),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                headline,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontSize: 19,
                  letterSpacing: -0.3,
                  height: 1.25,
                  color: colors.ink,
                ),
              ),
              const SizedBox(height: 2),
              Text(text, style: _body(context, size: 12.5)),
            ],
          ),
        ),
      ],
    );
  }
}

// ----------------------------------------------------------------- bars

/// What a bar stands for.
enum SimBar { old, bank, added, short }

class SimBarRow {
  const SimBarRow({
    required this.label,
    required this.value,
    required this.bar,
    this.sub,
  });

  final String label;
  final String? sub;
  final double value;
  final SimBar bar;
}

/// A dashed line across the bars (the consumption); dotted for "full".
class SimMark {
  const SimMark({
    required this.label,
    required this.value,
    required this.color,
    this.dotted = false,
  });

  final String label;
  final double value;
  final Color color;
  final bool dotted;
}

class _DashPainter extends CustomPainter {
  const _DashPainter({required this.color, this.dotted = false});

  final Color color;
  final bool dotted;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2;
    final dash = dotted ? 1.5 : 2.5;
    final step = dotted ? 3.5 : 4.5;
    for (var y = 0.0; y < size.height; y += step) {
      canvas.drawLine(
        Offset(1, y),
        Offset(1, math.min(y + dash, size.height)),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_DashPainter old) =>
      old.color != color || old.dotted != dotted;
}

/// Bars on the same scale with dashed lines across them.
class SimCompare extends StatelessWidget {
  const SimCompare({required this.rows, required this.marks, super.key});

  final List<SimBarRow> rows;
  final List<SimMark> marks;

  Color _color(BuildContext context, SimBar bar) {
    final colors = SunRestColors.of(context);
    final sim = SimColors.of(context);
    return switch (bar) {
      SimBar.old => colors.sun,
      SimBar.bank => sim.bank,
      SimBar.added => sim.gen,
      SimBar.short => colors.warn,
    };
  }

  @override
  Widget build(BuildContext context) {
    final colors = SunRestColors.of(context);
    final top =
        [
          for (final row in rows) row.value,
          for (final mark in marks) mark.value,
          0.0,
        ].reduce(math.max) *
        1.06;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final row in rows) ...[
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.end,
              spacing: 8,
              children: [
                Text(
                  row.label,
                  style: _body(
                    context,
                    size: 13,
                    color: colors.ink,
                  ).copyWith(fontWeight: FontWeight.w700),
                ),
                if (row.sub != null && row.sub!.isNotEmpty)
                  Text(row.sub!, style: _body(context, size: 12)),
              ],
            ),
            const SizedBox(height: 5),
            _Track(
              value: row.value,
              color: _color(context, row.bar),
              marks: marks,
              top: top,
            ),
            const SizedBox(height: 12),
          ],
          if (marks.isNotEmpty)
            Wrap(
              spacing: 16,
              runSpacing: 4,
              children: [for (final mark in marks) _MarkKey(mark: mark)],
            ),
        ],
      ),
    );
  }
}

class _MarkKey extends StatelessWidget {
  const _MarkKey({required this.mark});

  final SimMark mark;

  @override
  Widget build(BuildContext context) {
    final colors = SunRestColors.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        CustomPaint(
          size: const Size(4, 14),
          painter: _DashPainter(color: mark.color, dotted: mark.dotted),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(text: '${mark.label} '),
                TextSpan(
                  text: '${histKwh(mark.value)} kWh',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: colors.ink,
                  ),
                ),
              ],
            ),
            style: _body(context, size: 12.5),
          ),
        ),
      ],
    );
  }
}

class _Track extends StatelessWidget {
  const _Track({
    required this.value,
    required this.color,
    required this.marks,
    required this.top,
  });

  final double value;
  final Color color;
  final List<SimMark> marks;
  final double top;

  @override
  Widget build(BuildContext context) {
    final colors = SunRestColors.of(context);
    final text = '${histKwh(value)} kWh';
    return SizedBox(
      height: 30,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          double at(double v) =>
              top > 0 ? (v / top).clamp(0.0, 1.0) * width : 0;
          final bar = value > 0 ? math.max(at(value), 6.0) : 0.0;
          final inside = bar > width * 0.72;
          // The figure on the bar: dark or white, whichever reads better.
          const dark = Color(0xFF1F1A08);
          double contrast(Color a, Color b) {
            final x = a.computeLuminance();
            final y = b.computeLuminance();
            return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
          }

          final onBar = contrast(color, Colors.white) >= contrast(color, dark)
              ? Colors.white
              : dark;
          return Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.soft,
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                width: bar,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
              for (final mark in marks)
                Positioned(
                  left: at(mark.value) - 1,
                  top: -3,
                  bottom: -3,
                  width: 4,
                  child: CustomPaint(
                    painter: _DashPainter(
                      color: mark.color,
                      dotted: mark.dotted,
                    ),
                  ),
                ),
              Positioned(
                top: 0,
                bottom: 0,
                left: inside ? null : bar + 4,
                right: inside ? width - bar + 8 : null,
                child: Center(
                  child: inside
                      ? Text(
                          text,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: onBar,
                          ),
                        )
                      : Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: colors.soft,
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            text,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: colors.ink,
                            ),
                          ),
                        ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

// ------------------------------------------------ E se eu mudar as placas?

/// The line under the title of the card: "127v: 3 placas de 460 W · 1,38 kW de
/// placas (quantidade recomendada)".
String simulationPanelsSub(SimulationModel model) {
  final s = model.sol;
  if (model.plant || s.state != SolarState.ok) {
    return '';
  }
  return '${s.inverterName}: ${s.panelCount} ${unit(s.panelCount, 'placa', 'placas')} de ${fmt(s.panelWatts, 0)} W · ${fmt(s.panelCount * s.panelWatts / 1000, 2)} kW de placas${s.panelCountInput == null ? ' (quantidade recomendada)' : ''}';
}

class SimPanelsCard extends StatelessWidget {
  const SimPanelsCard({
    required this.model,
    required this.onRecharge,
    required this.onSimulate,
    super.key,
  });

  final SimulationModel model;
  final ValueChanged<bool> onRecharge;

  /// "Simular com N placas".
  final ValueChanged<int> onSimulate;

  @override
  Widget build(BuildContext context) {
    const title = 'E se eu mudar as placas?';
    final s = model.sol;
    final toggle = SimToggle(
      value: model.inputs.simRecharge,
      onChanged: onRecharge,
      sub: 'Da reserva até 100%',
    );
    SimCard card(List<Widget> children, {bool withToggle = true}) => SimCard(
      key: const ValueKey('simulation-panels'),
      title: title,
      sub: simulationPanelsSub(model),
      trailing: withToggle ? toggle : null,
      children: children,
    );
    if (model.plant) {
      return card(const [
        SimState(
          title: 'Escolha um inversor',
          text: 'A simulação de placas é feita inversor por inversor, cada um com a sua bateria.',
        ),
      ], withToggle: false);
    }
    switch (s.state) {
      case SolarState.pick:
        return card(const [
          SimState(
            title: 'Escolha um inversor',
            text: 'Assim a simulação usa só o consumo e as baterias dele.',
          ),
        ]);
      case SolarState.loading:
        return card(const [
          SimState(
            title: 'Carregando a simulação…',
            text: 'Os números deste inversor estão chegando.',
          ),
        ]);
      case SolarState.count:
        return card(const [
          SimState(
            title: 'Quantidade de placas fora do limite',
            text: 'Use um número inteiro entre 1 e 200 ou deixe o campo vazio para usar a quantidade recomendada.',
          ),
        ]);
      case SolarState.watts:
        return card(const [
          SimState(
            title: 'Potência de placa fora do limite',
            text: 'Informe uma potência entre 50 e 1.000 W.',
          ),
        ]);
      case SolarState.noDay:
        return card([
          SimState(
            title: 'Ainda sem média de consumo deste inversor',
            text:
                'Faltam dias com pelo menos 95% das leituras entre ${s.dayStart.round()}h e ${s.dayEnd.round()}h.',
          ),
        ]);
      case SolarState.noSun:
        return card(const [
          SimState(
            title: 'Falta a estimativa de sol deste lugar',
            text: 'Há médias de consumo, mas não foi possível estimar o sol para esta localização. Confira a localização da planta em Ajustes e atualize.',
          ),
        ]);
      case SolarState.noTrust:
        return card(const [
          SimState(
            title: 'Ainda não há uma média confiável',
            text: 'O consumo das horas de sol deste inversor ainda não permite montar a simulação.',
          ),
        ]);
      case SolarState.ok:
        break;
    }
    final colors = SunRestColors.of(context);
    final sim = SimColors.of(context);
    final t = s.today;
    final sameWatts = t.wp != null && (t.wp! - s.panelWatts).abs() < 0.5;
    final existing = sameWatts && t.count != null
        ? math.min(t.count!, s.panelCount.toDouble()).toInt()
        : 0;
    final added = s.panelCount - existing;
    final icons = [
      for (var i = 0; i < existing; i++) SimIcon.panelOld,
      for (var i = 0; i < added; i++) SimIcon.panelNew,
    ];
    final full = s.stages.last;
    final surplus = math.max(0.0, s.generatedKwh - s.dayKwh);
    final showRecharge = s.includeRecharge && s.rechargeSolarKwh != null;
    final recharged = showRecharge && full.kind == 'recharge' && full.reached;
    final basisDays = s.basisDays;
    final sunTile = SimTile(
      tone: SimTone.sun,
      label: 'Consumo das horas de sol atendido',
      value: fmt(s.daytimeUse, 2),
      unit: 'de ${fmt(s.dayKwh, 2)} kWh',
      meter: s.dayKwh > 0 ? s.daytimeUse / s.dayKwh : 0,
      lines: [
        basisDays != null && basisDays != 0
            ? 'Média de $basisDays ${unit(basisDays, 'dia', 'dias')} ${model.periodText}'
            : sentenceCase(model.periodText),
      ],
    );
    final genTile = SimTile(
      tone: SimTone.gen,
      label: 'Energia estimada das placas',
      value: fmt(s.generatedKwh, 2),
      unit: 'kWh por dia',
      lines: [
        t.kwh != null
            ? 'Estimativa com as instaladas hoje: ${fmt(t.kwh, 2)} kWh'
            : '${fmt(s.panelCount * s.panelWatts / 1000, 2)} kW de placas',
      ],
    );
    final SimTile batteryTile;
    if (!s.includeRecharge) {
      batteryTile = SimTile(
        tone: SimTone.plain,
        label: 'Sobra para a bateria',
        value: fmt(surplus, 2),
        unit: 'kWh por dia',
        lines: const [
          'Ligue “Contar a recarga da bateria” para ver se o banco enche.',
        ],
      );
    } else if (s.batteryNominalKwh == null) {
      batteryTile = SimTile(
        tone: SimTone.plain,
        label: 'Sobra para a bateria',
        value: fmt(surplus, 2),
        unit: 'kWh por dia',
        lines: const [
          'Cadastre as baterias deste inversor para calcular a recarga.',
        ],
      );
    } else {
      final need = s.rechargeSolarKwh!;
      batteryTile = SimTile(
        tone: recharged ? SimTone.gen : SimTone.short,
        label: 'Sobra para a bateria',
        value: fmt(surplus, 2),
        unit: 'kWh por dia',
        meter: need > 0 ? surplus / need : 1,
        lines: [
          '${recharged ? 'Dá para encher a bateria' : 'Não chega para encher a bateria'} (pede ${fmt(need, 2)} kWh, de ${fmt(s.minimumSocPercent, 0)}% a 100%)',
        ],
      );
    }
    final fewer = existing > 0 && t.count != null && s.panelCount < t.count!;
    final instaladas = t.count == null
        ? 'placas'
        : '${fmt(t.count, 0)} ${unit(t.count, 'placa', 'placas')}';
    final subtitle = sameWatts || t.wp == null
        ? ''
        : 'Hoje há $instaladas de ${fmt(t.wp, 0)} W; na simulação, todas são de ${fmt(s.panelWatts, 0)} W.';
    final lessNote = sameWatts && fewer
        ? 'A simulação tem menos placas do que as ${fmt(t.count, 0)} instaladas.'
        : '';
    final rows = <SimBarRow>[
      if (t.kwh != null)
        SimBarRow(
          label: 'Instaladas hoje',
          sub: t.count == null
              ? ''
              : '${fmt(t.count, 0)} ${unit(t.count, 'placa', 'placas')}${t.wp == null ? '' : ' de ${fmt(t.wp, 0)} W'}',
          value: t.kwh!,
          bar: SimBar.old,
        ),
      SimBarRow(
        label: 'Simulado',
        sub:
            '${s.panelCount} ${unit(s.panelCount, 'placa', 'placas')} de ${fmt(s.panelWatts, 0)} W',
        value: s.generatedKwh,
        bar: SimBar.added,
      ),
    ];
    final marks = <SimMark>[
      SimMark(
        label: 'Consumo das horas de sol',
        value: s.dayKwh,
        color: colors.sunInk,
      ),
      if (showRecharge && full.kind == 'recharge')
        SimMark(
          label: 'Consumo mais encher a bateria',
          value: s.dayKwh + s.rechargeSolarKwh!,
          color: sim.genInk,
          dotted: true,
        ),
    ];
    return card([
      SimTiles(tiles: [genTile, sunTile, batteryTile]),
      SimBlock(
        title: 'As placas',
        children: [
          SimIconRow(
            icons: icons,
            cap: 24,
            label:
                '${s.panelCount} ${unit(s.panelCount, 'placa', 'placas')}${fewer
                    ? ', das ${fmt(t.count, 0)} instaladas'
                    : existing > 0 && added > 0
                    ? ', $existing já instaladas e $added novas'
                    : existing > 0
                    ? ', as instaladas'
                    : ''}',
          ),
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Wrap(
              spacing: 16,
              runSpacing: 4,
              children: [
                if (existing > 0)
                  fewer
                      ? _Key(
                          color: colors.sun,
                          border: colors.sunInk,
                          label: 'Na simulação:',
                          value: '$existing das ${fmt(t.count, 0)}',
                          after: 'instaladas',
                        )
                      : _Key(
                          color: colors.sun,
                          border: colors.sunInk,
                          label: 'Já instaladas',
                          value: '$existing',
                        ),
                if (added > 0)
                  _Key(
                    color: sim.gen,
                    border: sim.genInk,
                    label: existing > 0 ? 'Novas' : 'Simuladas',
                    value: '${existing > 0 ? '+' : ''}$added',
                  ),
              ],
            ),
          ),
          if (subtitle.isNotEmpty) SimNote(subtitle),
          if (lessNote.isNotEmpty) SimNote(lessNote),
        ],
      ),
      SimBlock(
        title: 'Quanto as placas gerariam por dia',
        children: [
          SimCompare(rows: rows, marks: marks),
          const SimNote(
            'Estimativa pela média de sol deste mês. Não é a geração medida pelo inversor.',
          ),
        ],
      ),
      SimBlock(
        title: 'Quantas placas bastam?',
        children: [
          for (final stage in s.stages)
            _StageCard(sol: s, stage: stage, onSimulate: onSimulate),
        ],
      ),
    ]);
  }
}

/// One way to reach the consumption (or the consumption and the battery).
class _StageCard extends StatelessWidget {
  const _StageCard({
    required this.sol,
    required this.stage,
    required this.onSimulate,
  });

  final SolarSim sol;
  final SolarStage stage;
  final ValueChanged<int> onSimulate;

  @override
  Widget build(BuildContext context) {
    final colors = SunRestColors.of(context);
    final sim = SimColors.of(context);
    final theme = Theme.of(context);
    final testing = sol.panelCount == stage.modules;
    final dayModules = sol.stages.first.modules;
    final icons = stage.kind == 'recharge'
        ? [
            for (var i = 0; i < dayModules; i++) SimIcon.panelOld,
            for (var i = 0; i < math.max(0, stage.modules - dayModules); i++)
              SimIcon.panelLight,
          ]
        : [for (var i = 0; i < stage.modules; i++) SimIcon.panelOld];
    final title = stage.kind == 'day'
        ? 'Só o consumo das horas de sol'
        : 'O consumo e encher a bateria até 100%';
    final detail = stage.kind == 'day'
        ? 'Os ${fmt(sol.dayKwh, 2)} kWh medidos entre ${sol.dayStart.round()}h e ${sol.dayEnd.round()}h.'
        : 'Mais ${fmt(sol.rechargeSolarKwh, 2)} kWh das placas para guardar ${fmt(sol.rechargeStoredKwh, 2)} kWh, partindo da reserva de ${fmt(sol.minimumSocPercent, 0)}%.';
    final modules =
        '${stage.modules} ${unit(stage.modules, 'placa', 'placas')}';
    return Container(
      key: ValueKey('simulation-stage-${stage.number}'),
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
      decoration: BoxDecoration(
        color: stage.reached
            ? sim.genSoft.withValues(alpha: sim.base.dark ? 0.6 : 0.45)
            : colors.surface,
        border: Border.all(color: stage.reached ? sim.genBorder : colors.rule),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: colors.rule.withValues(alpha: 0.5),
                  shape: BoxShape.circle,
                ),
                child: Text(
                  '${stage.number}',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: theme.colorScheme.primary,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: _body(
                        context,
                        size: 14,
                        color: colors.ink,
                      ).copyWith(fontWeight: FontWeight.w700, height: 1.35),
                    ),
                    Text(detail, style: _body(context, size: 12)),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              stage.reached
                  ? ReportPill.ok(context, 'Alcançado')
                  : ReportPill(
                      text: 'Meta',
                      ink: colors.muted,
                      fill: colors.surface,
                      border: colors.rule,
                    ),
            ],
          ),
          SimIconRow(icons: icons, cap: 16, label: modules),
          const SizedBox(height: 10),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: 12,
            children: [
              Text(
                modules,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontSize: 22,
                  fontWeight: FontWeight.w500,
                  color: colors.ink,
                ),
              ),
              Text(
                '${fmt(stage.kwp, 2)} kW de placas · ${fmt(stage.generation, 2)} kWh por dia',
                style: _body(context, size: 12.5),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              Text(
                stage.reached
                    ? 'Já alcança com a quantidade simulada.'
                    : 'Faltam ${stage.remaining} ${unit(stage.remaining, 'placa', 'placas')} na simulação.',
                style: _body(context, size: 12.5),
              ),
              OutlinedButton(
                key: ValueKey('simulation-simulate-${stage.number}'),
                onPressed: testing ? null : () => onSimulate(stage.modules),
                child: Text(testing ? 'Em simulação' : 'Simular com $modules'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// -------------------------------------------- Quantas placas dariam conta?

class SimNeedCard extends StatelessWidget {
  const SimNeedCard({required this.model, required this.onRecharge, super.key});

  final SimulationModel model;
  final ValueChanged<bool> onRecharge;

  @override
  Widget build(BuildContext context) {
    const title = 'Quantas placas dariam conta?';
    final toggle = SimToggle(
      value: model.inputs.planRecharge,
      onChanged: onRecharge,
      sub: 'Depois do consumo, até 100%',
    );
    final plant = model.plantSim;
    if (model.plant && plant != null) {
      return _plant(context, title, toggle, plant);
    }
    final c = model.need;
    if (c == null) {
      return SimCard(
        key: const ValueKey('simulation-need'),
        title: title,
        trailing: toggle,
        children: [
          SimState(
            title: model.hasInverters
                ? 'Escolha um inversor'
                : 'Sem inversores',
            text: model.hasInverters
                ? 'Escolha um inversor acima.'
                : 'Nenhum inversor cadastrado nesta planta.',
          ),
        ],
      );
    }
    final wpText = c.moduleWp > 0 ? ' de ${fmt(c.moduleWp, 0)} W' : '';
    final n1 = c.dayOnlyModules;
    final n2 = c.includeRecharge ? c.requiredModules : null;
    final total = math.max(
      math.max(n1 ?? 0, n2 ?? 0),
      c.includeRecharge ? 0 : (c.requiredModules ?? 0),
    );
    final items = <Widget>[];
    if (c.includeRecharge) {
      if (n1 != null) {
        items.add(
          _Need(
            solid: true,
            headline: '$n1 ${unit(n1, 'placa', 'placas')}$wpText',
            text: 'só para o consumo das horas de sol',
          ),
        );
      }
      if (n2 != null) {
        items.add(
          _Need(
            solid: false,
            headline: '$n2 ${unit(n2, 'placa', 'placas')}$wpText',
            text:
                'para o consumo e para encher a bateria${c.requiredKwp == null ? '' : ' · ${fmt(c.requiredKwp, 2)} kW de placas'}',
          ),
        );
      }
    } else if (c.requiredModules != null) {
      final r = c.requiredModules!;
      items.add(
        _Need(
          solid: true,
          headline: '$r ${unit(r, 'placa', 'placas')}$wpText',
          text:
              'só para o consumo das horas de sol${c.requiredKwp == null ? '' : ' · ${fmt(c.requiredKwp, 2)} kW de placas'}',
        ),
      );
    }
    final icons = c.includeRecharge
        ? [
            for (var i = 0; i < (n1 ?? 0); i++) SimIcon.panelOld,
            for (var i = 0; i < math.max(0, (n2 ?? 0) - (n1 ?? 0)); i++)
              SimIcon.panelLight,
          ]
        : [for (var i = 0; i < (c.requiredModules ?? 0); i++) SimIcon.panelOld];
    final energy = c.totalSolarEnergy == null
        ? 'Ainda sem leituras suficientes para a energia a gerar.'
        : 'Energia a gerar por dia: ${fmt(c.totalSolarEnergy, 2)} kWh${c.includeRecharge && c.solar['recharge_energy_pv_kwh'] != null ? ', dos quais ${fmt(c.solar['recharge_energy_pv_kwh'], 2)} kWh para encher a bateria' : ''}.';
    final note = sizingNote(c);
    return SimCard(
      key: const ValueKey('simulation-need'),
      title: title,
      sub: '${c.name} · pelo consumo e pelo sol de cada hora',
      trailing: toggle,
      children: [
        SimTiles(
          tiles: [
            SimTile(
              tone: SimTone.sun,
              label: 'Horas de sol',
              inlineUnit: true,
              value: fmt(c.day['consumption_kwh'], 2),
              unit: 'kWh',
              emptyText: noCompleteDays(c.day) ? noCompleteDaysText : null,
              lines: [
                noCompleteDays(c.day)
                    ? 'das ${model.sunText}'
                    : 'das ${model.sunText} · ${qualityText(c.day)}',
              ],
            ),
            SimTile(
              tone: SimTone.rest,
              label: 'Resto do dia',
              inlineUnit: true,
              value: fmt(c.night['consumption_kwh'], 2),
              unit: 'kWh',
              emptyText: noCompleteDays(c.night) ? noCompleteDaysText : null,
              lines: [
                noCompleteDays(c.night)
                    ? 'das ${model.restText} da manhã seguinte'
                    : 'das ${model.restText} da manhã seguinte · ${qualityText(c.night)}',
              ],
            ),
          ],
        ),
        SimBlock(
          title: 'Placas que dariam conta',
          children: [
            if (items.isNotEmpty) ...[
              SimIconRow(
                icons: icons,
                cap: 20,
                label: '$total ${unit(total, 'placa', 'placas')}',
              ),
              const SizedBox(height: 12),
              for (final (i, item) in items.indexed) ...[
                if (i > 0) const SizedBox(height: 10),
                item,
              ],
            ],
            SimNote(energy),
            if (note.isNotEmpty) SimNote(note, warn: true),
          ],
        ),
      ],
    );
  }

  Widget _plant(BuildContext context, String title, Widget toggle, PlantSim p) {
    String per(Map<String, dynamic> part) {
      final n = jsNumber(part['complete_periods']);
      final days = n.isNaN ? 0.0 : n;
      return 'média de ${days.toInt()} ${unit(days, 'dia', 'dias')} · ${fmt(part['coverage_percent'], 0)}% das leituras';
    }

    final wpText = p.moduleWp > 0 ? ' de ${fmt(p.moduleWp, 0)} W' : '';
    final kwp = p.kwp;
    final modules = p.modules;
    final headline = kwp == null
        ? '—'
        : modules == null
        ? '${fmt(kwp, 2)} kW de placas'
        : '$modules ${unit(modules, 'placa', 'placas')}$wpText';
    final text = kwp == null
        ? 'Faltam dados em algum inversor'
        : '${modules == null ? '' : '${fmt(kwp, 2)} kW de placas · '}${p.includeRecharge ? 'para o consumo e para encher os bancos' : 'só para o consumo das horas de sol'}';
    return SimCard(
      key: const ValueKey('simulation-need'),
      title: title,
      sub: 'Soma de todos os inversores da planta',
      trailing: toggle,
      children: [
        SimTiles(
          tiles: [
            SimTile(
              tone: SimTone.sun,
              label: 'Horas de sol',
              inlineUnit: true,
              value: fmt(p.day['consumption_kwh'], 2),
              unit: 'kWh por dia',
              emptyText: noCompleteDays(p.day) ? noCompleteDaysText : null,
              lines: [
                noCompleteDays(p.day)
                    ? 'das ${model.sunText}'
                    : 'das ${model.sunText} · ${per(p.day)}',
              ],
            ),
            SimTile(
              tone: SimTone.rest,
              label: 'Resto do dia',
              inlineUnit: true,
              value: fmt(p.night['consumption_kwh'], 2),
              unit: 'kWh por dia',
              emptyText: noCompleteDays(p.night) ? noCompleteDaysText : null,
              lines: [
                noCompleteDays(p.night)
                    ? 'das ${model.restText} da manhã seguinte'
                    : 'das ${model.restText} da manhã seguinte · ${per(p.night)}',
              ],
            ),
          ],
        ),
        SimBlock(
          title: 'Placas da planta inteira',
          children: [
            const SizedBox(height: 12),
            _Need(solid: true, headline: headline, text: text),
            const SimNote(
              'É a soma das contas de cada inversor. Cada banco continua independente.',
            ),
          ],
        ),
      ],
    );
  }
}

// ----------------------------------------------------- A bateria aguenta?

class SimBatteryCard extends StatelessWidget {
  const SimBatteryCard({required this.model, super.key});

  final SimulationModel model;

  @override
  Widget build(BuildContext context) {
    const title = 'A bateria aguenta?';
    final colors = SunRestColors.of(context);
    final plant = model.plantSim;
    if (model.plant && plant != null) {
      return SimCard(
        key: const ValueKey('simulation-battery'),
        title: title,
        sub: 'Um banco por inversor',
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Column(
              children: [
                for (final item in plant.banks)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                    decoration: BoxDecoration(
                      color: colors.soft,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${item.name}',
                          style: _body(
                            context,
                            size: 14,
                            color: colors.ink,
                          ).copyWith(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          jsTruthy(item.battery?['topology_operational'])
                              ? '${fmt(item.battery!['quantity'], 0)} × ${item.battery!['model']} · ${fmt(item.battery!['nominal_kwh'], 2)} kWh no total · ${fmt(item.battery!['usable_kwh'], 2)} kWh que dá para usar'
                              : 'Banco ainda não confirmado, sem capacidade calculada.',
                          style: _body(context, size: 12.5),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SimNote(
            'Cada banco é de um inversor e funciona sozinho; por isso não somamos as baterias. Escolha um inversor acima para ver a autonomia.',
          ),
        ],
      );
    }
    final c = model.need;
    if (c == null) {
      return SimCard(
        key: const ValueKey('simulation-battery'),
        title: title,
        children: [
          SimState(
            title: model.hasInverters
                ? 'Escolha um inversor'
                : 'Sem inversores',
            text: model.hasInverters
                ? 'Escolha um inversor acima.'
                : 'Nenhum inversor cadastrado nesta planta.',
          ),
        ],
      );
    }
    final sub =
        '${c.name} · quanto tempo o banco segura a casa no resto do dia';
    final autonomy = c.autonomyHours;
    if (autonomy == null) {
      final (heading, text) = batteryStatusText(c);
      return SimCard(
        key: const ValueKey('simulation-battery'),
        title: title,
        sub: sub,
        children: [SimState(title: heading, text: text)],
      );
    }
    final sim = SimColors.of(context);
    final b = c.battery!;
    final extra = c.extraBankKwh ?? 0;
    final short = extra > 0;
    final goal = c.targetHours;
    final top = math.max(autonomy, goal) * 1.12;
    final fill = (autonomy / top * 100).clamp(2.0, 100.0);
    final mark = (goal / top * 100).clamp(0.0, 100.0);
    final quantity = jsNumber(b['quantity']);
    final batteries =
        '${fmt(quantity, 0)} ${unit(quantity, 'bateria', 'baterias')}';
    final canDraw =
        c.extraBatteryCount != null &&
        b['parallel_connection_allowed'] == true &&
        b['maximum_parallel_units'] != null &&
        quantity + c.extraBatteryCount! <=
            jsNumber(b['maximum_parallel_units']);
    final icons = [
      for (var i = 0; i < (quantity.isFinite ? quantity.toInt() : 0); i++)
        SimIcon.batteryOld,
      if (canDraw)
        for (var i = 0; i < c.extraBatteryCount!.toInt(); i++)
          SimIcon.batteryNew,
    ];
    return SimCard(
      key: const ValueKey('simulation-battery'),
      title: title,
      sub: sub,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 14),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.start,
            spacing: 12,
            runSpacing: 8,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: colors.ink,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 7),
                      Text(
                        'Autonomia do banco',
                        style: _body(
                          context,
                          size: 13.5,
                          color: colors.ink,
                        ).copyWith(fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    hoursDurationText(autonomy),
                    key: const ValueKey('simulation-autonomy'),
                    style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                      fontSize: 34,
                      fontWeight: FontWeight.w500,
                      letterSpacing: -1,
                      height: 1.05,
                      color: colors.ink,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'com o consumo médio do resto do dia${c.averageNightW > 0 ? ' (${fmt(c.averageNightW, 0)} W)' : ''}',
                    style: _body(context, size: 12),
                  ),
                ],
              ),
              short
                  ? ReportPill.warn(
                      context,
                      'Abaixo da meta de ${fmt(goal, 0)} h',
                    )
                  : ReportPill.ok(
                      context,
                      'Atende a meta de ${fmt(goal, 0)} h',
                    ),
            ],
          ),
        ),
        _Gauge(fill: fill / 100, mark: mark / 100, goal: fmt(goal, 0)),
        SimBlock(
          title: 'Quanto de bateria a meta pede',
          children: [
            SimCompare(
              rows: [
                SimBarRow(
                  label: 'Banco de hoje',
                  sub: batteries,
                  value: jsNumber(b['nominal_kwh']),
                  bar: SimBar.bank,
                ),
                SimBarRow(
                  label: 'Para ${fmt(goal, 0)} h',
                  sub: 'o que a meta pede',
                  value: c.requiredBankKwh ?? 0,
                  bar: short ? SimBar.short : SimBar.added,
                ),
              ],
              marks: const [],
            ),
            if (short) ...[
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text.rich(
                  TextSpan(
                    children: [
                      const TextSpan(text: 'Faltam cerca de '),
                      TextSpan(
                        text: '${fmt(extra, 2)} kWh',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const TextSpan(text: ' no banco.'),
                    ],
                  ),
                  style: _body(context, size: 14, color: colors.warn),
                ),
              ),
              if (canDraw) ...[
                SimIconRow(
                  icons: icons,
                  cap: 16,
                  label:
                      '${fmt(quantity, 0)} baterias instaladas e ${c.extraBatteryCount!.toInt()} a mais',
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Wrap(
                    spacing: 16,
                    runSpacing: 4,
                    children: [
                      _Key(
                        color: sim.bank,
                        border: sim.line,
                        label: 'Já instaladas',
                        value: fmt(quantity, 0),
                      ),
                      _Key(
                        color: sim.gen,
                        border: sim.genInk,
                        label: 'A mais',
                        value: '+${c.extraBatteryCount!.toInt()}',
                      ),
                    ],
                  ),
                ),
              ],
              SimNote(expansionText(c)),
            ] else
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  'A capacidade cadastrada atende à meta.',
                  style: _body(
                    context,
                    size: 14,
                    color: sim.genInk,
                  ).copyWith(fontWeight: FontWeight.w700),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// The track of the autonomy with the red line of the goal under it.
class _Gauge extends StatelessWidget {
  const _Gauge({required this.fill, required this.mark, required this.goal});

  final double fill;
  final double mark;
  final String goal;

  @override
  Widget build(BuildContext context) {
    final colors = SunRestColors.of(context);
    final sim = SimColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Semantics(
        container: true,
        label: 'Autonomia e meta de $goal horas',
        child: ExcludeSemantics(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    height: 14,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned.fill(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: colors.soft,
                              borderRadius: BorderRadius.circular(7),
                            ),
                          ),
                        ),
                        Positioned(
                          left: 0,
                          top: 0,
                          bottom: 0,
                          width: width * fill,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: sim.line,
                              borderRadius: BorderRadius.circular(7),
                            ),
                          ),
                        ),
                        Positioned(
                          left: width * mark - 1.25,
                          top: -5,
                          bottom: -5,
                          width: 2.5,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: sim.alert,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  SizedBox(
                    height: 20,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned(
                          left: 0,
                          child: Text('0 h', style: _body(context, size: 11.5)),
                        ),
                        Positioned(
                          left: (width * mark - 40).clamp(0.0, width - 80),
                          width: 80,
                          child: Text(
                            'meta $goal h',
                            textAlign: TextAlign.center,
                            style: _body(
                              context,
                              size: 11.5,
                              color: sim.alert,
                            ).copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------ the premises

/// "De onde vêm esses números".
class SimSources extends StatelessWidget {
  const SimSources({required this.model, super.key});

  final SimulationModel model;

  @override
  Widget build(BuildContext context) {
    final sol = model.sol;
    final c = model.need;
    final items = <(String, String)>[
      (
        'Consumo',
        'Médias ${model.periodText}: horas de sol (das ${model.sunText}) e resto do dia (das ${model.restText} da manhã seguinte). Só entram dias completos, com pelo menos 95% das leituras.',
      ),
    ];
    if (sol.state == SolarState.ok) {
      items.add((
        'Sol deste mês',
        'Neste mês cada kW de placas rende ${fmt(sol.yieldPerKwp, 2)} kWh por dia${sol.sunSource.isEmpty ? '' : ' (${sol.sunSource}${sol.sunPeriod.isEmpty ? '' : ', ${sol.sunPeriod}'})'}. Uma placa de ${fmt(sol.panelWatts, 0)} W rende ${fmt(sol.moduleKwh, 2)} kWh por dia. É a média histórica do lugar, não a previsão do tempo.',
      ));
      final basis = sol.basisDays;
      items.add((
        'Quantas placas',
        'O consumo de dia usado aqui é ${fmt(sol.dayKwh, 2)} kWh${basis != null && basis != 0 ? ', média de $basis ${unit(basis, 'dia', 'dias')} ${model.periodText}' : ''}. A quantidade de placas é sempre inteira e arredondada para cima: se der 1,30 placa, são 2.',
      ));
      if (sol.includeRecharge && sol.batteryNominalKwh != null) {
        final limit = sol.maximumChargeCurrent == null
            ? 'O limite máximo de corrente de recarga não é conhecido.'
            : 'Limite de recarga: ${fmt(sol.maximumChargeCurrent, 0)} A, cerca de ${fmt(sol.maximumChargePower, 2)} kW.';
        items.add((
          'Encher a bateria',
          'O banco tem ${fmt(sol.batteryNominalKwh, 2)} kWh no total (${fmt(sol.effectiveBatteryKwh, 2)} kWh estimados de verdade). Da reserva de ${fmt(sol.minimumSocPercent, 0)}% até 100% são ${fmt(sol.rechargeStoredKwh, 2)} kWh guardados e ${fmt(sol.rechargeSolarKwh, 2)} kWh vindos das placas, com ${fmt(sol.batteryChargeEfficiency * 100, 0)}% de rendimento ao carregar. A perda do carregador das placas não é conhecida: foi tratada como zero, então é um mínimo otimista. $limit A conta por média do dia não mostra a hora a hora nem a corrente caindo perto de 100%.',
        ));
      } else if (sol.includeRecharge) {
        items.add((
          'Encher a bateria',
          'A recarga foi marcada, mas falta cadastrar a tensão, a capacidade e a quantidade de baterias deste inversor.',
        ));
      }
    }
    if (c != null) {
      final s = c.solar;
      String f(Object? value, int decimals) => fmt(value, decimals);
      final end = s['daylight_end_hour'];
      items.add((
        'Placas pelo sol hora a hora',
        jsTruthy(s['hourly_profile_available'])
            ? 'Perfil do sol hora a hora (${jsTruthy(s['yield_source']) ? s['yield_source'] : 'histórico'}${jsTruthy(s['profile_period']) ? ', ${s['profile_period']}' : ''}): rende ${f(s['day_window_yield_kwh_per_kwp'], 2)} kWh por kW de placas nas horas de sol escolhidas e ${f(s['post_window_yield_kwh_per_kwp'], 2)} depois delas. O consumo médio depois das horas de sol, ainda com luz, é ${f(s['post_window_consumption_kwh'], 2)} kWh${end == null ? '' : ' (luz do sol estimada até ${hourText(jsNumber(end).round() + 1)})'}. ${c.includeRecharge && s['battery_energy_at_window_end_kwh'] != null ? 'Ao fim das horas de sol, ${f(s['battery_energy_at_window_end_kwh'], 2)} kWh da bateria já foram recuperados.' : ''}${_daylightSentence(c)}'
            : 'O perfil do sol hora a hora não está disponível. O consumo pode ser dimensionado pela média do dia, mas não há confirmação de que a recarga acontece em sequência.',
      ));
      final b = c.battery;
      if (b != null && jsTruthy(b['topology_operational'])) {
        items.add((
          'Bateria',
          'Banco cadastrado: ${f(b['nominal_kwh'], 2)} kWh no total, ${f(b['usable_kwh'], 2)} kWh que dá para usar. Da bateria até a tomada chegam ${f(jsNumber(b['dc_ac_efficiency']) * 100, 0)}% da energia (perda do inversor) e ${f(jsNumber(b['battery_discharge_efficiency']) * 100, 0)}% saem da própria bateria${b['battery_charge_efficiency'] == null ? '; a perda ao carregar a bateria não está cadastrada e foi tratada como zero' : ''}.${c.requiredBankKwh == null ? '' : ' Para ${f(c.targetHours, 0)} h, o banco precisaria ter cerca de ${f(c.requiredBankKwh, 2)} kWh no total.'}',
        ));
      }
    }
    if (model.plant) {
      items.add((
        'Planta inteira',
        'O total de placas é a soma das contas de cada inversor. Cada banco continua independente: não somamos baterias entre inversores. A recarga depende de ter o histórico hora a hora completo e o perfil do sol.',
      ));
    }
    items.add((
      'Por que duas contas de placas?',
      '“E se eu mudar as placas?” usa a média do sol do mês. “Quantas placas dariam conta?” usa o sol hora a hora e o consumo em sequência. Por isso os números podem ser um pouco diferentes.',
    ));
    items.add((
      'Limites',
      'São estimativas com médias: não preveem o tempo nem mudanças no consumo e não garantem cada hora do dia. Nada aqui altera o seu cadastro. Confira os limites de potência e a ligação das placas no inversor antes de instalar.',
    ));
    return ReportFold(
      key: const ValueKey('simulation-sources'),
      title: 'De onde vêm esses números',
      children: [
        for (final (title, text) in items)
          ReportOriginNote(title: title, text: text),
      ],
    );
  }
}

/// What the server's `daylight_consumption_kwh` really is: the average
/// consumption of every hour that has sun (from the first to the last hour
/// with light), not only of the sun hours chosen. It is what goes into "Energia
/// a gerar por dia" next to the recharge, so it is explained where the numbers
/// come from instead of being called "consumo das horas de sol".
String _daylightSentence(InverterSim c) {
  final s = c.solar;
  final kwh = s['daylight_consumption_kwh'];
  final first = s['daylight_start_hour'];
  final last = s['daylight_end_hour'];
  if (!c.includeRecharge ||
      !jsTruthy(s['hourly_load_coverage_complete']) ||
      !jsIsNum(kwh) ||
      first == null ||
      last == null) {
    return '';
  }
  return ' Somando o consumo médio de todas as horas com luz do sol (das ${hourText(jsNumber(first).round())} às ${hourText(jsNumber(last).round() + 1)}) dá ${fmt(kwh, 2)} kWh. É mais do que o consumo das horas de sol escolhidas, porque a luz começa antes e termina depois delas; é esse consumo, mais a recarga, que as placas precisam cobrir por dia.';
}
