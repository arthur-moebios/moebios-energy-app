import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

/// The three parts of "Sistema", in the order and with the names of the site.
enum SystemTab {
  equipment('Equipamentos'),
  diagram('Diagrama'),
  details('Detalhes');

  const SystemTab(this.label);

  final String label;
}

/// "SISTEMA", the title, the three tabs and the line about the connection.
class SystemHeader extends StatelessWidget {
  const SystemHeader({
    required this.tab,
    required this.onTab,
    required this.health,
    super.key,
  });

  final SystemTab tab;
  final ValueChanged<SystemTab> onTab;

  /// "0 de 2 equipamentos conectados." (empty: no line).
  final String health;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final accent = dark ? theme.colorScheme.primary : AppTheme.green;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'SISTEMA',
          style: theme.textTheme.labelMedium?.copyWith(
            letterSpacing: 2,
            color: accent,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 7),
        Semantics(
          header: true,
          child: Text.rich(
            TextSpan(
              children: [
                const TextSpan(text: 'Como está seu sistema'),
                TextSpan(
                  text: '.',
                  style: TextStyle(color: accent),
                ),
              ],
            ),
            style: theme.textTheme.headlineMedium,
          ),
        ),
        const SizedBox(height: 18),
        SystemTabs(tab: tab, onTab: onTab),
        if (health.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text(
            health,
            key: const ValueKey('system-health'),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }
}

/// A switch of three: the word of the chosen one is green on a white pill. The
/// words shrink before they would be cut.
class SystemTabs extends StatelessWidget {
  const SystemTabs({required this.tab, required this.onTab, super.key});

  final SystemTab tab;
  final ValueChanged<SystemTab> onTab;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    return Semantics(
      container: true,
      label: 'Informações do sistema',
      child: Container(
        padding: const EdgeInsets.all(5),
        decoration: BoxDecoration(
          color: dark
              ? Colors.black.withValues(alpha: 0.28)
              : const Color(0xFFE9EEE5),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            for (final item in SystemTab.values) ...[
              if (item != SystemTab.values.first) const SizedBox(width: 6),
              Expanded(
                child: _TabItem(
                  key: ValueKey('system-tab-${item.name}'),
                  label: item.label,
                  selected: item == tab,
                  onTap: () => onTab(item),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _TabItem extends StatelessWidget {
  const _TabItem({
    required this.label,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: selected
            ? (dark ? theme.colorScheme.surfaceContainerHighest : Colors.white)
            : Colors.transparent,
        elevation: selected ? 1 : 0,
        shadowColor: Colors.black26,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: selected
                          ? (dark ? theme.colorScheme.primary : AppTheme.green)
                          : theme.colorScheme.onSurfaceVariant,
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
