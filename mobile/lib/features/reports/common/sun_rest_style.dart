import 'package:flutter/material.dart';

import '../day/day_style.dart';

/// Colors and small parts of Histórico and Planejamento: "Horas de sol" in
/// gold and "Resto do dia" in slate, as on the website, lightened where the
/// dark theme needs the contrast.
class SunRestColors {
  const SunRestColors._({
    required this.palette,
    required this.dark,
    required this.sunInk,
    required this.sunSoft,
    required this.sunBorder,
    required this.restInk,
    required this.restSoft,
    required this.restBorder,
    required this.panelsSoft,
    required this.panelsBorder,
    required this.warn,
    required this.warnSoft,
    required this.warnBorder,
    required this.okInk,
    required this.okSoft,
    required this.okBorder,
    required this.ink,
    required this.muted,
    required this.faint,
    required this.rule,
    required this.surface,
    required this.soft,
  });

  factory SunRestColors.of(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final scheme = theme.colorScheme;
    final palette = dark ? ReportPalette.dark : ReportPalette.light;
    Color tint(Color color, double alpha) => color.withValues(alpha: alpha);
    return SunRestColors._(
      palette: palette,
      dark: dark,
      sunInk: palette.sunInk,
      sunSoft: dark ? tint(palette.sun, 0.16) : const Color(0xFFF7EDD2),
      sunBorder: dark ? tint(palette.sun, 0.42) : const Color(0xFFEAD9A3),
      restInk: dark ? const Color(0xFFC5D3CA) : const Color(0xFF3D4D43),
      restSoft: dark ? tint(palette.home, 0.16) : const Color(0xFFE8EEEA),
      restBorder: dark ? tint(palette.home, 0.4) : const Color(0xFFCFDAD3),
      panelsSoft: dark ? tint(palette.grid, 0.16) : const Color(0xFFF1F7EA),
      panelsBorder: dark ? tint(palette.grid, 0.4) : const Color(0xFFD8E6CC),
      warn: dark ? const Color(0xFFF0CF84) : const Color(0xFF8A6A2C),
      warnSoft: dark ? const Color(0x33E0AD3C) : const Color(0xFFFDF6E6),
      warnBorder: dark ? const Color(0x66E0AD3C) : const Color(0xFFF0E2BF),
      okInk: dark ? palette.gridInk : const Color(0xFF416F2C),
      okSoft: dark ? tint(palette.grid, 0.18) : const Color(0xFFE6F1DC),
      okBorder: dark ? tint(palette.grid, 0.4) : const Color(0xFFCFE3BD),
      ink: scheme.onSurface,
      muted: scheme.onSurfaceVariant,
      faint: scheme.onSurfaceVariant.withValues(alpha: 0.75),
      rule: scheme.outlineVariant,
      surface: scheme.surface,
      soft: scheme.surfaceContainerHighest.withValues(alpha: dark ? 0.4 : 0.55),
    );
  }

  final ReportPalette palette;
  final bool dark;
  final Color sunInk;
  final Color sunSoft;
  final Color sunBorder;
  final Color restInk;
  final Color restSoft;
  final Color restBorder;
  final Color panelsSoft;
  final Color panelsBorder;
  final Color warn;
  final Color warnSoft;
  final Color warnBorder;
  final Color okInk;
  final Color okSoft;
  final Color okBorder;
  final Color ink;
  final Color muted;
  final Color faint;
  final Color rule;
  final Color surface;

  /// The grey panel behind a reading.
  final Color soft;

  Color get sun => palette.sun;
  Color get rest => palette.home;

  /// The line of what the panels generated.
  Color get panels => palette.grid;
}

/// The big figure of a card: "9,10 kWh".
class BigNumber extends StatelessWidget {
  const BigNumber({
    required this.value,
    required this.unit,
    super.key,
    this.size = 48,
    this.unitSize = 15,
  });

  final String value;
  final String unit;
  final double size;
  final double unitSize;

  @override
  Widget build(BuildContext context) {
    final colors = SunRestColors.of(context);
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: value,
            style: TextStyle(
              fontSize: size,
              height: 1.05,
              fontWeight: FontWeight.w500,
              letterSpacing: -size / 30,
              color: colors.ink,
              fontFeatures: const [FontFeature.proportionalFigures()],
            ),
          ),
          if (unit.isNotEmpty)
            TextSpan(
              text: ' $unit',
              style: TextStyle(
                fontSize: unitSize,
                fontWeight: FontWeight.w400,
                color: colors.muted,
              ),
            ),
        ],
      ),
    );
  }
}

/// "Horas de sol" or "Resto do dia" with its figure and a line or two under.
class SunRestBox extends StatelessWidget {
  const SunRestBox({
    required this.sun,
    required this.value,
    required this.unit,
    required this.lines,
    super.key,
    this.valueSize = 24,
    this.emptyText,
  });

  final bool sun;
  final String value;
  final String unit;
  final List<String> lines;
  final double valueSize;

