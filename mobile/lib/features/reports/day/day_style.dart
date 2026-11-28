import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show NumberFormat;

/// Colors of "Meu dia" and "Previsão": the same convention as the website
/// (house on battery red, battery charging green, grid green, sun gold, house
/// slate, no energy dark red), lightened where the dark theme needs contrast.
class ReportPalette {
  const ReportPalette._({
    required this.battery,
    required this.batteryInk,
    required this.charging,
    required this.grid,
    required this.gridInk,
    required this.sun,
    required this.sunInk,
    required this.home,
    required this.absent,
    required this.absentInk,
    required this.night,
    required this.rain,
  });

  static const ReportPalette light = ReportPalette._(
    battery: Color(0xFFE53935),
    batteryInk: Color(0xFFA91F28),
    charging: Color(0xFF00A651),
    grid: Color(0xFF609341),
    gridInk: Color(0xFF416F2C),
    sun: Color(0xFFC9962B),
    sunInk: Color(0xFF7A5C1A),
    home: Color(0xFF5E7165),
    absent: Color(0xFFA33529),
    absentInk: Color(0xFFA33529),
    night: Color(0xFFE6E9EF),
    rain: Color(0xFF2F6F9A),
  );

  static const ReportPalette dark = ReportPalette._(
    battery: Color(0xFFEF5350),
    batteryInk: Color(0xFFFF9C97),
    charging: Color(0xFF2ECF79),
    grid: Color(0xFF7FB85C),
    gridInk: Color(0xFFA9D88C),
    sun: Color(0xFFE0AD3C),
    sunInk: Color(0xFFF1CB78),
    home: Color(0xFF9FB3A6),
    absent: Color(0xFFD65A4C),
    absentInk: Color(0xFFFFA89C),
    night: Color(0xFF0D130F),
    rain: Color(0xFF7FB4DA),
  );

  static ReportPalette of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? dark : light;

  /// House fed by the battery.
  final Color battery;
  final Color batteryInk;

  /// Battery being charged.
  final Color charging;
  final Color grid;
  final Color gridInk;
  final Color sun;
  final Color sunInk;
  final Color home;

  /// No grid / no energy.
  final Color absent;
  final Color absentInk;

  /// Shading of the night hours in the sun curves.
  final Color night;
  final Color rain;
}

final _decimal0 = NumberFormat.decimalPatternDigits(
  locale: 'pt_BR',
  decimalDigits: 0,
);
final _decimal1 = NumberFormat.decimalPatternDigits(
  locale: 'pt_BR',
  decimalDigits: 1,
);
final _decimal2 = NumberFormat.decimalPatternDigits(
  locale: 'pt_BR',
  decimalDigits: 2,
);

/// "22,1".
String oneDecimalText(num value) => _decimal1.format(value);

/// "1.711" / "27".
String wholeText(num value) => _decimal0.format(value);

/// "1.711 W".
String wattsText(num? value) =>
    value == null ? '—' : '${_decimal0.format(value.round())} W';

/// Rounded to tens above 100 W: a forecast is not that precise.
String approxWattsText(num value) =>
    wattsText(value >= 100 ? (value / 10).round() * 10 : value);

/// "7,6" / "0,41" / "14": two decimals below 1 kWh, none from 10 kWh on.
String kwhNumber(num value, {bool compact = false}) {
  if (value.abs() < 1) {
    return _decimal2.format(value);
  }
  if (compact && value.abs() >= 10) {
    return _decimal0.format(value);
  }
  return _decimal1.format(value);
}

String kwhText(num? value, {bool compact = false}) =>
    value == null ? '—' : '${kwhNumber(value, compact: compact)} kWh';

String percentText(num value) => '${_decimal0.format(value.round())}%';

/// "9 h 38 min", "2 h", "45 min", "0 min".
String durationText(num minutes) {
  final total = minutes.round();
  if (total < 1) {
    return '0 min';
  }
  final hours = total ~/ 60;
  final rest = total % 60;
  if (hours == 0) {
    return '$rest min';
  }
  return rest == 0 ? '$hours h' : '$hours h $rest min';
}

/// "cerca de" durations of the forecast: half hours up to a day, then days and
/// whole hours.
String approxDurationText(double hours) {
  if (hours < 1) {
    final minutes = ((hours * 60) / 5).round() * 5;
    return '${minutes < 5 ? 5 : minutes} min';
  }
  if (hours >= 24) {
    final whole = hours.round();
    final days = whole ~/ 24;
    final rest = whole % 24;
    final unit = days > 1 ? 'dias' : 'dia';
    return rest == 0 ? '$days $unit' : '$days $unit e $rest h';
  }
  final halves = (hours * 2).round();
  final whole = halves ~/ 2;
  return halves.isEven ? '$whole h' : '$whole h 30 min';
}

/// "03:07" for an epoch (seconds) seen from a fixed UTC offset in minutes
/// (Brasília is -180 all year).
String clockText(num epochSeconds, int offsetMinutes) {
  final moment = DateTime.fromMillisecondsSinceEpoch(
    (epochSeconds * 1000).round(),
    isUtc: true,
  ).add(Duration(minutes: offsetMinutes));
  final hour = moment.hour.toString().padLeft(2, '0');
  final minute = moment.minute.toString().padLeft(2, '0');
  return '$hour:$minute';
}

