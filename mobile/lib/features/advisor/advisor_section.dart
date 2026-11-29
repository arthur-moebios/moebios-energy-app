import 'package:flutter/material.dart';

import '../../shared/formatters.dart';
import 'advisor_bars.dart';
import 'advisor_models.dart';

/// Cards listed before "Ver mais" when something is going on.
const int advisoryVisibleCards = 3;

/// How many of the sorted [entries] are listed before "Ver mais": every
/// critical and warning card, and at least a few (one when everything is
/// fine, so "Tudo certo" stays short) of the lesser ones.
int advisoryVisibleCount(List<AdvisoryEntry> entries, AdvisoryLevel level) {
  final important = entries
      .where((entry) => entry.severity != AdvisorySeverity.info)
      .length;
  final room = level == AdvisoryLevel.ok ? 1 : advisoryVisibleCards;
  final wanted = important > room ? important : room;
  return wanted > entries.length ? entries.length : wanted;
}

/// One card with the inverter it speaks about, ready to be listed.
class AdvisoryEntry {
  const AdvisoryEntry(this.inverter, this.card);

  final InverterAdvisory inverter;
  final AdvisoryCard card;

  AdvisorySeverity get severity => card.severity;
}

/// The cards worth listing under the summary: the ones that matter first
/// (critical, then warning, then info; the server's order inside each), without
/// "Tudo certo" (the summary already says it) and without the card whose text
/// the summary repeats word for word.
List<AdvisoryEntry> advisoryEntries(Advisories advisories) {
  final summary = advisories.summary;
  final entries = <AdvisoryEntry>[];
  for (final inverter in advisories.inverters) {
    for (final card in inverter.cards) {
      if (card.code == 'all_ok' || card.text.isEmpty) {
        continue;
      }
      final repeated =
          summary.inverterId == inverter.inverterId &&
          summary.text.contains(card.text);
      if (!repeated) {
        entries.add(AdvisoryEntry(inverter, card));
      }
    }
  }
  // The inverters that only generate: their alert card is often the very
  // sentence of the summary ("Sem leitura do inversor há 3 dias").
  for (final device in advisories.generation) {
    final inverter = device.asInverter;
    for (final card in inverter.cards) {
      if (card.code == 'all_ok' || card.text.isEmpty) {
        continue;
      }
      final repeated =
          summary.code != null &&
          summary.code == card.code &&
          summary.text.contains(card.text);
      if (!repeated) {
        entries.add(AdvisoryEntry(inverter, card));
      }
    }
  }
  int rank(AdvisorySeverity severity) => switch (severity) {
    AdvisorySeverity.critical => 0,
    AdvisorySeverity.warning => 1,
    AdvisorySeverity.info => 2,
  };
  // Dart's sort is not stable; the index keeps the server's order.
  final order = {for (var i = 0; i < entries.length; i++) entries[i]: i};
  entries.sort((a, b) {
    final bySeverity = rank(a.severity).compareTo(rank(b.severity));
    return bySeverity != 0 ? bySeverity : order[a]!.compareTo(order[b]!);
  });
  return entries;
}

/// True when the overview shows the summary on the top of the screen: only
/// when something needs attention or is urgent.
bool advisoryBannerShown(Advisories? advisories) =>
    advisories != null &&
    advisories.hasContent &&
    advisories.summary.level != AdvisoryLevel.ok;

/// "Avisos do momento": one line when everything is fine, a loud banner and
/// the cards that matter when something is wrong. Everything written here
/// comes from the server, already in plain words.
class AdvisorSection extends StatefulWidget {
  const AdvisorSection({
    required this.advisories,
    this.summaryAbove = false,
    this.showCalmSummary = true,
    super.key,
  });

  final Advisories? advisories;

  /// Says "Tudo certo" and its sentence when everything is fine. A plant that
  /// only generates has the sentence in its own card: there the block is
  /// drawn only when there is a notice to give.
  final bool showCalmSummary;

  /// The summary already sits on the top of the screen (see
  /// [AdvisorTopBanner]): the block does not say it again, nor does it list
  /// the card that sentence came from.
  final bool summaryAbove;

