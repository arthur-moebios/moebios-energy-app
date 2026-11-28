import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../common/sun_rest_style.dart';
import '../day/day_style.dart';
import 'modes_plan.dart';

/// The colors of "Modos": sun gold, battery red, grid green, house slate (the
/// same as the whole product), the line of each mode on the chart, and the
/// bars of the reserve. Lightened where the dark theme needs contrast.
class ModesColors {
  const ModesColors._({
    required this.sun,
    required this.battery,
    required this.grid,
    required this.gridSoft,
    required this.hold,
    required this.holdBest,
    required this.lines,
    required this.otherLine,
  });

  static const _light = ModesColors._(
    sun: Color(0xFFC9962B),
    battery: Color(0xFFE53935),
    grid: Color(0xFF609341),
    gridSoft: Color(0xFFB7D0A6),
    hold: Color(0xFF4A5B4F),
    holdBest: Color(0xFF203126),
    lines: {
      'sbu': Color(0xFF203126),
      'sub': Color(0xFF2B6F97),
      'uti': Color(0xFF8A5A9E),
    },
    otherLine: Color(0xFF5E7165),
  );

  static const _dark = ModesColors._(
    sun: Color(0xFFE0AD3C),
    battery: Color(0xFFEF5350),
    grid: Color(0xFF7FB85C),
    gridSoft: Color(0xFF3F5B31),
    hold: Color(0xFF8FA597),
    holdBest: Color(0xFFDCE8E0),
    lines: {
      'sbu': Color(0xFFE3ECE6),
      'sub': Color(0xFF6DB3DE),
      'uti': Color(0xFFCB9ADD),
    },
    otherLine: Color(0xFF9FB3A6),
  );

  static ModesColors of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? _dark : _light;

  final Color sun;
  final Color battery;
  final Color grid;

  /// The part of the grid bar that recharges the battery.
  final Color gridSoft;

  /// The reserve bar, and the one of the mode that keeps the most.
  final Color hold;
  final Color holdBest;
  final Map<String, Color> lines;
  final Color otherLine;

  /// The line of a scenario on the chart (the same color with or without the
  /// simulated panels; those are dashed).
  Color lineOf(String key) => lines[baseKey(key)] ?? otherLine;
}

/// The head of a question: the title, the line under it and "estimativa".
class ModesHead extends StatelessWidget {
  const ModesHead(this.head, {super.key});

  final CardHead head;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = SunRestColors.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(
                  head.title,
                  style: theme.textTheme.titleMedium?.copyWith(height: 1.3),
                ),
              ),
              if (head.sub != null) ...[
                const SizedBox(height: 3),
                Text(
                  head.sub!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 12.5,
                    height: 1.45,
                    color: colors.muted,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (head.estimate) ...[
          const SizedBox(width: 10),
          ReportPill.sun(context, 'estimativa'),
        ],
      ],
    );
  }
}

/// The big figure of a question, with the line that says what it is.
class ModesHero extends StatelessWidget {
  const ModesHero(this.hero, {super.key});

  final HeroData hero;

  @override
  Widget build(BuildContext context) {
    final colors = SunRestColors.of(context);
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: hero.good ? colors.okSoft : colors.restSoft,
        border: Border.all(
          color: hero.good ? colors.okBorder : colors.restBorder,
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: hero.big,
                  style: TextStyle(
                    fontSize: 34,
                    height: 1.05,
                    fontWeight: FontWeight.w500,
                    letterSpacing: -1,
                    color: colors.ink,
                    fontFeatures: const [ui.FontFeature.proportionalFigures()],
                  ),
                ),
                if (hero.unit != null)
                  TextSpan(
                    text: ' ${hero.unit}',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w400,
                      color: colors.muted,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          ModesSentence(
            hero.caption,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontSize: 13,
              height: 1.5,
              color: colors.ink,
            ),
          ),
        ],
      ),
    );
  }
}

/// A sentence with bold pieces.
class ModesSentence extends StatelessWidget {
  const ModesSentence(this.spans, {super.key, this.style});

  final List<Span> spans;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final base = style ?? Theme.of(context).textTheme.bodyMedium;
    return Text.rich(
      TextSpan(
        children: [
          for (final span in spans)
            TextSpan(
              text: span.text,
              style: span.bold
                  ? const TextStyle(fontWeight: FontWeight.w700)
                  : null,
            ),
        ],
      ),
      style: base,
    );
  }
}

/// "no inversor: SBU": what the inverter calls the mode on its own screen.
class ModeCode extends StatelessWidget {
  const ModeCode(this.text, {super.key, this.big = false});

  final String text;
  final bool big;

  @override
  Widget build(BuildContext context) {
    final colors = SunRestColors.of(context);
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: big ? 10 : 8,
        vertical: big ? 3 : 2,
      ),
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border.all(color: colors.rule),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: big ? 12.5 : 11.5,
          height: 1.4,
          fontWeight: FontWeight.w600,
          color: colors.muted,
        ),
      ),
    );
  }
}

/// "agora", "menos rede", "mais reserva".
class ModePill extends StatelessWidget {
  const ModePill(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = SunRestColors.of(context);
    return ReportPill(
      text: text,
      ink: colors.okInk,
      fill: colors.okSoft,
      border: colors.okBorder,
    );
  }
}

/// A dot and the word of a legend.
class ModesLegend extends StatelessWidget {
  const ModesLegend(this.items, {super.key});

  final List<(Color, String)> items;

  @override
  Widget build(BuildContext context) {
    final colors = SunRestColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Wrap(
        spacing: 16,
        runSpacing: 4,
        children: [
          for (final (color, label) in items)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _Dot(color),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    style: TextStyle(fontSize: 12.5, color: colors.muted),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot(this.color);

  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 11,
    height: 11,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(3),
    ),
  );
}

/// The title of a group inside a card ("Hoje, sem placas").
class ModesGroupTitle extends StatelessWidget {
  const ModesGroupTitle(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) {
    final colors = SunRestColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 4),
      child: Semantics(
        header: true,
        child: Text(
          title,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            height: 1.35,
            color: colors.restInk,
          ),
        ),
      ),
    );
  }
}

/// A card of "Modos".
class ModesCard extends StatelessWidget {
  const ModesCard({required this.children, super.key, this.tint, this.border});

  final List<Widget> children;
  final Color? tint;
  final Color? border;

  @override
  Widget build(BuildContext context) => ReportCard(
    tint: tint,
    borderColor: border,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );
}

/// Keeps the dash pattern of the chart in one place.
List<Offset> dashSpans(double length) {
  final spans = <Offset>[];
  for (var at = 0.0; at < length; at += 13) {
    spans.add(Offset(at, math.min(at + 9, length)));
  }
  return spans;
}