  /// Said instead of the figure when there is nothing to average yet ("Ainda
  /// sem dias completos para a média."): no "—", no "0 dias completos".
  final String? emptyText;

  @override
  Widget build(BuildContext context) {
    final colors = SunRestColors.of(context);
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
      decoration: BoxDecoration(
        color: sun ? colors.sunSoft : colors.restSoft,
        border: Border.all(color: sun ? colors.sunBorder : colors.restBorder),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: sun ? colors.sun : colors.rest,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  sun ? 'Horas de sol' : 'Resto do dia',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: colors.ink,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (emptyText == null)
            BigNumber(value: value, unit: unit, size: valueSize, unitSize: 12.5)
          else
            Text(
              emptyText!,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                height: 1.3,
                color: colors.ink,
              ),
            ),
          for (final line in lines) ...[
            const SizedBox(height: 4),
            Text(
              line,
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 12.5,
                color: colors.muted,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// A small round label: the tag of a bar or "dados completos".
class ReportPill extends StatelessWidget {
  const ReportPill({
    required this.text,
    required this.ink,
    required this.fill,
    required this.border,
    super.key,
    this.bold = true,
  });

  factory ReportPill.sun(BuildContext context, String text) {
    final c = SunRestColors.of(context);
    return ReportPill(
      text: text,
      ink: c.sunInk,
      fill: c.sunSoft,
      border: c.sunBorder,
    );
  }

  factory ReportPill.rest(BuildContext context, String text) {
    final c = SunRestColors.of(context);
    return ReportPill(
      text: text,
      ink: c.restInk,
      fill: c.restSoft,
      border: c.restBorder,
    );
  }

  factory ReportPill.warn(BuildContext context, String text) {
    final c = SunRestColors.of(context);
    return ReportPill(
      text: text,
      ink: c.warn,
      fill: c.warnSoft,
      border: c.warnBorder,
    );
  }

  factory ReportPill.ok(BuildContext context, String text) {
    final c = SunRestColors.of(context);
    return ReportPill(
      text: text,
      ink: c.okInk,
      fill: c.okSoft,
      border: c.okBorder,
      bold: false,
    );
  }

  final String text;
  final Color ink;
  final Color fill;
  final Color border;
  final bool bold;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
    decoration: BoxDecoration(
      color: fill,
      border: Border.all(color: border),
      borderRadius: BorderRadius.circular(99),
    ),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 12,
        height: 1.3,
        fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
        color: ink,
      ),
    ),
  );
}

/// The swatch and the word of a legend.
class LegendKey extends StatelessWidget {
  const LegendKey({required this.label, required this.swatch, super.key});

  final String label;
  final Widget swatch;

  /// A filled square.
  static Widget box(Color color, {bool hatched = false}) => Container(
    width: 14,
    height: 12,
    decoration: BoxDecoration(
      color: hatched ? color.withValues(alpha: 0.42) : color,
      borderRadius: BorderRadius.circular(4),
    ),
    child: hatched ? CustomPaint(painter: _HatchSwatch(color: color)) : null,
  );

  /// A line, dashed or solid.
  static Widget line(Color color, {bool dashed = false}) => SizedBox(
    width: 16,
    height: 12,
    child: CustomPaint(
      painter: _LineSwatch(color: color, dashed: dashed),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final colors = SunRestColors.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        swatch,
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            label,
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(fontSize: 12.5, color: colors.muted),
          ),
        ),
      ],
    );
  }
}

class _HatchSwatch extends CustomPainter {
  const _HatchSwatch({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(4)),
    );
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.7)
      ..strokeWidth = 1.5;
    for (var x = -size.height; x < size.width; x += 5) {
      canvas.drawLine(
        Offset(x, size.height),
        Offset(x + size.height, 0),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_HatchSwatch old) => old.color != color;
}

class _LineSwatch extends CustomPainter {
  const _LineSwatch({required this.color, required this.dashed});

  final Color color;
  final bool dashed;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = dashed ? 2 : 3;
    final y = size.height / 2;
    if (!dashed) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
      return;
    }
    for (var x = 0.0; x < size.width; x += 5) {
      canvas.drawLine(
        Offset(x, y),
        Offset((x + 3).clamp(0, size.width), y),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_LineSwatch old) =>
      old.color != color || old.dashed != dashed;
}

/// A card that folds away: "De onde vêm esses números", "Ver … em tabela".
class ReportFold extends StatelessWidget {
  const ReportFold({
    required this.title,
    required this.children,
    super.key,
    this.childrenPadding = const EdgeInsets.fromLTRB(16, 0, 16, 16),
  });

  final String title;
  final List<Widget> children;
  final EdgeInsetsGeometry childrenPadding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: theme.copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 16),
          childrenPadding: childrenPadding,
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          title: Text(title, style: theme.textTheme.titleMedium),
          children: children,
        ),
      ),
    );
  }
}
