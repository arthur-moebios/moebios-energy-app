import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/app_widgets.dart';
import '../../../shared/formatters.dart';
import '../../dashboard/on_grid_card.dart';
import '../../growatt/growatt_fields.dart';
import '../../growatt/growatt_telemetry.dart';
import 'growatt_curve_chart.dart';
import 'growatt_report_models.dart';

/// Calendar day in Brasília (UTC-3, no daylight saving) of a stored instant.
/// The plant's days are Brazilian days whatever the phone's time zone.
DateTime brasiliaDay(DateTime instant) =>
    instant.toUtc().subtract(const Duration(hours: 3));

/// How many days of history are listed before the user asks for all of them.
const int growattVisibleDays = 14;

/// Generation measured by the Growatt grid-tied inverter: daily history (up to
/// 45 days, 14 shown first), 5-minute curves of PV input, each panel string
/// and AC output, 15-minute curves of grid and temperatures, and the model's
/// technical sheet.
class GrowattReportSection extends StatelessWidget {
  const GrowattReportSection({
    required this.devices,
    this.scopes = const {},
    super.key,
  });

  final List<GrowattDeviceReport> devices;

  /// What the numbers of each device are, by device id: "agora" or "na última
  /// leitura (26/11)". Without it the labels say "hoje" and "agora".
  final Map<int, String> scopes;

  @override
  Widget build(BuildContext context) {
    if (devices.isEmpty) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    return Column(
      key: const ValueKey('growatt-report-section'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeading('Geração do equipamento ligado à rede'),
        Text(
          'Este equipamento só gera energia e a entrega para a rede; não tem '
          'bateria. Os valores abaixo são o último envio recebido dele. '
          'Ficam separados a leitura direta (a cada minuto) e o histórico do '
          'portal Growatt, para você ver de onde cada número vem.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 12),
        for (final device in devices)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: GrowattDeviceReportCard(
              device: device,
              scope: device.id == null ? null : scopes[device.id],
            ),
          ),
      ],
    );
  }
}

class GrowattDeviceReportCard extends StatefulWidget {
  const GrowattDeviceReportCard({
    required this.device,
    this.now,
    this.scope,
    super.key,
  });

  final GrowattDeviceReport device;
  final DateTime? now;

  /// "agora" or "na última leitura (26/11)": said by the labels of the
  /// numbers, which are never "hoje" or "agora" when they are old.
  final String? scope;

  @override
  State<GrowattDeviceReportCard> createState() =>
      _GrowattDeviceReportCardState();
}

