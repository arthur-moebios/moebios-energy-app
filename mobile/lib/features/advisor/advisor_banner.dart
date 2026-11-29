import 'package:flutter/material.dart';

import 'advisor_models.dart';
import 'advisor_section.dart';

/// A compact strip for the top of the overview when the advisories are
/// "atenção" or "urgente": icon, the word, the server's title and at most
/// three lines of its text. Touch to go to "Avisos do momento". When everything is
/// fine nothing is drawn.
class AdvisorTopBanner extends StatelessWidget {
  const AdvisorTopBanner({required this.advisories, this.onTap, super.key});

  final Advisories advisories;

  /// Goes to the block below; null when it has nothing more to say.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    if (!advisoryBannerShown(advisories)) {
      return const SizedBox.shrink();
    }
    final summary = advisories.summary;
    final text = _withoutInverterPrefix(advisories);
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final tone = AdvisoryTone.ofLevel(context, summary.level);
    final spoken = [
      tone.word.toLowerCase(),
      summary.title,
      text,
      if (onTap != null) 'Toque para ver os avisos.',
    ].where((part) => part.isNotEmpty).join('. ');

    return Semantics(
      container: true,
      button: onTap != null,
      liveRegion: summary.level == AdvisoryLevel.urgent,
      label: spoken,
      onTap: onTap,
      child: ExcludeSemantics(
        child: Material(
          key: const ValueKey('advisory-banner'),
          color: tone.color.withValues(alpha: dark ? 0.2 : 0.11),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(
              color: tone.color.withValues(alpha: 0.7),
              width: 1.5,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(tone.icon, color: tone.color, size: 26),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tone.word,
                          style: theme.textTheme.labelSmall?.copyWith(
                            letterSpacing: 1.4,
                            fontWeight: FontWeight.w800,
                            color: tone.color,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          summary.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        if (text.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              text,
                              // The words of a plant that only generates say
                              // what to do: they are never cut.
                              maxLines: advisories.generation.isEmpty
                                  ? 3
                                  : null,
                              overflow: advisories.generation.isEmpty
                                  ? TextOverflow.ellipsis
                                  : null,
                              style: theme.textTheme.bodyMedium,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (onTap != null)
                    Padding(
                      padding: const EdgeInsets.only(left: 4, top: 2),
                      child: Icon(
                        Icons.keyboard_arrow_down_rounded,
                        color: tone.color,
                        size: 26,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The server starts the summary sentence with the inverter ("Inversor B: A
/// rede caiu..."), which the title above already says ("Rede fora: Inversor
/// B"). Leaving the repeated name out gives the three lines to the facts.
String _withoutInverterPrefix(Advisories advisories) {
  final summary = advisories.summary;
  final name = advisories.forInverter(summary.inverterId)?.name ?? '';
  final prefix = '$name: ';
  if (name.isNotEmpty &&
      summary.title.contains(name) &&
      summary.text.startsWith(prefix)) {
    return summary.text.substring(prefix.length);
  }
  return summary.text;
}
