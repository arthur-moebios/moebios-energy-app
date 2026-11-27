import 'package:flutter/material.dart';

import '../core/theme/app_theme.dart';
import 'battery_forecast.dart';
import 'formatters.dart';

/// One plain-language tile ("Bateria", "Rede elétrica"...) with a short hint.
class SummaryTile {
  const SummaryTile({required this.value, required this.hint});

  final String value;
  final String hint;
}

/// What the web calls `energyState`: a plain sentence about where the energy
/// of ONE inverter comes from, built only from `flow{}`, the battery
/// direction and the grid direction. Nothing is summed across inverters.
class EnergySummary {
  const EnergySummary({
    required this.live,
    required this.headline,
    required this.detail,
    required this.batteryFlowTitle,
    required this.batteryFlowDescription,
    required this.batteryDirection,
    this.batteryTile,
    this.gridTile,
    this.solarTile,
    this.loadTile,
    this.gridInUse = false,
  });

  final bool live;
  final String headline;
  final String detail;

  /// "Bateria carregando" / "Energia entrando na bateria"; empty when unknown.
  final String batteryFlowTitle;
  final String batteryFlowDescription;
  final String batteryDirection;
  final SummaryTile? batteryTile;
  final SummaryTile? gridTile;
  final SummaryTile? solarTile;
  final SummaryTile? loadTile;
  final bool gridInUse;

  static const _gridModes = {'LINE', 'GRID', 'UTILITY', 'BYPASS', 'MAINS'};

  /// True while the inverter is connected and its last reading is recent
  /// (90 s, like the web). [serverTime] is epoch seconds; defaults to now.
  static bool isLive(Map<String, dynamic> inverter, {double? serverTime}) {
    if (inverter['online'] != true) {
      return false;
    }
    final timestamp = parseNumber(inverter['timestamp']);
    if (timestamp == null) {
      return false;
    }
    final now = serverTime ?? DateTime.now().millisecondsSinceEpoch / 1000;
    return now - timestamp <= 90;
  }

  static String _directionText(String direction) => switch (direction) {
    'charging' => 'Carregando',
    'discharging' => 'Descarregando',
    'idle' => 'Em espera',
    _ => '',
  };

  factory EnergySummary.fromInverter(
    Map<String, dynamic> inverter, {
    double? serverTime,
  }) {
    final live = isLive(inverter, serverTime: serverTime);
    final flow = asJsonMap(inverter['flow']);
    final estimate = asJsonMap(inverter['battery_estimate']);
    final mode = (inverter['working_mode']?.toString() ?? '').toUpperCase();
    final direction =
        (flow['battery_direction'] ?? inverter['battery_power_direction'])
            ?.toString() ??
        'unknown';
    final gridInUse = inverter['flow'] is Map
        ? flow['grid_direction'] == 'importing'
        : _gridModes.contains(mode);

    final soc = parseNumber(estimate['soc_percent']);
    final level = soc != null && estimate['soc_source'] != null ? soc : null;
    final approximate = estimate['soc_source'] == 'operator_estimate';
    final batteryHint = _directionText(direction);

    final gridVoltage = parseNumber(inverter['grid_voltage']);
    final bool? gridAvailable = flow['grid_available'] is bool
        ? flow['grid_available'] as bool
        : gridVoltage == null
        ? null
        : gridVoltage > 50;
    final pv = parseNumber(inverter['pv_power']);
    final load = parseNumber(inverter['ac_output_power']);
    final solarGenerating = pv != null && pv > 5;

    var headline = 'Tudo certo com seu sistema';
    var detail = '';
    if (!live) {
      headline = 'Sem sinal do equipamento';
    } else if (mode == 'FAULT') {
      headline = 'O inversor precisa de atenção';
      detail = 'O equipamento informou uma falha. Veja mais em Sistema.';
    } else if (gridInUse) {
      headline = 'Sua casa está usando a rede elétrica';
      detail = solarGenerating ? 'As placas também estão gerando energia.' : '';
    } else if (direction == 'discharging') {
      headline = solarGenerating
          ? 'Sua casa está usando energia solar e bateria'
          : 'Sua casa está usando a bateria';
      detail = gridAvailable == false
          ? 'A rede elétrica está sem energia neste momento.'
          : '';
    } else if (solarGenerating) {
      headline = 'Suas placas estão gerando energia';
      detail = direction == 'charging' ? 'A bateria está sendo carregada.' : '';
    }

    final gridDirection = flow['grid_direction']?.toString();
    final gridValue = gridDirection == 'importing'
        ? 'Em uso'
        : gridDirection == 'exporting'
        ? 'Enviando'
        : gridAvailable == true
        ? 'Disponível'
        : gridAvailable == false
        ? 'Sem energia'
        : '';

    return EnergySummary(
      live: live,
      headline: headline,
      detail: detail,
      batteryDirection: direction,
      gridInUse: gridInUse,
      batteryFlowTitle: switch (direction) {
        'charging' => 'Bateria carregando',
        'discharging' => 'Bateria descarregando',
        'idle' => 'Bateria em espera',
        _ => '',
      },
      batteryFlowDescription: switch (direction) {
        'charging' => 'Energia entrando na bateria',
        'discharging' => 'Energia saindo da bateria para a casa',
        'idle' => 'Sem carregar nem descarregar',
        _ => '',
      },
      solarTile: pv == null
          ? null
          : SummaryTile(
              value: formatPower(pv),
              hint: solarGenerating
                  ? 'As placas estão gerando'
                  : 'Sem geração agora',
            ),
      loadTile: load == null
          ? null
          : SummaryTile(value: formatPower(load), hint: 'Uso neste momento'),
      batteryTile: level != null
          ? SummaryTile(
              value:
                  '${approximate ? '~' : ''}${formatValue(level, decimals: 0)}%',
              hint: batteryHint.isEmpty ? 'Carga da bateria' : batteryHint,
            )
          : batteryHint.isNotEmpty
          ? SummaryTile(value: batteryHint, hint: 'Bateria conectada')
          : null,
      gridTile: gridValue.isEmpty
          ? null
          : SummaryTile(
              value: gridValue,
              hint: switch (gridValue) {
                'Em uso' => 'A casa usa a rede agora',
                'Enviando' => 'Enviando energia à rede',
                'Disponível' => 'Não está sendo usada agora',
                _ => 'Sem energia da rede',
              },
            ),
    );
  }
}

