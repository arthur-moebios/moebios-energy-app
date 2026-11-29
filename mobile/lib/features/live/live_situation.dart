import 'package:flutter/material.dart';

import '../../shared/battery_forecast.dart';
import '../../shared/formatters.dart';
import 'live_models.dart';
import 'live_palette.dart';

/// How fresh the reading of an inverter is.
enum LiveStatus {
  /// A reading arrived recently.
  live,

  /// The last reading is a bit old.
  stale,

  /// The inverter stopped talking.
  offline,

  /// No reading has ever arrived.
  noReadings,
}

/// What the sentence is about, for the icon and the tint of the card.
enum LiveTone { onGrid, onBattery, noGrid, attention, offline }

/// A reading newer than this (seconds, by the server clock) is "ao vivo": the
/// same 90 s the rest of the overview uses.
const double liveFreshSeconds = 90;

/// Older than this the inverter is "sem comunicação".
const double liveOfflineSeconds = 300;

/// The plain sentence of the moment for ONE inverter, from its reading of
/// the overview (never summed with another inverter).
class LiveSituation {
  const LiveSituation({
    required this.status,
    required this.tone,
    required this.lead,
    this.rest = '',
    this.sub = '',
  });

  final LiveStatus status;
  final LiveTone tone;

  /// The bold beginning: "A casa está na rede."
  final String lead;

  /// What follows on the same paragraph.
  final String rest;

  /// A smaller line below: "Se a rede cair, a bateria dura ...".
  final String sub;

  /// The whole text, as a screen reader says it.
  String get spoken =>
      [lead, rest, sub].where((part) => part.isNotEmpty).join(' ');

  /// "3 min", "1 h 5 min": how long ago, in plain words.
  static String span(num seconds) {
    final s = seconds < 0 ? 0 : seconds.round();
    if (s < 60) {
      return '$s s';
    }
    if (s < 3600) {
      return '${s ~/ 60} min';
    }
    if (s < 86400) {
      final hours = s ~/ 3600;
      final minutes = (s % 3600) ~/ 60;
      return minutes > 0 && hours < 6 ? '$hours h $minutes min' : '$hours h';
    }
    return '${s ~/ 86400} dia(s)';
  }

  /// Builds the sentence from `inverters[]` of the overview.
  ///
  /// [serverTime] is the clock of the server (epoch seconds); [noGridSince] is
  /// when the grid went away (epoch seconds), when known.
  factory LiveSituation.fromInverter(
    Map<String, dynamic> inverter, {
    double? serverTime,
    double? noGridSince,
  }) {
    final now = serverTime ?? DateTime.now().millisecondsSinceEpoch / 1000;
    final timestamp = parseNumber(inverter['timestamp']);
    if (timestamp == null) {
      return const LiveSituation(
        status: LiveStatus.noReadings,
        tone: LiveTone.offline,
        lead: 'Este inversor ainda não enviou leituras.',
      );
    }
    final age = now - timestamp;
    if (inverter['online'] != true || age > liveOfflineSeconds) {
      return LiveSituation(
        status: LiveStatus.offline,
        tone: LiveTone.offline,
        lead: 'Sem comunicação com este inversor.',
        rest:
            'Última leitura há ${span(age)}. Quando o sinal voltar, os '
            'números aparecem aqui.',
      );
    }
    if (age > liveFreshSeconds) {
      return LiveSituation(
        status: LiveStatus.stale,
        tone: LiveTone.attention,
        lead: 'Sem atualização há ${span(age)}.',
        rest: 'Estes são os últimos valores recebidos, não os de agora.',
      );
    }

    final mode = (inverter['working_mode']?.toString() ?? '').toUpperCase();
    if (mode == 'FAULT') {
      return const LiveSituation(
        status: LiveStatus.live,
        tone: LiveTone.attention,
        lead: 'O inversor informou uma falha.',
        rest: 'Veja mais em Sistema.',
      );
    }

    final source = (inverter['source']?.toString() ?? '').toLowerCase();
    final flow = asJsonMap(inverter['flow']);
    final estimate = asJsonMap(inverter['battery_estimate']);
    final onBattery =
        mode == 'BATTERY' ||
        (!const ['LINE', 'BYPASS', 'GRID'].contains(mode) &&
            source == 'battery');
    final gridVoltage = parseNumber(inverter['grid_voltage']);
    final bool? gridPresent = flow['grid_available'] is bool
        ? flow['grid_available'] as bool
        : gridVoltage == null
        ? null
        : gridVoltage >= 80;
    final direction =
        (flow['battery_direction'] ?? inverter['battery_power_direction'])
            ?.toString() ??
        'unknown';
    final soc = estimate['soc_source'] != null
        ? parseNumber(estimate['soc_percent'])
        : null;
    final socApprox = estimate['soc_source'] == 'operator_estimate';
    final solar = parseNumber(inverter['pv_power']);
    final load = parseNumber(inverter['ac_output_power']);
    final exporting = flow['grid_direction'] == 'exporting';
    final batteryConnected = flow['battery_connected'] != false;

    String f0(num value) => formatValue(value, decimals: 0);
    final socText = soc == null ? '' : ' (${socApprox ? '~' : ''}${f0(soc)}%)';
    final loadText = load == null ? '' : 'Consumo de ${f0(load)} W agora.';
    final sunText = solar != null && solar > 5
        ? 'As placas estão gerando ${f0(solar)} W.'
        : '';

    // How long the battery lasts at the load of now (server numbers).
    final forecast = asJsonMap(estimate['forecast']);
    final forecastMinutes = parseNumber(forecast['current_load_minutes']);
    final beyond = forecast['current_load_beyond_horizon'] == true;
    final label = forecast['current_load_runs_out_at_label']?.toString();
    final String? lasts = parseNumber(forecast['current_load_w']) == null
        ? null
        : beyond
        ? 'mais de 36 h'
        : forecastMinutes == null
        ? null
        : 'cerca de ${formatRuntimeHours(forecastMinutes / 60)}';
    final hasUntil = !beyond && label != null && label.isNotEmpty;
    final until = hasUntil ? ', até ~$label' : '';
    final untilApprox = hasUntil ? ' (até ~$label)' : '';

    final rest = <String>[];
    var sub = '';
    String lead;
    LiveTone tone;
    if (onBattery && gridPresent == false) {
      final since = noGridSince == null
          ? ''
          : ' desde ${clockBrasilia(noGridSince)}';
      lead =
          'Sem rede$since: a casa está na bateria$socText'
          '${solar != null && solar > 5 ? ' e no sol' : ''}.';
      if (lasts != null) {
        rest.add('No consumo de agora dura $lasts$until.');
      }
      tone = LiveTone.noGrid;
    } else if (onBattery) {
      lead = gridPresent == true
          ? 'A casa está usando a bateria$socText, mesmo com a rede disponível.'
          : 'A casa está usando a bateria$socText.';
      if (lasts != null) {
        rest.add('No consumo de agora dura $lasts$until.');
      }
      tone = LiveTone.onBattery;
    } else {
      final sunning = solar != null && solar > 5;
      // The grid tile's own states: "Em uso" (importing) and "Disponível"
      // (there, but not used now).
      final gridInUse = flow['grid_direction'] == 'importing';
      final gridIdle = gridPresent == true && !gridInUse && !exporting;
      lead = exporting
          ? 'O sistema está enviando energia para a rede.'
          : sunning && gridInUse
          ? 'A casa está na rede, com ajuda do sol.'
          : sunning && gridIdle
          ? 'O sol está alimentando a casa.'
          : 'A casa está na rede.';
      if (!batteryConnected) {
        rest.add('A bateria não está conectada.');
      } else if (direction == 'charging') {
        rest.add('A bateria está carregando$socText.');
      } else if (direction == 'discharging') {
        rest.add('A bateria está ajudando a casa$socText.');
      } else if (direction == 'idle') {
        rest.add(
          soc != null && soc >= 98
              ? 'A bateria está cheia$socText.'
              : 'A bateria está em espera$socText.',
        );
      } else if (soc != null) {
        rest.add('Bateria em ${f0(soc)}%.');
      }
      if (sunText.isNotEmpty) {
        rest.add(sunText);
      }
      if (lasts != null && batteryConnected) {
        sub =
            'Se a rede cair, a bateria dura $lasts no consumo de agora'
            '$untilApprox.';
      }
      tone = LiveTone.onGrid;
    }
    if (loadText.isNotEmpty) {
      rest.add(loadText);
    }
    return LiveSituation(
      status: LiveStatus.live,
      tone: tone,
      lead: lead,
      rest: rest.join(' '),
      sub: sub,
    );
  }
}

