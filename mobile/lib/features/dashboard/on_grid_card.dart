import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../shared/fit_text.dart';
import '../../shared/formatters.dart';
import '../../shared/on_grid_energy_flow.dart';
import '../generation/generation_freshness.dart';
import '../growatt/growatt_telemetry.dart';
import '../live/live_palette.dart';

/// What the app knows about the last sample of one Growatt on-grid inverter,
/// read from `generation_devices[].latest_energy`.
///
/// Used for the numbers of the card and as the reserve when the server does
/// not say how fresh the reading is (see [GenerationFreshness.fallback]): a
/// local sample is "recent" for 150 s, one from the manufacturer's portal for
/// 15 min, and only when the portal says it is online.
class OnGridReading {
  const OnGridReading({
    required this.isLocal,
    required this.updatedAt,
    required this.ageSeconds,
    required this.isRecent,
    required this.isStale,
    required this.energy,
  });

  final bool isLocal;

  /// Local sample: `captured_at`. Portal sample: `device_updated_at`.
  final DateTime? updatedAt;
  final double? ageSeconds;

  /// Recent enough to draw moving energy.
  final bool isRecent;

  /// Too old (or reported offline) to call the data "atualizado".
  final bool isStale;
  final Map<String, dynamic> energy;

  double? get acPowerW => parseNumber(energy['ac_power_w']);
  double? get pvInputPowerW => parseNumber(energy['pv_input_power_w']);

  static const double _localRecentSeconds = 150;
  static const double _portalRecentSeconds = 900;

  /// [now] defaults to the device clock; tests pass a fixed instant.
  factory OnGridReading.fromDevice(
    Map<String, dynamic> device, {
    DateTime? now,
  }) {
    final energy = asJsonMap(device['latest_energy']);
    final isLocal = energy['sample_source'] == 'local_modbus';
    final updated = parseTimestamp(
      isLocal
          ? energy['captured_at']
          : (energy['device_updated_at'] ?? energy['captured_at']),
    );
    final age = updated == null
        ? null
        : (now ?? DateTime.now()).difference(updated).inMilliseconds / 1000;
    final portalOnline = energy['portal_status']?.toString() == '1';
    final recent =
        age != null &&
        age >= -60 &&
        age <= (isLocal ? _localRecentSeconds : _portalRecentSeconds) &&
        (isLocal || portalOnline);
    final stale =
        isLocal ||
        energy['portal_status']?.toString() == '-1' ||
        age == null ||
        age > _portalRecentSeconds;
    return OnGridReading(
      isLocal: isLocal,
      updatedAt: updated,
      ageSeconds: age,
      isRecent: recent,
      isStale: stale,
      energy: energy,
    );
  }

  /// "agora", "há 3 min", "há 2 h", "há 4 dias".
  static String ageText(double? seconds) {
    if (seconds == null) {
      return 'horário indisponível';
    }
    if (seconds < 90) {
      return 'agora há pouco';
    }
    if (seconds < 3600) {
      return 'há ${(seconds / 60).round()} min';
    }
    if (seconds < 86400) {
      return 'há ${(seconds / 3600).round()} h';
    }
    final days = (seconds / 86400).round();
    return days == 1 ? 'há 1 dia' : 'há $days dias';
  }
}

String formatOnGridMoment(DateTime? value) => value == null
    ? 'horário indisponível'
    : DateFormat('dd/MM/yyyy HH:mm', 'pt_BR').format(value);

/// "Geração solar": the card of an inverter that only generates (a grid-tied
/// inverter without battery) on the home screen.
///
/// The server says if the reading is live, night or stale
/// (`freshness`): one block with the state, one big number and one sentence
/// for the owner; whatever is technical is in "Para o instalador", closed.
/// Never shows battery or house consumption: this inverter does not measure
/// them.
class OnGridCard extends StatelessWidget {
  const OnGridCard({
    required this.device,
    this.now,
    this.adviceInBanner = false,
    this.outdated = false,
    super.key,
  });

  final Map<String, dynamic> device;

  /// The app has had no answer from the server for a while (or the last round
  /// failed): a live block no longer says "agora", its numbers are faded and
  /// say they are of the last update. Night and stale have nothing to retract.
  final bool outdated;

  /// The strip on the top of the screen already says what to do: the card does
  /// not say it twice.
  final bool adviceInBanner;