class _GrowattDeviceReportCardState extends State<GrowattDeviceReportCard> {
  bool _allLocalDays = false;
  bool _allPortalDays = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final device = widget.device;
    final energy = device.latestEnergy;
    final reading = OnGridReading.fromDevice({
      'latest_energy': energy,
    }, now: widget.now);
    final telemetry = GrowattTelemetry.tryParse(energy['growatt_telemetry']);
    final monthlySource = parseTimestamp(
      energy['monthly_generation_source_at'],
    );
    final current = widget.scope == null || widget.scope == 'agora';
    final scope = widget.scope;
    final moment = formatOnGridMoment(reading.updatedAt);
    final portalMessage = reading.isLocal
        ? 'Leitura direta do inversor registrada em $moment. Ela não informa o '
              'status do portal Growatt.'
        : energy['portal_status']?.toString() == '-1'
        ? 'O portal indica que o inversor está sem comunicação.'
        : 'Última comunicação do portal: $moment.';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              [
                device.name,
                device.model,
              ].where((part) => part != null && part.isNotEmpty).join(' · '),
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, constraints) {
                const gap = 10.0;
                final width = (constraints.maxWidth - gap) / 2;
                Widget tile(
                  String label,
                  String value, {
                  String? note,
                  Color? tint,
                }) => SizedBox(
                  width: width,
                  child: MetricTile(
                    label: label,
                    value: value,
                    icon: Icons.bolt_rounded,
                    note: note,
                    tint: tint,
                  ),
                );
                return Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: [
                    tile(
                      current ? 'Gerado hoje' : 'Gerado $scope',
                      formatEnergy(energy['daily_generation_kwh']),
                      note: 'Último acumulado do dia',
                      tint: AppTheme.green,
                    ),
                    tile(
                      'Gerado no mês',
                      formatEnergy(energy['monthly_generation_kwh']),
                      note: monthlySource == null
                          ? null
                          : 'Portal Growatt · ${DateFormat('dd/MM HH:mm', 'pt_BR').format(monthlySource)}',
                      tint: AppTheme.purple,
                    ),
                    tile(
                      'Total do equipamento',
                      formatEnergy(energy['total_generation_kwh']),
                      note: 'Desde a instalação',
                    ),
                    tile(
                      current
                          ? 'Potência entregue agora'
                          : 'Potência entregue ($scope)',
                      formatPower(energy['ac_power_w']),
                      note: 'Enviada para a rede',
                      tint: AppTheme.green,
                    ),
                    tile(
                      current
                          ? 'Potência das placas agora'
                          : 'Potência das placas ($scope)',
                      formatPower(energy['pv_input_power_w']),
                      note: 'Energia que entra pelas placas',
                      tint: AppTheme.orange,
                    ),
                    tile(
                      'Rede elétrica',
                      formatValue(
                        energy['grid_voltage_v'],
                        decimals: 1,
                        suffix: ' V',
                      ),
                      note:
                          '${formatValue(energy['grid_current_a'], decimals: 1, suffix: ' A')} · ${formatValue(energy['grid_frequency_hz'], decimals: 2, suffix: ' Hz')}',
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 10),
            Text(
              '$portalMessage Os valores são do último envio recebido.',
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
            _portalCurve(device),
            _portalDays(context, device),
            _localDays(context, device),
            GrowattCurveChart(
              title: 'Potência total das placas',
              points: device.pvCurve,
              color: AppTheme.orange,
            ),
            GrowattCurveChart(
              title: 'Potência do grupo de placas 1',
              points: device.pv1Curve,
              color: AppTheme.orange,
            ),
            GrowattCurveChart(
              title: 'Potência do grupo de placas 2',
              points: device.pv2Curve,
              color: AppTheme.orange,
            ),
            GrowattCurveChart(
              title: 'Potência entregue à rede',
              points: device.acCurve,
              color: AppTheme.green,
            ),
            if (device.extraCurves.isNotEmpty) _extraCurves(context, device),
            if (telemetry != null) ...[
              const SizedBox(height: 14),
              OutlinedButton.icon(
                key: const ValueKey('report-all-data'),
                onPressed: () => showGrowattTelemetrySheet(
                  context,
                  telemetry: telemetry,
                  deviceName: device.name,
                ),
                icon: const Icon(Icons.list_alt_rounded),
                label: Text(
                  'Todas as medições e diagnósticos (${telemetry.measurements.length} campos)',
                ),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                ),
              ),
            ],
            if (device.technicalProfile != null)
              _TechnicalProfile(
                profile: device.technicalProfile!,
                model: device.model,
              ),
          ],
        ),
      ),
    );
  }

  Widget _portalCurve(GrowattDeviceReport device) => GrowattCurveChart(
    title: 'Potência das placas informada pelo portal Growatt',
    points: device.portalPowerCurve,
    color: AppTheme.purple,
    averageLabel: 'leituras do portal',
  );

  Widget _heading(BuildContext context, String title, String? subtitle) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          if (subtitle != null)
            Text(
              subtitle,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }

  Widget _portalDays(BuildContext context, GrowattDeviceReport device) {
    final days = device.portalDays;
    if (days.isEmpty) {
      return _heading(
        context,
        'Energia gerada por dia',
        'O portal Growatt ainda não entregou o histórico de energia por dia.',
      );
    }
    final maxKwh = days
        .map((day) => day.generationKwh)
        .reduce((a, b) => a > b ? a : b);
    final ordered = days.reversed.toList();
    final shown = _allPortalDays
        ? ordered
        : ordered.take(growattVisibleDays).toList();
    return Column(
      key: const ValueKey('growatt-portal-days'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _heading(
          context,
          'Energia gerada por dia',
          'Histórico do portal Growatt · ${days.length} dias guardados.',
        ),
        for (final day in shown)
          _DayBar(
            label: DateFormat('dd MMM', 'pt_BR').format(brasiliaDay(day.date)),
            value: '${formatValue(day.generationKwh, decimals: 1)} kWh',
            fraction: maxKwh <= 0 ? 0 : day.generationKwh / maxKwh,
          ),
        if (ordered.length > growattVisibleDays)
          _MoreDays(
            expanded: _allPortalDays,
            total: ordered.length,
            onPressed: () => setState(() => _allPortalDays = !_allPortalDays),
          ),
      ],
    );
  }

  Widget _localDays(BuildContext context, GrowattDeviceReport device) {
    final days = device.localDays;
    if (days.isEmpty) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    final maxKwh = days
        .map((day) => day.barKwh ?? 0)
        .reduce((a, b) => a > b ? a : b);
    final ordered = days.reversed.toList();
    final shown = _allLocalDays
        ? ordered
        : ordered.take(growattVisibleDays).toList();
    String kwh(double? value) => formatValue(value, decimals: 1);
    return Column(
      key: const ValueKey('growatt-local-days'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _heading(
          context,
          'Energia por dia medida no inversor',
          'Último valor de cada dia, lido direto do equipamento · ${days.length} dias. '
              '"Saída" é a energia que sai do inversor; "Placas" é a que as '
              'placas produzem. Autoconsumo, rede e carga são leituras do '
              'inversor, não o consumo validado da casa.',
        ),
        for (final day in shown)
          _DayBar(
            label: DateFormat('dd MMM', 'pt_BR').format(brasiliaDay(day.date)),
            value: 'Saída ${kwh(day.acKwh)} · Placas ${kwh(day.pvKwh)} kWh',
            detail: [
              'Grupo 1 ${kwh(day.value('pv1_energy_today_kwh'))}',
              'grupo 2 ${kwh(day.value('pv2_energy_today_kwh'))}',
              if ((day.value('pv3_energy_today_kwh') ?? 0) > 0)
                'grupo 3 ${kwh(day.value('pv3_energy_today_kwh'))}',
              if ((day.value('pv4_energy_today_kwh') ?? 0) > 0)
                'grupo 4 ${kwh(day.value('pv4_energy_today_kwh'))}',
            ].join(' · '),
            detail2:
                'Relato do inversor: sistema ${kwh(day.value('system_energy_today_kwh'))} · '
                'autoconsumo ${kwh(day.value('self_energy_today_kwh'))} · '
                'usuário ${kwh(day.value('energy_to_user_today_kwh'))} · '
                'rede ${kwh(day.value('energy_to_grid_today_kwh'))} · '
                'carga ${kwh(day.value('load_energy_today_kwh'))} kWh',
            fraction: maxKwh <= 0 ? 0 : (day.barKwh ?? 0) / maxKwh,
            valueStyle: theme.textTheme.bodySmall?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
        if (ordered.length > growattVisibleDays)
          _MoreDays(
            expanded: _allLocalDays,
            total: ordered.length,
            onPressed: () => setState(() => _allLocalDays = !_allLocalDays),
          ),
      ],
    );
  }

  Widget _extraCurves(BuildContext context, GrowattDeviceReport device) {
    final colors = [
      AppTheme.green,
      AppTheme.purple,
      AppTheme.orange,
      const Color(0xFF536C78),
    ];
    var index = 0;
    final charts = <Widget>[];
    for (final entry in device.extraCurves.entries) {
      final field = growattFieldsByKey[entry.key];
      if (field == null) {
        continue;
      }
      charts.add(
        GrowattCurveChart(
          title: field.label,
          points: entry.value,
          color: colors[index++ % colors.length],
          unit: field.unit,
          decimals: field.decimals,
          averageLabel: 'média a cada 15 minutos',
        ),
      );
    }
    if (charts.isEmpty) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          key: const ValueKey('growatt-extra-curves'),
          tilePadding: EdgeInsets.zero,
          childrenPadding: EdgeInsets.zero,
          title: const Text(
            'Mais medições · placas, rede, fluxo e temperaturas',
          ),
          children: charts,
        ),
      ),
    );
  }
}