/// Card used by every block of both views, in the look of the rest of the app.
class ReportCard extends StatelessWidget {
  const ReportCard({
    required this.child,
    super.key,
    this.tint,
    this.borderColor,
    this.padding = const EdgeInsets.all(16),
  });

  final Widget child;
  final Color? tint;
  final Color? borderColor;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: tint,
      shape: borderColor == null
          ? null
          : RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
              side: BorderSide(color: borderColor!),
            ),
      child: Padding(padding: padding, child: child),
    );
  }
}

/// Segmented switch of the inverters (or days); the app's own chips are used by
/// the section selector above, so this one looks different on purpose.
class ReportSegmented extends StatelessWidget {
  const ReportSegmented({
    required this.labels,
    required this.selected,
    required this.onSelected,
    super.key,
    this.semanticsLabel,
    this.lastFitsContent = false,
  });

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelected;
  final String? semanticsLabel;

  /// The last label takes only the room its words need (an option that is
  /// not an inverter, like "Planta inteira") and the others share the rest.
  final bool lastFitsContent;

  /// Whether every one of [labels] fits whole in a row [maxWidth] wide, the
  /// last taking only its own room when [lastFitsContent]. A name is never
  /// cut: when it would be, the screen lets the person pick from a list.
  static bool labelsFit(
    BuildContext context,
    List<String> labels,
    double maxWidth, {
    bool lastFitsContent = false,
  }) {
    if (labels.isEmpty) {
      return true;
    }
    final style = (Theme.of(context).textTheme.bodyMedium ?? const TextStyle())
        .merge(const TextStyle(fontSize: 14, fontWeight: FontWeight.w700));
    final scaler = MediaQuery.textScalerOf(context);
    // The room an item takes around its words: 16 on each side.
    double room(String text) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      return painter.width + 34;
    }

    // 4 of padding on each side of the row and 4 between the items.
    final inner = maxWidth - 8 - 4.0 * (labels.length - 1);
    if (!lastFitsContent) {
      final share = inner / labels.length;
      return labels.every((label) => room(label) <= share);
    }
    final shared = labels.sublist(0, labels.length - 1);
    final left = inner - room(labels.last);
    if (shared.isEmpty) {
      return left >= 0;
    }
    return shared.every((label) => room(label) <= left / shared.length);
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Semantics(
      container: true,
      label: semanticsLabel,
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: dark
              ? Colors.black.withValues(alpha: 0.28)
              : const Color(0xFFE9EEE5),
          borderRadius: BorderRadius.circular(16),
        ),
        child: labels.length <= 3
            ? Row(
                children: [
                  for (var i = 0; i < labels.length; i++) ...[
                    if (i > 0) const SizedBox(width: 4),
                    if (lastFitsContent && i == labels.length - 1)
                      _SegmentedItem(
                        label: labels[i],
                        selected: i == selected,
                        onTap: () => onSelected(i),
                      )
                    else
                      Expanded(
                        child: _SegmentedItem(
                          label: labels[i],
                          selected: i == selected,
                          onTap: () => onSelected(i),
                        ),
                      ),
                  ],
                ],
              )
            : Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (var i = 0; i < labels.length; i++)
                    _SegmentedItem(
                      label: labels[i],
                      selected: i == selected,
                      onTap: () => onSelected(i),
                      minWidth: 96,
                    ),
                ],
              ),
      ),
    );
  }
}

class _SegmentedItem extends StatelessWidget {
  const _SegmentedItem({
    required this.label,
    required this.selected,
    required this.onTap,
    this.minWidth = 0,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final double minWidth;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: selected
            ? (dark ? scheme.surfaceContainerHighest : Colors.white)
            : Colors.transparent,
        elevation: selected ? 1 : 0,
        shadowColor: Colors.black26,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: 44, minWidth: minWidth),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Center(
                widthFactor: 1,
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected
                        ? (dark ? scheme.primary : const Color(0xFF2E6B43))
                        : scheme.onSurfaceVariant,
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

/// Round chip with a bold value, tinted by meaning (never color alone: the
/// words say the same).
class ReportChip extends StatelessWidget {
  const ReportChip({
    required this.text,
    super.key,
    this.value,
    this.color,
    this.ink,
    this.icon,
  });

  final String text;
  final String? value;
  final Color? color;
  final Color? ink;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final foreground = ink ?? scheme.onSurface;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
      decoration: BoxDecoration(
        color: color == null
            ? scheme.surfaceContainerHighest.withValues(alpha: 0.5)
            : color!.withValues(alpha: 0.14),
        border: Border.all(
          color: color == null
              ? scheme.outlineVariant
              : color!.withValues(alpha: 0.38),
        ),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 15, color: foreground),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: text),
                  if (value != null) ...[
                    const TextSpan(text: ' '),
                    TextSpan(
                      text: value,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ],
                ],
              ),
              style: TextStyle(fontSize: 13.5, height: 1.3, color: foreground),
            ),
          ),
        ],
      ),
    );
  }
}

/// Collapsed "De onde vêm esses números" box shared by both views.
class ReportOrigin extends StatelessWidget {
  const ReportOrigin({required this.children, super.key});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: theme.copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          key: const ValueKey('report-origin'),
          tilePadding: const EdgeInsets.symmetric(horizontal: 16),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          title: Text(
            'De onde vêm esses números',
            style: theme.textTheme.titleMedium,
          ),
          children: children,
        ),
      ),
    );
  }
}

class ReportOriginNote extends StatelessWidget {
  const ReportOriginNote({required this.title, required this.text, super.key});

  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            text,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