  /// Fixed clock for tests (only used when the server sends no freshness).
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final freshness = GenerationFreshness.of(device, now: now);
    final reading = OnGridReading.fromDevice(device, now: now);
    final energy = reading.energy;
    final telemetry = GrowattTelemetry.tryParse(energy['growatt_telemetry']);
    final name = device['name']?.toString() ?? 'Inversor';
    final model = device['model']?.toString();
    final subtitle = [
      device['manufacturer']?.toString(),
      model,
    ].where((part) => part != null && part.isNotEmpty).join(' · ');
    final live = freshness.isLive;
    final stale = freshness.isStale;
    // A live reading the app can no longer vouch for.
    final old = live && outdated;
    // What the numbers below are: "agora", "na última atualização" or "na
    // última leitura (26/11)".
    final scope = old
        ? 'na última atualização'
        : freshness.valuesLabel ?? (live ? 'agora' : 'na última leitura');
    final fade = live && !old ? 1.0 : 0.55;

    return Card(
      key: const ValueKey('on-grid-card'),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 54,
                  height: 54,
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: LivePalette.of(context).sun.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Image.asset(
                    'assets/inverters/growatt-min-8000tl-x.png',
                    fit: BoxFit.contain,
                    errorBuilder: (context, error, stackTrace) => Icon(
                      Icons.wb_sunny_outlined,
                      color: LivePalette.of(context).sun,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        noBreakHyphen(name),
                        style: theme.textTheme.titleLarge,
                      ),
                      if (subtitle.isNotEmpty)
                        Text(
                          noBreakHyphen(subtitle),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: muted,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            GenerationStatePanel(
              freshness: freshness,
              showAdvice: !adviceInBanner,
              outdated: old,
            ),
            if (!stale && freshness.lastReadingLabel != null) ...[
              const SizedBox(height: 6),
              Text(
                'Última leitura ${freshness.lastReadingLabel}',
                key: const ValueKey('generation-last-reading'),
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
              ),
            ],
            if (live) ...[
              const SizedBox(height: 14),
              Opacity(
                opacity: old ? 0.55 : 1,
                child: OnGridEnergyFlow(
                  pvPowerW: reading.pvInputPowerW,
                  acPowerW: reading.acPowerW,
                  readingIsRecent: !old,
                  modelLabel: model,
                  imageAsset: 'assets/inverters/growatt-min-8000tl-x.png',
                ),
              ),
            ],
            const SizedBox(height: 14),
            Opacity(
              opacity: fade,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  const gap = 10.0;
                  // Two by two, and one under the other when the letters of
                  // the system are big: a tile too narrow breaks its words.
                  final big = MediaQuery.textScalerOf(context).scale(14) > 19;
                  final width = big
                      ? constraints.maxWidth
                      : (constraints.maxWidth - gap) / 2;
                  return Wrap(
                    spacing: gap,
                    runSpacing: gap,
                    children: [
                      if (live)
                        SizedBox(
                          width: width,
                          child: _GenerationTile(
                            key: const ValueKey('generation-tile-day'),
                            label: old
                                ? 'Gerado na última atualização'
                                : 'Gerado hoje',
                            value: formatEnergy(energy['daily_generation_kwh']),
                            icon: Icons.bolt_rounded,
                            note: 'Entregue pelo inversor',
                            tint: LivePalette.of(context).sun,
                          ),
                        ),
                      SizedBox(
                        width: width,
                        child: _GenerationTile(
                          key: const ValueKey('generation-tile-total'),
                          label: 'Total gerado',
                          value: formatEnergy(energy['total_generation_kwh']),
                          icon: Icons.all_inclusive_rounded,
                          note: live && !old
                              ? 'Desde a instalação'
                              : 'Desde a instalação, $scope',
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
            const SizedBox(height: 8),
            _InstallerBlock(
              energy: energy,
              reading: reading,
              scope: scope,
              telemetry: telemetry,
              deviceName: [
                name,
                model,
              ].where((part) => part != null && part.isNotEmpty).join(' · '),
              readingLabel: freshness.lastReadingLabel,
            ),
            TextButton.icon(
              key: const ValueKey('on-grid-history'),
              onPressed: () => context.go('/reports'),
              icon: const Icon(Icons.show_chart_rounded),
              label: const Text('Ver a geração por dia'),
            ),
          ],
        ),
      ),
    );
  }
}

/// The state of the reading in one block: the sentence, the one big number
/// and, when nothing arrives, what to do. Live and night are calm; stale is
/// an alert and its number is faded and says it is of the last reading.
class GenerationStatePanel extends StatelessWidget {
  const GenerationStatePanel({
    required this.freshness,
    this.showAdvice = true,
    this.outdated = false,
    super.key,
  });

  final GenerationFreshness freshness;

  /// A live reading the app cannot vouch for any more: the sentence is put in
  /// the past and the number says it is of the last update.
  final bool outdated;

  /// False when the strip on the top says it already.
  final bool showAdvice;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = LivePalette.of(context);
    final dark = theme.brightness == Brightness.dark;
    final muted = theme.colorScheme.onSurfaceVariant;
    final state = freshness.state;
    final color = switch (state) {
      GenerationState.live => outdated ? palette.home : palette.sun,
      GenerationState.night => palette.home,
      GenerationState.stale => palette.noGrid,
    };
    final icon = switch (state) {
      GenerationState.live =>
        outdated ? Icons.sync_problem_rounded : Icons.wb_sunny_rounded,
      GenerationState.night => Icons.bedtime_rounded,
      GenerationState.stale => Icons.wifi_off_rounded,
    };
    final stale = state == GenerationState.stale;
    final highlight = outdated && freshness.highlight != null
        ? GenerationHighlight(
            value: freshness.highlight!.value,
            unit: freshness.highlight!.unit,
            label: 'na última atualização',
          )
        : freshness.highlight;
    final headline = outdated
        ? 'O app está sem atualização.'
        : freshness.headline;
    // The big number already says what the sentence under it would ("Hoje
    // geraram 18,6 kWh."): it is not repeated.
    final detail = outdated
        ? 'Na última atualização: ${freshness.headline}'
        : freshness.detail != null &&
              !(highlight != null && freshness.detail!.contains(highlight.text))
        ? freshness.detail
        : null;
    final advice = showAdvice ? freshness.advice : null;
    final spoken = [
      headline,
      ?detail,
      if (highlight != null) '${highlight.text} ${highlight.label}',
      ?advice,
      ?freshness.note,
    ].join(' ');

    return Semantics(
      container: true,
      liveRegion: stale,
      label: spoken,
      child: ExcludeSemantics(
        child: Container(
          key: ValueKey('generation-state-${state.name}'),
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: color.withValues(
              alpha: stale ? (dark ? 0.18 : 0.1) : (dark ? 0.14 : 0.09),
            ),
            borderRadius: BorderRadius.circular(18),
            border: stale
                ? Border.all(color: color.withValues(alpha: 0.7), width: 1.5)
                : null,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(icon, color: color, size: 24),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      headline,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        height: 1.3,
                        color: stale ? color : null,
                      ),
                    ),
                  ),
                ],
              ),
              if (detail != null) ...[
                const SizedBox(height: 6),
                Text(detail, style: theme.textTheme.bodyLarge),
              ],
              if (highlight != null) ...[
                const SizedBox(height: 12),
                Opacity(
                  key: const ValueKey('generation-highlight'),
                  opacity: stale || outdated ? 0.55 : 1,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FitText(
                        highlight.text,
                        textAlign: TextAlign.start,
                        style: theme.textTheme.headlineMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: stale || outdated ? null : color,
                        ),
                      ),
                      if (highlight.label.isNotEmpty)
                        Text(
                          highlight.label,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: muted,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
              if (advice != null) ...[
                const SizedBox(height: 12),
                Text(
                  advice,
                  key: const ValueKey('generation-advice'),
                  style: theme.textTheme.bodyLarge,
                ),
              ],
              if (freshness.note != null && !outdated) ...[
                const SizedBox(height: 6),
                Text(
                  freshness.note!,
                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Everything technical, closed: the two groups of panels, the grid, the
/// month from the manufacturer's portal and the full list of readings. Every
/// value says of when it is.
class _InstallerBlock extends StatelessWidget {
  const _InstallerBlock({
    required this.energy,
    required this.reading,
    required this.scope,
    required this.telemetry,
    required this.deviceName,
    required this.readingLabel,
  });

  final Map<String, dynamic> energy;
  final OnGridReading reading;
  final String scope;
  final GrowattTelemetry? telemetry;
  final String deviceName;
  final String? readingLabel;

  bool _any(List<String> keys) =>
      keys.any((key) => parseNumber(energy[key]) != null);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final pvToday = telemetry?.measurements
        .where((item) => item.field.key == 'pv_energy_today_kwh')
        .firstOrNull
        ?.value;
    final monthlySource = parseTimestamp(
      energy['monthly_generation_source_at'],
    );
    final rows = <(String, String)>[
      if (reading.acPowerW != null)
        ('Saída do inversor (CA), $scope', formatPower(reading.acPowerW)),
      if (reading.pvInputPowerW != null)
        ('Entrada das placas (CC), $scope', formatPower(reading.pvInputPowerW)),
      if (pvToday != null)
        ('Energia das placas no dia (CC), $scope', formatEnergy(pvToday)),
      if (parseNumber(energy['monthly_generation_kwh']) != null)
        (
          'Gerado no mês${monthlySource == null ? '' : ' (portal Growatt, ${DateFormat('dd/MM HH:mm', 'pt_BR').format(monthlySource)})'}',
          formatEnergy(energy['monthly_generation_kwh']),
        ),
      if (_any(['pv1_voltage_v', 'pv1_current_a', 'pv1_power_w']))
        (
          'Grupo de placas 1, $scope',
          '${formatValue(energy['pv1_voltage_v'], decimals: 1, suffix: ' V')} · '
              '${formatValue(energy['pv1_current_a'], decimals: 1, suffix: ' A')} · '
              '${formatValue(energy['pv1_power_w'], decimals: 0, suffix: ' W')}',
        ),
      if (_any(['pv2_voltage_v', 'pv2_current_a', 'pv2_power_w']))
        (
          'Grupo de placas 2, $scope',
          '${formatValue(energy['pv2_voltage_v'], decimals: 1, suffix: ' V')} · '
              '${formatValue(energy['pv2_current_a'], decimals: 1, suffix: ' A')} · '
              '${formatValue(energy['pv2_power_w'], decimals: 0, suffix: ' W')}',
        ),
      if (_any(['grid_voltage_v', 'grid_current_a', 'grid_frequency_hz']))
        (
          'Rede elétrica, $scope',
          '${formatValue(energy['grid_voltage_v'], decimals: 1, suffix: ' V')} · '
              '${formatValue(energy['grid_current_a'], decimals: 1, suffix: ' A')} · '
              '${formatValue(energy['grid_frequency_hz'], decimals: 2, suffix: ' Hz')}',
        ),
    ];
    final momentText = formatOnGridMoment(reading.updatedAt);
    final note = reading.isLocal
        ? 'Leitura direta do inversor registrada em $momentText. O estado do '
              'portal do fabricante não é informado.'
        : reading.updatedAt == null
        ? null
        : 'Atualizado em $momentText.';

    return Theme(
      data: theme.copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        key: const ValueKey('generation-installer'),
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(bottom: 8),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        title: Text('Para o instalador', style: theme.textTheme.titleSmall),
        children: [
          for (final row in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    row.$1,
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
                  FitText(
                    row.$2,
                    textAlign: TextAlign.start,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          if (note != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(
                note,
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
              ),
            ),
          if (telemetry != null)
            OutlinedButton.icon(
              key: const ValueKey('on-grid-all-data'),
              onPressed: () => showGrowattTelemetrySheet(
                context,
                telemetry: telemetry!,
                deviceName: deviceName,
                readingLabel: readingLabel,
              ),
              icon: const Icon(Icons.list_alt_rounded),
              label: Text(
                'Ver todos os dados (${telemetry!.measurements.length} medições)',
              ),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
              ),
            ),
        ],
      ),
    );
  }
}

/// A hyphen that does not end a line: "MIN 8000TL-X(E)" is one word.
String noBreakHyphen(String text) => text.replaceAll('-', '\u2011');

/// One number of the card with what it is: the value on one line (smaller
/// when the screen is narrow, never cut), the note as long as it needs.
class _GenerationTile extends StatelessWidget {
  const _GenerationTile({
    required this.label,
    required this.value,
    required this.icon,
    this.note,
    this.tint,
    super.key,
  });

  final String label;
  final String value;
  final IconData icon;
  final String? note;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = tint ?? theme.colorScheme.primary;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.075),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(height: 10),
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 3),
          FitText(
            value,
            textAlign: TextAlign.start,
            style: theme.textTheme.titleMedium,
          ),
          if (note != null) ...[
            const SizedBox(height: 3),
            Text(note!, style: theme.textTheme.bodySmall),
          ],
        ],
      ),
    );
  }
}
