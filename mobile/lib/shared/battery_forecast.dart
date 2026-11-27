import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import 'formatters.dart';

/// Duration wording shared with the web panel: "menos de 1 min", "45 min",
/// "4 h" or "4 h 52 min".
String formatRuntimeHours(Object? hours) {
  final value = parseNumber(hours);
  if (value == null) {
    return '';
  }
  final minutes = (value * 60).round();
  if (minutes < 1) {
    return 'menos de 1 min';
  }
  if (minutes < 60) {
    return '$minutes min';
  }
  final rest = minutes % 60;
  return '${minutes ~/ 60} h${rest == 0 ? '' : ' $rest min'}';
}

/// How long the battery of one inverter lasts, in plain language.
///
/// The number always comes from the server (`battery_estimate`), per inverter:
/// the load of right now plus the inverter's own consumption, down to the
/// reserve. Nothing here is computed from other inverters.
class RuntimeForecastView {
  const RuntimeForecastView({
    required this.headline,
    required this.basis,
    this.until,
    this.loadWatts,
    this.beyondHorizon = false,
  });

  /// "~4 h 52 min" or "Mais de 36 h".
  final String headline;

  /// "até ~04:25 da madrugada", when the server provides the clock label.
  final String? until;

  /// Where the number comes from, e.g. "pelo consumo de agora (550 W)".
  final String basis;
  final double? loadWatts;
  final bool beyondHorizon;

  /// Same line the web overview prints: "~4 h 52 min (até ~04:25 da madrugada)".
  String get webLine => until == null ? headline : '$headline ($until)';
}

/// Builds the runtime shown on the dashboard from `battery_estimate`.
///
/// Order: the forecast's current-load fields, then `current_load_runtime`,
/// then `estimated_hours` (which the server now computes from the load of
/// right now too). Returns null when the server has no number.
RuntimeForecastView? runtimeForecastView(Object? batteryEstimate) {
  final estimate = asJsonMap(batteryEstimate);
  final forecast = asJsonMap(estimate['forecast']);
  final runtime = asJsonMap(estimate['current_load_runtime']);

  final forecastLoad = parseNumber(forecast['current_load_w']);
  final forecastMinutes = parseNumber(forecast['current_load_minutes']);
  final forecastBeyond = forecast['current_load_beyond_horizon'] == true;
  if (forecastLoad != null && (forecastBeyond || forecastMinutes != null)) {
    final label = forecast['current_load_runs_out_at_label']?.toString();
    return RuntimeForecastView(
      headline: forecastBeyond
          ? 'Mais de 36 h'
          : '~${formatRuntimeHours(forecastMinutes! / 60)}',
      until: !forecastBeyond && label != null && label.isNotEmpty
          ? 'até ~$label'
          : null,
      basis:
          'pelo consumo de agora (${formatValue(forecastLoad, decimals: 0)} W)',
      loadWatts: forecastLoad,
      beyondHorizon: forecastBeyond,
    );
  }

  final runtimeLoad = parseNumber(runtime['load_w']);
  final runtimeHours = parseNumber(runtime['hours']);
  final runtimeBeyond = runtime['beyond_horizon'] == true;
  if (runtimeBeyond || runtimeHours != null) {
    return RuntimeForecastView(
      headline: runtimeBeyond
          ? 'Mais de 36 h'
          : '~${formatRuntimeHours(runtimeHours)}',
      basis: runtimeLoad == null
          ? 'pelo consumo de agora'
          : 'pelo consumo de agora (${formatValue(runtimeLoad, decimals: 0)} W)',
      loadWatts: runtimeLoad,
      beyondHorizon: runtimeBeyond,
    );
  }

  final hours = parseNumber(estimate['estimated_hours']);
  if (hours == null) {
    return null;
  }
  final averageLoad = parseNumber(estimate['average_load_w']);
  return RuntimeForecastView(
    headline: '~${formatRuntimeHours(hours)}',
    basis: averageLoad == null
        ? 'pelo consumo recente'
        : 'pelo consumo recente (${formatValue(averageLoad, decimals: 0)} W)',
    loadWatts: averageLoad,
  );
}

/// Forecast card for Relatórios, mirroring the web's `forecastBlock`: the
/// server message, the tips and the basis of the calculation.
class BatteryForecastCard extends StatelessWidget {
  const BatteryForecastCard({required this.forecast, super.key});

  final Map<String, dynamic> forecast;

  /// True when the card has something to say (the server sent a message).
  static bool hasContent(Map<String, dynamic> forecast) =>
      (forecast['message']?.toString().trim().isNotEmpty ?? false);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final loadWatts = parseNumber(forecast['current_load_w']);
    final minutes = parseNumber(forecast['current_load_minutes']);
    final current =
        loadWatts != null &&
        (forecast['current_load_beyond_horizon'] == true || minutes != null);
    final beyond = current
        ? forecast['current_load_beyond_horizon'] == true
        : forecast['beyond_horizon'] == true;
    final hours = current
        ? (minutes == null ? null : minutes / 60)
        : parseNumber(forecast['hours']);
    final headline = beyond
        ? 'Mais de 36 h'
        : hours == null
        ? ''
        : formatRuntimeHours(hours);
    final label =
        (current
                ? forecast['current_load_runs_out_at_label']
                : forecast['runs_out_at_label'])
            ?.toString();
    final until = !beyond && label != null && label.isNotEmpty
        ? 'até ~$label'
        : null;
    final onBattery = forecast['on_battery'] == true;
    final tips = forecast['tips'] is List
        ? (forecast['tips'] as List)
              .map((tip) => tip?.toString() ?? '')
              .where((tip) => tip.trim().isNotEmpty)
              .toList()
        : const <String>[];
    final solarNote = forecast['solar_note']?.toString();
    final basis = forecast['basis']?.toString();
    final subtle = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.green.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${onBattery ? 'Previsão da bateria agora' : 'Se a energia da rede faltar agora'}${current ? ' · pelo consumo de agora' : ''}',
            style: theme.textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.w800,
              color: AppTheme.green,
            ),
          ),
          if (headline.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: headline,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (until != null)
                    TextSpan(
                      text: '  $until',
                      style: theme.textTheme.bodyMedium,
                    ),
                ],
              ),
            ),
          ],
          if (forecast['message'] != null) ...[
            const SizedBox(height: 8),
            Text(
              forecast['message'].toString(),
              style: theme.textTheme.bodyMedium,
            ),
          ],
          for (final tip in tips) ...[
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 2, right: 8),
                  child: Icon(
                    Icons.tips_and_updates_outlined,
                    size: 16,
                    color: AppTheme.orange,
                  ),
                ),
                Expanded(child: Text(tip, style: theme.textTheme.bodySmall)),
              ],
            ),
          ],
          if (solarNote != null && solarNote.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(solarNote, style: subtle),
          ],
          if (basis != null && basis.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(basis, style: subtle),
          ],
        ],
      ),
    );
  }
}
