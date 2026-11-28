import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../reports/common/sun_rest_style.dart';
import '../reports/day/day_style.dart';
import 'equipment_facts.dart';

/// The colors of "Sistema": sun gold, battery red when it gives energy and
/// green when it takes it, grid green, house slate and the alert red (the same
/// as the whole product), lightened where the dark theme needs contrast.
class SystemColors {
  const SystemColors._({
    required this.dark,
    required this.report,
    required this.sunRest,
    required this.inverter,
    required this.inverterSoft,
    required this.batterySoft,
    required this.homeSoft,
    required this.gridSoft,
    required this.badSoft,
    required this.badBorder,
    required this.track,
    required this.photoFrom,
    required this.photoTo,
  });

  factory SystemColors.of(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final report = ReportPalette.of(context);
    Color tint(Color color, double alpha) => color.withValues(alpha: alpha);
    return SystemColors._(
      dark: dark,
      report: report,
      sunRest: SunRestColors.of(context),
      inverter: dark ? theme.colorScheme.primary : AppTheme.green,
      inverterSoft: dark
          ? tint(theme.colorScheme.primary, 0.16)
          : const Color(0xFFE8F0E4),
      batterySoft: dark ? tint(report.charging, 0.16) : const Color(0xFFE5F6EC),
      homeSoft: dark ? tint(report.home, 0.16) : const Color(0xFFE8EEEA),
      gridSoft: dark ? tint(report.grid, 0.16) : const Color(0xFFE6F1DC),
      badSoft: dark ? tint(report.absent, 0.16) : const Color(0xFFFBECE8),
      badBorder: dark ? tint(report.absent, 0.42) : const Color(0xFFEFC4BD),
      track: dark ? const Color(0x1FFFFFFF) : const Color(0xFFE6EBE2),
      photoFrom: dark ? const Color(0xFF243027) : const Color(0xFFF7FAF4),
      photoTo: dark ? const Color(0xFF1B241D) : const Color(0xFFEAF1E5),
    );
  }

  final bool dark;
  final ReportPalette report;
  final SunRestColors sunRest;
  final Color inverter;
  final Color inverterSoft;
  final Color batterySoft;
  final Color homeSoft;
  final Color gridSoft;
  final Color badSoft;
  final Color badBorder;

  /// The empty part of the charge bar.
  final Color track;
  final Color photoFrom;
  final Color photoTo;

  Color get sun => report.sun;
  Color get sunSoft => sunRest.sunSoft;
  Color get charging => report.charging;
  Color get discharging => report.battery;
  Color get grid => report.grid;
  Color get home => report.home;

  /// The red of an alert, in a tone that reads as text.
  Color get bad => report.absentInk;

  /// The green of a figure about a battery that charges, readable as text.
  Color get chargeInk => dark ? report.charging : const Color(0xFF00763A);

  /// What each step of the chain is drawn with.
  ({Color ink, Color soft, Color link}) of(NodeKind kind) => switch (kind) {
    NodeKind.sun => (
      ink: sun,
      soft: sunSoft,
      link: dark ? sun.withValues(alpha: 0.5) : const Color(0xFFE3CF93),
    ),
    NodeKind.inverter => (
      ink: inverter,
      soft: inverterSoft,
      link: dark ? inverter.withValues(alpha: 0.5) : const Color(0xFFC5D9B6),
    ),
    NodeKind.battery => (
      ink: charging,
      soft: batterySoft,
      link: dark ? charging.withValues(alpha: 0.5) : const Color(0xFFA8DCBD),
    ),
    NodeKind.house => (
      ink: home,
      soft: homeSoft,
      link: dark ? home.withValues(alpha: 0.5) : const Color(0xFFC4D0C9),
    ),
    NodeKind.grid => (
      ink: grid,
      soft: gridSoft,
      link: dark ? grid.withValues(alpha: 0.5) : const Color(0xFFC5D9B6),
    ),
  };

  /// The color of the battery by what it does now: red when it gives energy
  /// to the house, green when it takes some, green too when it just waits.
  Color batteryColor(BatteryDirection direction) =>
      direction == BatteryDirection.discharging ? discharging : charging;
}

/// A line with `**bold**` parts (see equipment_facts.dart).
class MarkedText extends StatelessWidget {
  const MarkedText(this.text, {super.key, this.style, this.boldColor});

  final String text;
  final TextStyle? style;
  final Color? boldColor;

  @override
  Widget build(BuildContext context) {
    final base = style ?? Theme.of(context).textTheme.bodySmall!;
    final parts = text.split('**');
    return Text.rich(
      TextSpan(
        children: [
          for (var i = 0; i < parts.length; i++)
            if (parts[i].isNotEmpty)
              TextSpan(
                text: parts[i],
                style: i.isOdd
                    ? TextStyle(
                        fontWeight: FontWeight.w700,
                        color:
                            boldColor ??
                            Theme.of(context).colorScheme.onSurface,
                      )
                    : null,
              ),
        ],
      ),
      style: base,
    );
  }
}

/// A round chip: the state of the reading, what is registered, an alert.
class SystemChip extends StatelessWidget {
  const SystemChip(this.fact, {super.key});

  final ChipFact fact;

  @override
  Widget build(BuildContext context) {
    final colors = SystemColors.of(context);
    final run = colors.sunRest;
    final (Color ink, Color fill, Color? border) = switch (fact.kind) {
      ChipKind.good => (run.okInk, run.okSoft, null),
      ChipKind.warn => (run.warn, run.warnSoft, run.warnBorder),
      ChipKind.bad => (colors.bad, colors.badSoft, null),
      ChipKind.neutral => (run.restInk, run.soft, null),
    };
    final icon = switch (fact.icon) {
      ChipIcon.check => Icons.check_rounded,
      ChipIcon.warning => Icons.warning_amber_rounded,
      _ => null,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(99),
        border: border == null ? null : Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (fact.icon == ChipIcon.dot)
            Padding(
              padding: const EdgeInsets.only(top: 5, right: 6),
              child: Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: fact.kind == ChipKind.good ? colors.grid : ink,
                  shape: BoxShape.circle,
                ),
              ),
            )
          else if (icon != null)
            Padding(
              padding: const EdgeInsets.only(top: 1, right: 6),
              child: Icon(icon, size: 16, color: ink),
            ),
          Flexible(
            child: Text(
              fact.text,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.3,
                fontWeight: FontWeight.w600,
                color: ink,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