/// The "Ao vivo" block of an inverter card: the sentence of the moment, in
/// big letters, and the line about what happens if the grid falls.
class LiveSituationBlock extends StatelessWidget {
  const LiveSituationBlock({required this.situation, super.key});

  final LiveSituation situation;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = LivePalette.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final dark = theme.brightness == Brightness.dark;

    final (
      Color accent,
      IconData? icon,
      String label,
    ) = switch (situation.tone) {
      LiveTone.noGrid => (
        palette.noGrid,
        Icons.power_off_rounded,
        'AO VIVO · SEM REDE',
      ),
      LiveTone.attention => (
        dark ? const Color(0xFFE5B445) : const Color(0xFFA86D00),
        Icons.schedule_rounded,
        situation.status == LiveStatus.stale
            ? 'SEM ATUALIZAÇÃO'
            : 'ATENÇÃO NO INVERSOR',
      ),
      LiveTone.offline => (
        theme.colorScheme.error,
        Icons.wifi_off_rounded,
        'SEM COMUNICAÇÃO',
      ),
      LiveTone.onBattery => (palette.battery, null, 'AO VIVO · NA BATERIA'),
      LiveTone.onGrid => (palette.grid, null, 'AO VIVO'),
    };
    final tinted = situation.tone != LiveTone.onGrid;

    return Semantics(
      container: true,
      label: 'Ao vivo. ${situation.spoken}',
      child: ExcludeSemantics(
        child: Container(
          key: const ValueKey('live-situation'),
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: (tinted ? accent : palette.grid).withValues(
              alpha: dark ? 0.14 : 0.08,
            ),
            borderRadius: BorderRadius.circular(18),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (icon == null)
                    Container(
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(
                        color: accent,
                        shape: BoxShape.circle,
                      ),
                    )
                  else
                    Icon(icon, size: 16, color: accent),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      label,
                      style: theme.textTheme.labelSmall?.copyWith(
                        letterSpacing: 1.3,
                        fontWeight: FontWeight.w800,
                        color: accent,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: situation.lead,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    if (situation.rest.isNotEmpty)
                      TextSpan(text: ' ${situation.rest}'),
                  ],
                ),
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w500,
                  height: 1.35,
                ),
              ),
              if (situation.sub.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  situation.sub,
                  style: theme.textTheme.bodyMedium?.copyWith(color: muted),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