class _DayBar extends StatelessWidget {
  const _DayBar({
    required this.label,
    required this.value,
    required this.fraction,
    this.detail,
    this.detail2,
    this.valueStyle,
  });

  final String label;
  final String value;
  final double fraction;
  final String? detail;
  final String? detail2;
  final TextStyle? valueStyle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 52,
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  style:
                      valueStyle ??
                      theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                ),
                const SizedBox(height: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: fraction.clamp(0.02, 1.0),
                    minHeight: 6,
                    backgroundColor: AppTheme.green.withValues(alpha: 0.08),
                    color: AppTheme.green,
                  ),
                ),
                if (detail != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      detail!,
                      style: theme.textTheme.bodySmall?.copyWith(color: muted),
                    ),
                  ),
                if (detail2 != null)
                  Text(
                    detail2!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: muted,
                      fontSize: 11,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MoreDays extends StatelessWidget {
  const _MoreDays({
    required this.expanded,
    required this.total,
    required this.onPressed,
  });

  final bool expanded;
  final int total;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: TextButton.icon(
      onPressed: onPressed,
      icon: Icon(
        expanded ? Icons.expand_less_rounded : Icons.expand_more_rounded,
      ),
      label: Text(
        expanded
            ? 'Mostrar só os últimos $growattVisibleDays dias'
            : 'Ver todos os $total dias',
      ),
    ),
  );
}

