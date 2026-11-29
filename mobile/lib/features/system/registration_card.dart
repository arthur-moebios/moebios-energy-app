import 'package:flutter/material.dart';

import '../../shared/formatters.dart';
import 'node_details.dart';
import 'system_format.dart';

/// What is registered for one inverter, as the server keeps it: the groups of
/// panels and the batteries. It only shows; the registration itself is done in
/// "Equipamentos", where each inverter has its own buttons.
class RegistrationCard extends StatelessWidget {
  const RegistrationCard({required this.inverter, super.key});

  final Map<String, dynamic> inverter;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final arrays = asJsonMaps(inverter['pv_arrays']);
    final config = inverter['battery_config'] is Map
        ? asJsonMap(inverter['battery_config'])
        : null;
    if (arrays.isEmpty && config == null) {
      return const SizedBox.shrink();
    }
    final kwp = parseNumber(
      asJsonMap(inverter['pv_estimate'])['installed_kwp'],
    );

    Widget row(String label, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 5,
            child: Text(label, style: TextStyle(fontSize: 13.5, color: muted)),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 6,
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: theme.textTheme.titleSmall,
            ),
          ),
        ],
      ),
    );

    final children = <Widget>[];
    if (arrays.isNotEmpty) {
      children.add(Text('Placas', style: theme.textTheme.titleSmall));
      for (final array in arrays) {
        final strings = parseNumber(array['strings']) ?? 0;
        final perString = parseNumber(array['modules_per_string']) ?? 0;
        final watts = parseNumber(array['module_wp']);
        final name = array['name']?.toString().trim() ?? '';
        children.add(
          row(
            name.isEmpty ? 'Grupo de placas' : name,
            '${pluralText(strings * perString, 'placa', 'placas')}'
            '${watts == null ? '' : ' de ${formatValue(watts, decimals: 0)} W'}',
          ),
        );
        children.add(
          Text(
            '${pluralText(strings, 'fileira', 'fileiras')} de '
            '${pluralText(perString, 'placa', 'placas')} · '
            'direção ${formatValue(array['azimuth'], decimals: 0)}° · '
            'inclinação ${formatValue(array['tilt'], decimals: 0)}° · '
            '${formatValue(array['peak_sun_hours'], decimals: 1)} h de sol forte por dia',
            style: TextStyle(fontSize: 12.5, height: 1.45, color: muted),
          ),
        );
      }
      if (kwp != null) {
        children.add(
          row('Total das placas', '${formatValue(kwp, decimals: 2)} kW'),
        );
      }
    }
    if (config != null) {
      if (children.isNotEmpty) {
        children.add(const SizedBox(height: 14));
      }
      children.add(Text('Bateria', style: theme.textTheme.titleSmall));
      final quantity = parseNumber(config['quantity']);
      final units = quantity == null || quantity == 0 ? 2.0 : quantity;
      final model = config['model']?.toString().trim() ?? '';
      final bank = asJsonMap(
        config['installation'],
      )['bank_code']?.toString().trim();
      final voltage = parseNumber(config['nominal_voltage']);
      final amps = parseNumber(config['capacity_ah']);
      final total = (voltage ?? 0) * (amps ?? 0) * units / 1000;
      final usable = parseNumber(
        asJsonMap(inverter['battery_estimate'])['usable_kwh'],
      );
      final specs = asJsonMap(asJsonMap(config['catalog'])['technical_specs']);
      final chemistry = asJsonMap(specs['chemistry'])['value'];
      final minVoltage = parseNumber(
        asJsonMap(specs['operating_voltage_min_v'])['value'],
      );
      final maxVoltage = parseNumber(
        asJsonMap(specs['operating_voltage_max_v'])['value'],
      );
      final peak = parseNumber(
        asJsonMap(specs['peak_charge_discharge_power_w'])['value'],
      );
      final continuous = parseNumber(config['maximum_continuous_discharge_w']);
      children.addAll([
        row(
          'Baterias',
          '${formatValue(units, decimals: 0)} × ${model.isEmpty ? 'bateria' : model}',
        ),
        if (bank != null && bank.isNotEmpty) row('Banco', bank),
        if (voltage != null || amps != null)
          row(
            'Cada bateria',
            [
              if (voltage != null) '${formatValue(voltage, decimals: 1)} V',
              if (amps != null) '${formatValue(amps, decimals: 0)} Ah',
            ].join(' · '),
          ),
        row('Energia guardada', '${formatValue(total, decimals: 2)} kWh'),
        if (usable != null)
          row('Aproveitável', '${formatValue(usable, decimals: 2)} kWh'),
        if (chemistry != null)
          row('Tipo', humanizePropertyValue('chemistry', chemistry)),
        if (minVoltage != null && maxVoltage != null)
          row(
            'Faixa de tensão',
            '${formatValue(minVoltage, decimals: 1)}–${formatValue(maxVoltage, decimals: 1)} V',
          ),
        if (peak != null) row('Potência de pico', formatPower(peak)),
        if (continuous != null)
          row('Potência contínua máxima', formatPower(continuous)),
      ]);
    }
    children.add(const SizedBox(height: 12));
    children.add(
      Text(
        'Para cadastrar ou alterar as placas, a bateria, o nome e o modelo, '
        'abra a aba Equipamentos. Aqui você só vê o que está cadastrado.',
        style: TextStyle(fontSize: 12.5, height: 1.45, color: muted),
      ),
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('O que está cadastrado', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            ...children,
          ],
        ),
      ),
    );
  }
}