/// "Como está a energia": the headline sentence, the battery flow status and
/// how long the battery lasts at the current load.
class EnergySummaryBlock extends StatelessWidget {
  const EnergySummaryBlock({required this.summary, this.runtime, super.key});

  final EnergySummary summary;
  final RuntimeForecastView? runtime;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final charging = summary.batteryDirection == 'charging';
    final flowColor = charging
        ? AppTheme.green
        : summary.batteryDirection == 'discharging'
        ? const Color(0xFFB42318)
        : AppTheme.purple;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.green.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'COMO ESTÁ A ENERGIA',
            style: theme.textTheme.labelSmall?.copyWith(
              letterSpacing: 1.4,
              fontWeight: FontWeight.w800,
              color: AppTheme.green,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '${summary.headline}.',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          if (summary.detail.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(summary.detail, style: theme.textTheme.bodyMedium),
          ],
          if (summary.live && summary.batteryFlowTitle.isNotEmpty) ...[
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 4, right: 9),
                  child: Container(
                    width: 9,
                    height: 9,
                    decoration: BoxDecoration(
                      color: flowColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        summary.batteryFlowTitle,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        summary.batteryFlowDescription,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
          if (summary.live && runtime != null) ...[
            const SizedBox(height: 10),
            Text.rich(
              TextSpan(
                children: [
                  const TextSpan(
                    text: 'Bateria: ',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  TextSpan(text: runtime!.webLine),
                ],
              ),
              style: theme.textTheme.bodyMedium,
            ),
            Text(
              runtime!.basis,
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
          ],
        ],
      ),
    );
  }
}

/// Charge/discharge reading kept where the web still shows it (system and
/// reports): "Carregando a bateria com 12,0 A" and the power. The battery
/// voltage is not shown anywhere: the battery is presented as a percentage.
class BatteryFlowReading {
  const BatteryFlowReading({
    required this.label,
    required this.value,
    required this.powerLabel,
    required this.powerValue,
  });

  /// "Carregando a bateria com" and the current, e.g. "12,0 A".
  final String label;
  final String value;

  /// "Potência de carga" and the power, e.g. "620 W".
  final String powerLabel;
  final String powerValue;

  String get note => '$powerLabel: $powerValue';
}

BatteryFlowReading? batteryFlowReading(Map<String, dynamic> inverter) {
  final flow = asJsonMap(inverter['flow']);
  final direction =
      (flow['battery_direction'] ?? inverter['battery_power_direction'])
          ?.toString();
  if (direction != 'charging' && direction != 'discharging') {
    return null;
  }
  final current = parseNumber(inverter['battery_current'])?.abs();
  final power = parseNumber(inverter['battery_power'])?.abs();
  if (current == null && power == null) {
    return null;
  }
  final charging = direction == 'charging';
  return BatteryFlowReading(
    label: charging
        ? 'Carregando a bateria com'
        : 'Descarregando a bateria com',
    value: formatValue(current, decimals: 1, suffix: ' A'),
    powerLabel: charging ? 'Potência de carga' : 'Potência de descarga',
    powerValue: formatValue(power, decimals: 0, suffix: ' W'),
  );
}