class _TechnicalProfile extends StatelessWidget {
  const _TechnicalProfile({required this.profile, required this.model});

  final GrowattTechnicalProfile profile;
  final String? model;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final values = profile.values;
    String number(String key, int decimals, String unit) =>
        formatValue(values[key], decimals: decimals, suffix: ' $unit');
    final rows = <(String, String)>[
      (
        'Potência máxima de placas recomendada',
        number('maximum_recommended_pv_power_kwp', 0, 'kW'),
      ),
      ('Potência nominal de saída', number('rated_ac_power_kw', 0, 'kW')),
      ('Tensão máxima das placas', number('maximum_dc_voltage_v', 0, 'V')),
      (
        'Faixa de tensão de cada grupo de placas',
        '${formatValue(values['mppt_voltage_min_v'], decimals: 0)}–${formatValue(values['mppt_voltage_max_v'], decimals: 0, suffix: ' V')}',
      ),
      ('Grupos de placas', formatValue(values['mppt_count'], decimals: 0)),
      ('Corrente máxima de saída', number('maximum_ac_current_a', 1, 'A')),
      (
        'Potência aparente máxima',
        number('maximum_ac_apparent_power_kva', 0, 'kVA'),
      ),
      ('Rendimento máximo', number('maximum_efficiency_percent', 1, '%')),
    ];
    final source = profile.source;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          key: const ValueKey('growatt-technical-profile'),
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(bottom: 8),
          title: const Text('Dados técnicos do modelo'),
          children: [
            for (final row in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(row.$1, style: theme.textTheme.bodySmall),
                    ),
                    Text(
                      row.$2,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            if (source != null && source.startsWith('https://'))
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => launchUrl(
                    Uri.parse(source),
                    mode: LaunchMode.externalApplication,
                  ),
                  icon: const Icon(Icons.open_in_new_rounded, size: 18),
                  label: const Text('Ficha técnica Growatt'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