  @override
  State<AdvisorSection> createState() => _AdvisorSectionState();
}

class _AdvisorSectionState extends State<AdvisorSection> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final advisories = widget.advisories;
    final animations = !MediaQuery.disableAnimationsOf(context);
    return AnimatedSize(
      duration: animations ? const Duration(milliseconds: 220) : Duration.zero,
      alignment: Alignment.topCenter,
      child: advisories == null || !advisories.hasContent
          ? const SizedBox(width: double.infinity)
          : _content(context, advisories),
    );
  }

  Widget _content(BuildContext context, Advisories advisories) {
    final theme = Theme.of(context);
    final above = widget.summaryAbove && advisoryBannerShown(advisories);
    final entries = advisoryEntries(advisories);
    if (above && entries.isEmpty) {
      // The banner on the top said it all.
      return const SizedBox(width: double.infinity);
    }
    final quiet =
        !widget.showCalmSummary && advisories.summary.level == AdvisoryLevel.ok;
    if (quiet && entries.isEmpty) {
      return const SizedBox(width: double.infinity);
    }
    final visible = advisoryVisibleCount(entries, advisories.summary.level);
    final shown = _expanded ? entries : entries.take(visible).toList();
    final hidden = entries.length - shown.length;
    final manyInverters =
        advisories.inverters.length + advisories.generation.length > 1;

    return Padding(
      key: const ValueKey('advisories'),
      padding: const EdgeInsets.only(top: 8, bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'AVISOS DO MOMENTO',
            style: theme.textTheme.labelMedium?.copyWith(
              letterSpacing: 1.6,
              fontWeight: FontWeight.w800,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (!above && !quiet) ...[
            const SizedBox(height: 10),
            _SummaryBanner(summary: advisories.summary),
          ],
          for (final entry in shown) ...[
            const SizedBox(height: 10),
            _AdvisoryTile(entry: entry, showInverter: manyInverters),
          ],
          if (hidden > 0 || (_expanded && entries.length > visible))
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => setState(() => _expanded = !_expanded),
                child: Text(
                  _expanded
                      ? 'Mostrar menos'
                      : hidden == 1
                      ? 'Ver mais 1 aviso'
                      : 'Ver mais $hidden avisos',
                ),
              ),
            ),
          if (advisories.forecastStale &&
              (advisories.forecastMessage?.isNotEmpty ?? false)) ...[
            const SizedBox(height: 6),
            Text(
              advisories.forecastMessage!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Colors, icon and word of a level or severity, lightened on the dark theme.
class AdvisoryTone {
  const AdvisoryTone(this.color, this.icon, this.word);

  final Color color;
  final IconData icon;

  /// The word that says it without color: "URGENTE", "ATENÇÃO" or "".
  final String word;

  static AdvisoryTone ofLevel(BuildContext context, AdvisoryLevel level) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return switch (level) {
      AdvisoryLevel.urgent => AdvisoryTone(
        dark ? const Color(0xFFFF8A80) : const Color(0xFFB3261E),
        Icons.error_rounded,
        'URGENTE',
      ),
      AdvisoryLevel.attention => AdvisoryTone(
        dark ? const Color(0xFFE5B445) : const Color(0xFF8F5B00),
        Icons.warning_amber_rounded,
        'ATENÇÃO',
      ),
      AdvisoryLevel.ok => AdvisoryTone(
        dark ? const Color(0xFF86BC63) : const Color(0xFF2E6B43),
        Icons.check_circle_rounded,
        '',
      ),
    };
  }

  static AdvisoryTone ofSeverity(
    BuildContext context,
    AdvisorySeverity severity,
  ) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return switch (severity) {
      AdvisorySeverity.critical => AdvisoryTone(
        dark ? const Color(0xFFFF8A80) : const Color(0xFFB3261E),
        Icons.error_rounded,
        'Urgente',
      ),
      AdvisorySeverity.warning => AdvisoryTone(
        dark ? const Color(0xFFE5B445) : const Color(0xFF8F5B00),
        Icons.warning_amber_rounded,
        'Atenção',
      ),
      AdvisorySeverity.info => AdvisoryTone(
        dark ? const Color(0xFF9DB3A4) : const Color(0xFF4A5F52),
        Icons.info_outline_rounded,
        '',
      ),
    };
  }
}

class _SummaryBanner extends StatelessWidget {
  const _SummaryBanner({required this.summary});

  final AdvisorySummary summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final tone = AdvisoryTone.ofLevel(context, summary.level);
    final calm = summary.level == AdvisoryLevel.ok;
    final spoken = [
      if (tone.word.isNotEmpty) tone.word.toLowerCase(),
      summary.title,
      summary.text,
    ].where((part) => part.isNotEmpty).join('. ');

    return Semantics(
      container: true,
      liveRegion: summary.level == AdvisoryLevel.urgent,
      label: spoken,
      child: ExcludeSemantics(
        child: Container(
          key: const ValueKey('advisory-summary'),
          width: double.infinity,
          padding: EdgeInsets.all(calm ? 12 : 16),
          decoration: BoxDecoration(
            color: tone.color.withValues(
              alpha: calm ? (dark ? 0.14 : 0.08) : (dark ? 0.2 : 0.11),
            ),
            borderRadius: BorderRadius.circular(18),
            border: calm
                ? null
                : Border.all(
                    color: tone.color.withValues(alpha: 0.7),
                    width: 1.5,
                  ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(tone.icon, color: tone.color, size: calm ? 22 : 28),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!calm) ...[
                      Text(
                        tone.word,
                        style: theme.textTheme.labelSmall?.copyWith(
                          letterSpacing: 1.4,
                          fontWeight: FontWeight.w800,
                          color: tone.color,
                        ),
                      ),
                      const SizedBox(height: 3),
                    ],
                    Text(
                      summary.title,
                      style:
                          (calm
                                  ? theme.textTheme.bodyLarge
                                  : theme.textTheme.titleMedium)
                              ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    if (summary.text.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        summary.text,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: calm
                              ? theme.colorScheme.onSurfaceVariant
                              : null,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

IconData _topicIcon(String icon) => switch (icon) {
  'grid' => Icons.power_off_rounded,
  'battery' => Icons.battery_alert_rounded,
  'sun' => Icons.wb_cloudy_outlined,
  'house' => Icons.home_outlined,
  'generator' => Icons.electric_bolt_rounded,
  'ok' => Icons.check_circle_outline_rounded,
  'offline' => Icons.wifi_off_rounded,
  _ => Icons.info_outline_rounded,
};

String _goalLabel(String goal) => switch (goal) {
  'sunrise' => 'Até o amanhecer',
  'double' => 'Bateria dura o dobro',
  'minimum' => 'No consumo mínimo da casa',
  _ => 'Meta de consumo',
};

/// The text of a "reduce consumption" card without the goal sentences the
/// rows below it already carry; null when they cannot be told apart.
String? _withoutGoals(String text, List<ReduceGoal> goals) {
  var rest = text;
  for (final goal in goals) {
    if (goal.text.isEmpty || !rest.contains(goal.text)) {
      return null;
    }
    rest = rest.replaceFirst(goal.text, '');
  }
  return rest.replaceAll(RegExp(r'\s+'), ' ').trim();
}

class _AdvisoryTile extends StatelessWidget {
  const _AdvisoryTile({required this.entry, required this.showInverter});

  final AdvisoryEntry entry;
  final bool showInverter;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final card = entry.card;
    final tone = AdvisoryTone.ofSeverity(context, card.severity);
    final outage = entry.inverter.outage;
    final goals = card.code == 'reduce_consumption'
        ? (outage?.reduce ?? const <ReduceGoal>[])
        : const <ReduceGoal>[];
    final remainder = goals.isEmpty ? null : _withoutGoals(card.text, goals);
    final body = goals.isEmpty ? card.text : (remainder ?? card.text);
    final goalRowsHaveText = goals.isNotEmpty && remainder != null;
    final generator = card.code == 'generator' ? outage?.generator : null;
    final name = entry.inverter.name;
    final showName =
        showInverter && name.isNotEmpty && !card.title.contains(name);
    final plain = card.severity == AdvisorySeverity.info;
    final spoken = [
      if (tone.word.isNotEmpty) tone.word,
      card.title,
      if (generator != null && generator.levelLabel.isNotEmpty)
        generator.levelLabel,
      body,
      if (goalRowsHaveText) ...[for (final goal in goals) goal.text],
      if (card.bars.isNotEmpty) AdvisoryBars.spokenOf(card.bars),
    ].where((part) => part.isNotEmpty).join('. ');

    return Semantics(
      container: true,
      label: spoken,
      child: ExcludeSemantics(
        child: Container(
          key: ValueKey('advisory-${entry.inverter.inverterId}-${card.code}'),
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: plain
                ? theme.colorScheme.onSurface.withValues(
                    alpha: dark ? 0.07 : 0.04,
                  )
                : tone.color.withValues(alpha: dark ? 0.16 : 0.08),
            borderRadius: BorderRadius.circular(16),
            border: plain
                ? null
                : Border.all(color: tone.color.withValues(alpha: 0.45)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(_topicIcon(card.icon), color: tone.color, size: 24),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (showName) ...[
                      Text(
                        name,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                    ],
                    Text(
                      card.title,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (tone.word.isNotEmpty ||
                        (generator?.levelLabel.isNotEmpty ?? false)) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          if (tone.word.isNotEmpty)
                            _Chip(label: tone.word, color: tone.color),
                          if (generator != null &&
                              generator.levelLabel.isNotEmpty)
                            _Chip(
                              label: generator.levelLabel,
                              color: tone.color,
                              outlined: true,
                            ),
                        ],
                      ),
                    ],
                    if (body.isNotEmpty &&
                        (goals.isEmpty || !goalRowsHaveText)) ...[
                      const SizedBox(height: 6),
                      Text(body, style: theme.textTheme.bodyMedium),
                    ],
                    for (final goal in goals) ...[
                      const SizedBox(height: 10),
                      _GoalRow(
                        goal: goal,
                        showText: goalRowsHaveText,
                        color: tone.color,
                      ),
                    ],
                    if (goalRowsHaveText && body.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(
                        body,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                    if (card.bars.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      AdvisoryBars(bars: card.bars),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.label,
    required this.color,
    this.outlined = false,
  });

  final String label;
  final Color color;
  final bool outlined;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
    decoration: BoxDecoration(
      color: outlined ? null : color.withValues(alpha: 0.18),
      borderRadius: BorderRadius.circular(99),
      border: outlined ? Border.all(color: color.withValues(alpha: 0.7)) : null,
    ),
    child: Text(
      label,
      style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w700),
    ),
  );
}

/// One consumption target: the number that matters, what it buys.
class _GoalRow extends StatelessWidget {
  const _GoalRow({
    required this.goal,
    required this.showText,
    required this.color,
  });

  final ReduceGoal goal;
  final bool showText;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final target = goal.targetW;
    final until = goal.untilLabel;
    final untilKnown = until != null && !goal.text.contains(until);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 84,
          child: Text(
            target == null
                ? '—'
                : formatValue(target, decimals: 0, suffix: ' W'),
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _goalLabel(goal.goal),
                style: theme.textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (showText && goal.text.isNotEmpty)
                Text(goal.text, style: theme.textTheme.bodyMedium),
              if (untilKnown)
                Text(
                  'A bateria dura até $until.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// One notice card on its own (the Alertas tab lists the alert card of a
/// plant that only generates above its events).
class AdvisoryCardView extends StatelessWidget {
  const AdvisoryCardView({
    required this.card,
    this.inverterName = '',
    super.key,
  });

  final AdvisoryCard card;
  final String inverterName;

  @override
  Widget build(BuildContext context) => _AdvisoryTile(
    entry: AdvisoryEntry(
      InverterAdvisory(inverterId: 0, name: inverterName, cards: [card]),
      card,
    ),
    showInverter: false,
  );
}
