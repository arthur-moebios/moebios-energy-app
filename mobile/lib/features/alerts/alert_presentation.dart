import 'package:flutter/material.dart';

import '../../shared/formatters.dart';

/// How serious an event is for the person reading the list.
enum AlertTone { alert, ok, neutral }

/// Title, plain-language text, tone and icon of one event of
/// `/plants/{id}/events`, matching the web panel's alert list.
class AlertPresentation {
  const AlertPresentation({
    required this.title,
    required this.text,
    required this.tone,
    required this.icon,
    required this.inverterLabel,
  });

  final String title;

  /// The server's informative `detail`, prefixed with the inverter's name
  /// when it does not already start with "Inversor".
  final String text;
  final AlertTone tone;
  final IconData icon;
  final String inverterLabel;
}

/// Event kinds whose detail starts without naming the inverter.
const _prefixedKinds = {
  'grid_lost',
  'grid_restored',
  'battery_level',
  'battery_critical',
  'battery_full',
  'high_load',
  'offline',
  'online',
};

String? _stateLabel(String? state) => switch (state?.toLowerCase()) {
  'grid' || 'line' => 'Rede elétrica',
  'battery' => 'Bateria',
  'solar' => 'Solar',
  'none' || 'unknown' => 'Sem informação',
  null || '' => null,
  _ => null,
};

/// [inverterNames] maps an inverter id to its nickname or name.
AlertPresentation presentAlert(
  Map<String, dynamic> event, {
  Map<int, String> inverterNames = const {},
}) {
  final type = event['type']?.toString() ?? '';
  final inverterId = int.tryParse('${event['inverter_id']}');
  final inverterLabel = inverterNames[inverterId] ?? 'Inversor';

  final (title, tone, icon) = switch (type) {
    'battery_critical' => (
      'Bateria crítica',
      AlertTone.alert,
      Icons.warning_amber_rounded,
    ),
    'grid_lost' => (
      'Rede caiu — casa na bateria',
      AlertTone.alert,
      Icons.power_off_outlined,
    ),
    'battery_level' => (
      'Nível da bateria',
      AlertTone.alert,
      Icons.battery_alert_rounded,
    ),
    'high_load' => (
      'Consumo muito alto',
      AlertTone.alert,
      Icons.warning_amber_rounded,
    ),
    'offline' || 'device_offline' => (
      'Inversor sem comunicação',
      AlertTone.alert,
      Icons.warning_amber_rounded,
    ),
    'fault' || 'device_fault' => (
      'Falha informada pelo equipamento',
      AlertTone.alert,
      Icons.warning_amber_rounded,
    ),
    'grid_restored' => (
      'Rede voltou',
      AlertTone.ok,
      Icons.check_circle_outline_rounded,
    ),
    'online' || 'device_online' => (
      'Comunicação restabelecida',
      AlertTone.ok,
      Icons.check_circle_outline_rounded,
    ),
    'battery_full' => (
      'Bateria carregada',
      AlertTone.ok,
      Icons.battery_charging_full_rounded,
    ),
    'source_change' => switch (event['to_state']?.toString()) {
      'battery' => (
        'Fonte de energia alterada',
        AlertTone.alert,
        Icons.warning_amber_rounded,
      ),
      'grid' => (
        'Fonte de energia alterada',
        AlertTone.ok,
        Icons.check_circle_outline_rounded,
      ),
      _ => (
        'Fonte de energia alterada',
        AlertTone.neutral,
        Icons.swap_horiz_rounded,
      ),
    },
    _ => (
      'Atualização do equipamento',
      AlertTone.neutral,
      Icons.swap_horiz_rounded,
    ),
  };

  var detail = (event['detail']?.toString() ?? '').trim();
  if (detail.isEmpty && type == 'source_change') {
    final from = _stateLabel(event['from_state']?.toString());
    final to = _stateLabel(event['to_state']?.toString());
    if (from != null || to != null) {
      detail =
          '${from ?? 'Estado anterior não informado'} → ${to ?? 'Estado atual não informado'}';
    }
  }
  final prefixed =
      _prefixedKinds.contains(type) &&
      detail.isNotEmpty &&
      !RegExp(r'^Inversor\b').hasMatch(detail);

  return AlertPresentation(
    title: title,
    text: prefixed ? '$inverterLabel: $detail' : detail,
    tone: tone,
    icon: icon,
    inverterLabel: inverterLabel,
  );
}

/// Inverter id → display name, from the dashboard's `inverters`.
Map<int, String> inverterNamesFrom(Object? inverters) => {
  for (final inverter in asJsonMaps(inverters))
    if (int.tryParse('${inverter['id']}') != null)
      int.parse(
        '${inverter['id']}',
      ): (inverter['nickname']?.toString().trim().isNotEmpty ?? false)
          ? inverter['nickname'].toString().trim()
          : (inverter['name']?.toString().trim().isNotEmpty ?? false)
          ? inverter['name'].toString().trim()
          : 'Inversor',
};
