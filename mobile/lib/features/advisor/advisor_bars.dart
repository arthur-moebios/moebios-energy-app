import 'package:flutter/material.dart';

import '../live/live_palette.dart';
import 'advisor_models.dart';

/// The bars under the text of an advisory: the label on the left, a bar as
/// long as its value (the longest bar of the card is the whole track) and the
/// value, as the server wrote it, on the right.
///
/// Labels and values take the room they need, each column as wide as its
/// longest text (up to a third of the width, then the text goes on to the
/// next line, never cut), so the bars line up and keep their room with a big
/// system font.
class AdvisoryBars extends StatelessWidget {
  const AdvisoryBars({required this.bars, super.key});

  final List<AdvisoryBar> bars;

  /// "Agora: 1.500 W. Normal: 600 W." for a screen reader.
  static String spokenOf(List<AdvisoryBar> bars) =>
      bars.map((bar) => bar.spoken).join('. ');

  static const double _barHeight = 10;
  static const double _gap = 10;

  @override
  Widget build(BuildContext context) {
    if (bars.isEmpty) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    final palette = LivePalette.of(context);
    final longest = bars.fold<double>(
      0,
      (most, bar) => bar.value > most ? bar.value : most,
    );
    final track = theme.colorScheme.onSurface.withValues(
      alpha: theme.brightness == Brightness.dark ? 0.14 : 0.09,
    );
    final labelStyle = theme.textTheme.bodySmall?.copyWith(
      fontWeight: FontWeight.w700,
      color: theme.colorScheme.onSurfaceVariant,
    );
    final valueStyle = theme.textTheme.bodyMedium?.copyWith(
      fontWeight: FontWeight.w800,
    );

    return Semantics(
      container: true,
      label: spokenOf(bars),
      child: ExcludeSemantics(
        child: LayoutBuilder(
          key: const ValueKey('advisory-bars'),
          builder: (context, constraints) {
            final width = constraints.maxWidth.isFinite
                ? constraints.maxWidth
                : 240.0;
            // Neither text may take more than a third of the line: what is
            // longer goes on a second line, and the bar keeps its room.
            final textMax = width * 0.34;
            return Table(
              columnWidths: const {
                0: IntrinsicColumnWidth(),
                1: FlexColumnWidth(),
                2: IntrinsicColumnWidth(),
              },
              defaultVerticalAlignment: TableCellVerticalAlignment.middle,
              children: [
                for (final bar in bars)
                  TableRow(
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(
                          right: _gap,
                          top: 3,
                          bottom: 3,
                        ),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: textMax),
                          child: Text(bar.label, style: labelStyle),
                        ),
                      ),
                      _Track(
                        key: ValueKey('advisory-bar-${bar.label}'),
                        fraction: longest <= 0 ? 0 : bar.value / longest,
                        positive: bar.value > 0,
                        color: bar.tone == AdvisoryBarTone.alert
                            ? palette.noGrid
                            : palette.home,
                        track: track,
                      ),
                      Padding(
                        padding: const EdgeInsets.only(left: _gap),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: textMax),
                          child: Text(
                            bar.text,
                            textAlign: TextAlign.end,
                            style: valueStyle,
                          ),
                        ),
                      ),
                    ],
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// The track of a bar with its filled part, from the left.
class _Track extends StatelessWidget {
  const _Track({
    super.key,
    required this.fraction,
    required this.positive,
    required this.color,
    required this.track,
  });

  final double fraction;
  final bool positive;
  final Color color;
  final Color track;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: AdvisoryBars._barHeight,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(99),
      child: Stack(
        children: [
          Positioned.fill(child: ColoredBox(color: track)),
          Positioned.fill(
            child: Align(
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                // A value above zero is always seen, however small.
                widthFactor: positive
                    ? fraction.clamp(0.04, 1.0).toDouble()
                    : 0,
                heightFactor: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
