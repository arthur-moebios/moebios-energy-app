import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/network/report_query.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../shared/app_widgets.dart';
import '../../shared/battery_forecast.dart';
import '../../shared/energy_summary.dart';
import '../../shared/formatters.dart';
import 'day/day_timeline_view.dart';
import 'growatt/growatt_report_models.dart';
import 'growatt/growatt_report_section.dart';
import 'modes/modes_section.dart';
import 'outlook/solar_outlook_view.dart';

class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  DateTime _date = DateTime.now();
  int? _inverterId;
  int _dayStartHour = 10;
  int _dayEndHour = 16;
  int _moduleWp = 460;
  int _summaryDays = 7;
  String _dateMode = 'day';
  // Meu dia is the first view and the one Relatórios opens on.
  String _reportSection = 'day';
  String _historyScale = 'date';
  bool _includeBatteryRecharge = true;
  final _modesKey = GlobalKey<ModesSectionState>();

  String get _selectedDate => DateFormat('yyyy-MM-dd').format(_date);

  @override
  void initState() {
    super.initState();
    // The dashboard may ask for a battery cycle before this tab exists (the
    // tab is built on first visit) or while it is alive; handle both.
    final pending = ref.read(reportsLaunchProvider);
    if (pending != null) {
      _applyLaunch(pending);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ref.read(reportsLaunchProvider.notifier).clear();
        }
      });
    }
    ref.listenManual(reportsLaunchProvider, (previous, next) {
      if (next == null) {
        return;
      }
      setState(() => _applyLaunch(next));
      ref.read(reportsLaunchProvider.notifier).clear();
    });
  }

  /// Opens the "Bateria" section on the `battery_cycle` of [launch].
  void _applyLaunch(ReportsLaunch launch) {
    final date = DateTime.tryParse(launch.date);
    if (date != null) {
      _date = DateTime(date.year, date.month, date.day);
    }
    _inverterId = launch.inverterId ?? _inverterId;
    _reportSection = 'battery';
    _dateMode = 'battery_cycle';
  }

  Future<void> _chooseDate() async {
    final selected = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      locale: const Locale('pt', 'BR'),
      helpText: 'Escolha o dia do relatório',
    );
    if (selected != null) {
      setState(() {
        _date = selected;
        if (_reportSection == 'history') {
          _historyScale = 'date';
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final plantId = ref.watch(selectedPlantProvider);
    if (plantId == null) {
      return const SizedBox.shrink();
    }

    final dashboard = ref.watch(dashboardProvider(plantId));
    return dashboard.when(
      loading: () => const LoadingPanel(),
      error: (error, stackTrace) => Padding(
        padding: const EdgeInsets.all(20),
        child: ErrorPanel(
          error: error,
          onRetry: () => ref.invalidate(dashboardProvider(plantId)),
        ),
      ),
      data: (dashboardData) {
        final inverters = asJsonMaps(dashboardData['inverters']);
        if (inverters.isEmpty &&
            asJsonMaps(dashboardData['generation_devices']).isNotEmpty) {
          return _generationOnlyReports(context, plantId);
        }
        if (inverters.isEmpty) {
          return const Padding(
            padding: EdgeInsets.all(20),
            child: EmptyPanel(
              title: 'Sem inversores para comparar',
              message: 'Cadastre um inversor nesta planta para abrir seus relatórios.',
              icon: Icons.bar_chart_rounded,
            ),
          );
        }

        final availableIds = inverters
            .map((inverter) => int.tryParse('${inverter['id']}') ?? 0)
            .where((id) => id > 0)
            .toSet();
        final chosenInverter = availableIds.contains(_inverterId)
            ? _inverterId!
            : availableIds.first;
        if (_inverterId != chosenInverter) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              setState(() => _inverterId = chosenInverter);
            }
          });
        }
        final request = ReportQuery(
          plantId: plantId,
          inverterId: chosenInverter,
          date: _selectedDate,
          dateMode: _dateMode,
          dayStartHour: _dayStartHour,
          dayEndHour: _dayEndHour,
          scale: _reportSection == 'history' ? _historyScale : 'date',
          days: switch (_historyScale) {
            'hour' || 'date' => 1,
            'month' || 'year' => 365,
            _ => 7,
          },
          summaryDays: _summaryDays,
        );

        final isModes = _reportSection == 'modes';
        // Meu dia and Previsão bring their own inverter and day pickers and
        // talk to their own endpoints, not to the energy report.
        final isDay = _reportSection == 'day';
        final isOutlook = _reportSection == 'outlook';
        final ownsScreen = isDay || isOutlook;
        final list = ListView(
          key: const PageStorageKey('mobile-reports'),
          physics: isModes ? const AlwaysScrollableScrollPhysics() : null,
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 30),
          children: [
            Text(
              'RELATÓRIOS',
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                letterSpacing: 2,
                color: AppTheme.green,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 7),
            Text(
              isDay
                  ? 'O seu dia, hora a hora.'
                  : isOutlook
                  ? 'O sol dos próximos dias.'
                  : 'Consumo, do seu jeito.',
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            const SizedBox(height: 6),
            Text(
              isDay
                  ? 'De onde veio a energia da casa, em cada inversor.'
                  : isOutlook
                  ? 'O que a previsão do tempo significa para cada inversor.'
                  : 'Escolha um equipamento e um dia. Cada número vem das leituras gravadas.',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 18),
            _reportSections(context),
            const SizedBox(height: 12),
            if (!ownsScreen) ...[
              _filters(context, inverters, chosenInverter),
              const SizedBox(height: 16),
            ],
            if (isDay)
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: DayTimelineView(plantId: plantId),
                ),
              )
            else if (isOutlook)
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: SolarOutlookView(plantId: plantId),
                ),
              )
            else if (isModes)
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: ModesSection(
                    key: _modesKey,
                    plantId: plantId,
                    inverterId: chosenInverter,
                  ),
                ),
              )
            else
              ref
                  .watch(energyReportProvider(request))
                  .when(
                    loading: () => const LoadingPanel(),
                    error: (error, stackTrace) => ErrorPanel(
                      error: error,
                      onRetry: () =>
                          ref.invalidate(energyReportProvider(request)),
                    ),
                    data: (report) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _report(context, report, inverters, chosenInverter),
                        ..._generationSection(report),
                      ],
                    ),
                  ),
          ],
        );
        return isModes
            ? RefreshIndicator(
                onRefresh: () async => _modesKey.currentState?.refresh(),
                child: list,
              )
            : list;
      },
    );
  }

  /// Growatt on-grid history shown under the report, like the web panel.
  List<Widget> _generationSection(Map<String, dynamic> report) {
    final devices = GrowattDeviceReport.parseDevices(
      report['generation_only_devices'],
    );
    if (devices.isEmpty) {
      return const [];
    }
    return [const SizedBox(height: 26), GrowattReportSection(devices: devices)];
  }

  /// Plants with only an on-grid inverter have no inverter to pick: the whole
  /// screen is the generation history.
  Widget _generationOnlyReports(BuildContext context, int plantId) {
    final report = ref.watch(generationReportProvider(plantId));
    return RefreshIndicator(
      onRefresh: () => ref.refresh(generationReportProvider(plantId).future),
      child: ListView(
        key: const PageStorageKey('mobile-reports-generation'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 30),
        children: [
          Text(
            'RELATÓRIOS',
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              letterSpacing: 2,
              color: AppTheme.green,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 7),
          Text(
            'Quanto o sol gerou.',
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          const SizedBox(height: 6),
          Text(
            'Cada número vem das leituras guardadas do seu inversor.',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 18),
          report.when(
            loading: () => const LoadingPanel(),
            error: (error, stackTrace) => ErrorPanel(
              error: error,
              onRetry: () => ref.invalidate(generationReportProvider(plantId)),
            ),
            data: (data) {
              final devices = GrowattDeviceReport.parseDevices(
                data['generation_only_devices'],
              );
              if (devices.isEmpty) {
                return const EmptyPanel(
                  title: 'Ainda sem leituras',
                  message: 'Assim que o inversor enviar a primeira leitura, o histórico de geração aparece aqui.',
                  icon: Icons.wb_sunny_outlined,
                );
              }
              return GrowattReportSection(devices: devices);
            },
          ),
        ],
      ),
    );
  }

  Widget _filters(
    BuildContext context,
    List<Map<String, dynamic>> inverters,
    int chosenInverter,
  ) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Visualização', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            key: ValueKey('inverter-$chosenInverter'),
            initialValue: chosenInverter,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Inversor'),
            items: inverters.map((inverter) {
              final id = int.tryParse('${inverter['id']}') ?? 0;
              final nickname = inverter['nickname']?.toString().trim();
              final name = nickname != null && nickname.isNotEmpty
                  ? nickname
                  : inverter['name']?.toString() ?? 'Inversor';
              return DropdownMenuItem(
                value: id,
                child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
              );
            }).toList(),
            onChanged: (value) {
              if (value != null) {
                setState(() => _inverterId = value);
              }
            },
          ),
          if (_reportSection == 'history') ...[
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _historyScale,
              decoration: const InputDecoration(
                labelText: 'Período do histórico',
              ),
              items: const [
                DropdownMenuItem(
                  value: 'hour',
                  child: Text('Últimas 24 horas'),
                ),
                DropdownMenuItem(value: 'date', child: Text('Dia escolhido')),
                DropdownMenuItem(value: 'day', child: Text('Últimos 7 dias')),
                DropdownMenuItem(
                  value: 'month',
                  child: Text('Últimos 12 meses'),
                ),
                DropdownMenuItem(value: 'year', child: Text('Ano atual')),
              ],
              onChanged: (value) {
                if (value != null) {
                  setState(() => _historyScale = value);
                }
              },
            ),
          ],
          if (_reportSection != 'modes' &&
              (_reportSection != 'history' || _historyScale == 'date')) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _chooseDate,
              icon: const Icon(Icons.calendar_month_outlined),
              label: Text(
                DateFormat('EEEE, d MMMM yyyy', 'pt_BR').format(_date),
              ),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(50),
                alignment: Alignment.centerLeft,
              ),
            ),
          ],
          if (_reportSection == 'planning') ...[
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              initialValue: _summaryDays,
              decoration: const InputDecoration(
                labelText: 'Dias de referência',
              ),
              items: const [7, 14, 30]
                  .map(
                    (days) => DropdownMenuItem(
                      value: days,
                      child: Text('Últimos $days dias completos'),
                    ),
                  )
                  .toList(),
              onChanged: (value) {
                if (value != null) {
                  setState(() => _summaryDays = value);
                }
              },
            ),
          ],
          if ((_reportSection == 'history' && _historyScale == 'date') ||
              _reportSection == 'battery') ...[
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _dateMode,
              decoration: const InputDecoration(
                labelText: 'Faixa do relatório',
              ),
              items: const [
                DropdownMenuItem(
                  value: 'day',
                  child: Text('Dia inteiro · 00h–23:59'),
                ),
                DropdownMenuItem(
                  value: 'battery_night',
                  child: Text('Noite · 16h–10h do dia seguinte'),
                ),
                DropdownMenuItem(
                  value: 'battery_cycle',
                  child: Text('Ciclo da bateria · 16h–16h'),
                ),
              ],
              onChanged: (value) {
                if (value != null) {
                  setState(() => _dateMode = value);
                }
              },
            ),
          ],
          if (_reportSection != 'battery' && _reportSection != 'modes') ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _hourDropdown(
                    context,
                    'Início solar',
                    _dayStartHour,
                    List.generate(9, (index) => index + 6),
                    (value) {
                      setState(() {
                        _dayStartHour = value;
                        if (_dayEndHour < value + 3) {
                          _dayEndHour = math.min(20, value + 3);
                        }
                      });
                    },
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _hourDropdown(
                    context,
                    'Fim solar',
                    _dayEndHour,
                    List.generate(9, (index) => index + 12),
                    (value) {
                      setState(() {
                        _dayEndHour = value;
                        if (value < _dayStartHour + 3) {
                          _dayStartHour = math.max(6, value - 3);
                        }
                      });
                    },
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    ),
  );

  Widget _reportSections(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children:
        [
          ('day', 'Meu dia', Icons.today_rounded),
          ('outlook', 'Previsão', Icons.wb_sunny_outlined),
          ('planning', 'Planejamento', Icons.lightbulb_outline_rounded),
          ('history', 'Histórico', Icons.show_chart_rounded),
          ('battery', 'Bateria', Icons.battery_charging_full_rounded),
          ('simulation', 'Simulações', Icons.solar_power_rounded),
          ('modes', 'Modos', Icons.compare_arrows_rounded),
        ].map((item) {
          final (value, label, icon) = item;
          return ChoiceChip(
            selected: _reportSection == value,
            avatar: Icon(icon, size: 18),
            label: Text(label),
            onSelected: (selected) {
              if (selected) {
                setState(() {
                  _reportSection = value;
                  if (value == 'battery' && _dateMode == 'day') {
                    _dateMode = 'battery_cycle';
                  }
                  if (value != 'battery') {
                    _dateMode = 'day';
                  }
                  if (value == 'history' && _historyScale != 'date') {
                    _historyScale = 'date';
                  }
                });
              }
            },
            selectedColor: AppTheme.green.withValues(alpha: 0.16),
            labelStyle: TextStyle(
              color: _reportSection == value ? AppTheme.green : null,
              fontWeight: _reportSection == value ? FontWeight.w700 : null,
            ),
          );
        }).toList(),
  );

  Widget _hourDropdown(
    BuildContext context,
    String label,
    int value,
    List<int> options,
    ValueChanged<int> onChanged,
  ) => DropdownButtonFormField<int>(
    initialValue: value,
    decoration: InputDecoration(
      labelText: label,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    ),
    items: options
        .map(
          (hour) => DropdownMenuItem(
            value: hour,
            child: Text('${hour.toString().padLeft(2, '0')}:00'),
          ),
        )
        .toList(),
    onChanged: (hour) {
      if (hour != null) {
        onChanged(hour);
      }
    },
  );

  Widget _historyReport(
    BuildContext context,
    Map<String, dynamic> report,
    String inverterName,
  ) {
    final scale = report['scale']?.toString() ?? 'date';
    final hourly = asJsonMaps(report['hourly']);
    final periods = asJsonMaps(report['periods']);
    final periodAverages = asJsonMap(report['period_averages']);
    final hourlyTotals = asJsonMap(report['hourly_totals']);

    if (scale == 'hour') {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(inverterName, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 4),
          const StatusBadge(
            label: 'Últimas 24 horas · leituras medidas',
            color: AppTheme.green,
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _PeriodSummary(
                  color: AppTheme.orange,
                  title: 'DIA',
                  label: 'Janela solar',
                  period: hourlyTotals['day'],
                  start: _dayStartHour,
                  end: _dayEndHour,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _PeriodSummary(
                  color: AppTheme.purple,
                  title: 'NOITE',
                  label: 'Complementar',
                  period: hourlyTotals['night'],
                  start: _dayEndHour,
                  end: _dayStartHour,
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          SectionHeading(
            'Consumo hora a hora',
            trailing: Text('${hourly.length} horas'),
          ),
          if (hourly.isEmpty)
            const EmptyPanel(
              title: 'Sem leituras neste período',
              message: 'As horas sem dados permanecem em branco; não são tratadas como consumo zero.',
            )
          else
            _hourlyGrid(context, hourly),
        ],
      );
    }

    if (scale == 'date') {
      final day = periods
          .where((period) => period['period'] == 'day')
          .firstOrNull;
      final night = periods
          .where((period) => period['period'] == 'night')
          .firstOrNull;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(inverterName, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          _DailyHistoryCard(
            date: _selectedDate,
            day: day,
            night: night,
            dayStartHour: _dayStartHour,
            dayEndHour: _dayEndHour,
          ),
          const SizedBox(height: 16),
          SectionHeading(
            'Consumo hora a hora',
            trailing: Text('${hourly.length} horas'),
          ),
          if (hourly.isEmpty)
            const EmptyPanel(
              title: 'Sem leituras neste dia',
              message:
                  'Escolha outra data ou aguarde novas leituras do inversor.',
            )
          else
            _hourlyGrid(context, hourly),
        ],
      );
    }

    if (scale == 'month' || scale == 'year') {
      final byMonth = <String, List<Map<String, dynamic>>>{};
      for (final period in periods) {
        final date = period['date']?.toString();
        if (date == null || date.length < 7) {
          continue;
        }
        byMonth.putIfAbsent(date.substring(0, 7), () => []).add(period);
      }
      final months = byMonth.keys.toList()..sort((a, b) => b.compareTo(a));
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(inverterName, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 5),
          Text(
            scale == 'month'
                ? 'Últimos 12 meses · energia registrada por mês'
                : 'Ano atual · energia registrada por mês',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          if (months.isEmpty)
            const EmptyPanel(
              title: 'Sem histórico disponível',
              message: 'As leituras mensais aparecerão aqui quando houver dados registrados.',
            )
          else
            ...months.map((month) {
              final values = byMonth[month]!;
              final day = _rollUpHistoryPeriod(values, 'day');
              final night = _rollUpHistoryPeriod(values, 'night');
              return _MonthlyHistoryCard(
                month: month,
                day: day,
                night: night,
                dayStartHour: _dayStartHour,
                dayEndHour: _dayEndHour,
              );
            }),
        ],
      );
    }

    final byDate = <String, List<Map<String, dynamic>>>{};
    for (final period in periods) {
      final date = period['date']?.toString();
      if (date != null) {
        byDate.putIfAbsent(date, () => []).add(period);
      }
    }
    final dates = byDate.keys.toList()..sort((a, b) => b.compareTo(a));
    final averageDay = asJsonMap(periodAverages['day']);
    final averageNight = asJsonMap(periodAverages['night']);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(inverterName, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 5),
        Text(
          scale == 'day' ? 'Últimos 7 dias' : 'Histórico por data',
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _PeriodSummary(
                color: AppTheme.orange,
                title: 'DIA',
                label: 'Média por período',
                period: averageDay,
                start: _dayStartHour,
                end: _dayEndHour,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _PeriodSummary(
                color: AppTheme.purple,
                title: 'NOITE',
                label: 'Média complementar',
                period: averageNight,
                start: _dayEndHour,
                end: _dayStartHour,
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        SectionHeading('Consumo, por dia'),
        if (dates.isEmpty)
          const EmptyPanel(
            title: 'Sem histórico disponível',
            message:
                'As leituras por dia aparecerão aqui quando forem recebidas.',
          )
        else
          ...dates.map((date) {
            final items = byDate[date]!;
            return _DailyHistoryCard(
              date: date,
              day: items.where((item) => item['period'] == 'day').firstOrNull,
              night: items
                  .where((item) => item['period'] == 'night')
                  .firstOrNull,
              dayStartHour: _dayStartHour,
              dayEndHour: _dayEndHour,
            );
          }),
      ],
    );
  }

  Map<String, dynamic>? _rollUpHistoryPeriod(
    List<Map<String, dynamic>> periods,
    String name,
  ) {
    final rows = periods.where((period) => period['period'] == name).toList();
    final observed = rows
        .map((period) => parseNumber(period['consumption_kwh']))
        .whereType<double>()
        .toList();
    if (rows.isEmpty || observed.isEmpty) {
      return null;
    }
    final expectedSeconds = rows.fold<double>(
      0,
      (total, period) =>
          total + (parseNumber(period['expected_sensor_seconds']) ?? 0),
    );
    final coveredSeconds = rows.fold<double>(
      0,
      (total, period) => total + (parseNumber(period['load_seconds']) ?? 0),
    );
    final completeDays = rows.where((period) {
      return period['complete'] == true &&
          (parseNumber(period['coverage_percent']) ?? 0) >= 95;
    }).length;
    return {
      'period': name,
      'consumption_kwh': observed.fold<double>(
        0,
        (total, value) => total + value,
      ),
      'coverage_percent': expectedSeconds > 0
          ? (coveredSeconds / expectedSeconds * 100).clamp(0, 100)
          : null,
      'complete_periods': completeDays,
      'observed_days': observed.length,
    };
  }

  Widget _batteryReport(
    BuildContext context,
    Map<String, dynamic> report,
    Map<String, dynamic> inverter,
    String inverterName,
  ) {
    final config = asJsonMap(inverter['battery_config']);
    final estimate = asJsonMap(inverter['battery_estimate']);
    final autonomy =
        asJsonMaps(report['autonomy'])
            .where((item) => '${item['inverter_id']}' == '${inverter['id']}')
            .firstOrNull ??
        <String, dynamic>{};
    final selectedCycle = asJsonMap(autonomy['selected_cycle']);
    final cycleScenario = asJsonMap(selectedCycle['battery_scenario']);
    final dailyPeriods = asJsonMaps(report['periods']);
    final day = dailyPeriods
        .where((item) => item['period'] == 'day')
        .firstOrNull;
    final night = dailyPeriods
        .where((item) => item['period'] == 'night')
        .firstOrNull;
    final soc = parseNumber(estimate['soc_percent']);
    final socCandidate =
        parseNumber(estimate['soc_candidate_percent']) ??
        parseNumber(estimate['soc_main_candidate_percent']);
    final socVerified =
        estimate['soc_candidate_verified'] == true ||
        estimate['soc_source'] == 'verified_bms' ||
        estimate['soc_source'] == 'verified_inverter_register';
    final capacity =
        parseNumber(estimate['nominal_kwh']) ??
        parseNumber(config['nominal_kwh']);
    final usable = parseNumber(estimate['usable_kwh']);
    final available = parseNumber(estimate['available_kwh_ac']);
    final runtime = runtimeForecastView(estimate);
    final batteryFlow = batteryFlowReading(inverter);
    final forecast = asJsonMap(estimate['forecast']);
    final selectedNightKwh =
        parseNumber(selectedCycle['night_consumption_kwh']) ??
        parseNumber(night?['consumption_kwh']);
    final selectedCoverage =
        parseNumber(selectedCycle['night_coverage_percent']) ??
        parseNumber(night?['coverage_percent']);
    final quantity = int.tryParse('${config['quantity']}');
    final model = config['model']?.toString() ?? 'Banco não identificado';
    final nominalText = capacity == null
        ? 'Capacidade não cadastrada'
        : '${formatEnergy(capacity)} nominais';
    final socSource = switch (estimate['soc_source']?.toString()) {
      'verified_bms' =>
        'Leitura do sistema de gerenciamento da bateria validada',
      'verified_inverter_register' => 'Leitura do inversor validada',
      'operator_estimate' => 'Estimativa informada pelo responsável',
      'unverified_bms' => 'Dado recebido do sistema da bateria em validação',
      'unverified_inverter_register' => 'Dado do inversor em validação',
      _ => 'Sem indicação confiável',
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(inverterName, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            StatusBadge(
              label: quantity == null ? model : '$quantity × $model',
              color: AppTheme.green,
            ),
            StatusBadge(
              label: socVerified
                  ? 'Carga validada'
                  : estimate['soc_source'] == 'operator_estimate'
                  ? 'Carga estimada'
                  : socCandidate != null
                  ? 'Carga em validação'
                  : 'Carga sem confirmação',
              color: socVerified ? AppTheme.green : AppTheme.orange,
            ),
          ],
        ),
        const SizedBox(height: 14),
        Text(nominalText, style: Theme.of(context).textTheme.bodyMedium),
        const SizedBox(height: 5),
        Text(
          socSource,
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
        if (!socVerified && socCandidate != null) ...[
          const SizedBox(height: 8),
          StatusBadge(
            label:
                'Carga indicada: ${formatValue(socCandidate, decimals: 0)}% · ainda não confirmada',
            color: AppTheme.orange,
          ),
        ],
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, constraints) {
            const spacing = 10.0;
            final columns = constraints.maxWidth >= 600 ? 3 : 2;
            final width =
                (constraints.maxWidth - spacing * (columns - 1)) / columns;
            final tiles = <Widget>[
              if (soc != null)
                MetricTile(
                  label: 'Carga usada no cálculo',
                  value: '${formatValue(soc, decimals: 0)}%',
                  icon: Icons.battery_5_bar_rounded,
                  note: socSource,
                  tint: socVerified ? AppTheme.green : AppTheme.orange,
                ),
              if (usable != null)
                MetricTile(
                  label: 'Energia utilizável',
                  value: formatEnergy(usable),
                  icon: Icons.battery_charging_full_rounded,
                  note: 'Estimativa pela capacidade cadastrada',
                  tint: AppTheme.purple,
                ),
              if (available != null)
                MetricTile(
                  label: 'Energia disponível na saída',
                  value: formatEnergy(available),
                  icon: Icons.electric_bolt_rounded,
                  note: 'Estimativa após perdas de conversão',
                  tint: AppTheme.orange,
                ),
              if (runtime != null)
                MetricTile(
                  label: 'Autonomia agora',
                  value: runtime.headline,
                  icon: Icons.schedule_rounded,
                  note: [?runtime.until, runtime.basis].join('\n'),
                  noteMaxLines: 3,
                  tint: AppTheme.green,
                ),
              if (batteryFlow != null)
                MetricTile(
                  label: batteryFlow.label,
                  value: batteryFlow.value,
                  icon: Icons.electric_meter_outlined,
                  note: batteryFlow.note,
                  tint: AppTheme.purple,
                ),
            ];
            return Wrap(
              spacing: spacing,
              runSpacing: spacing,
              children: tiles
                  .map((tile) => SizedBox(width: width, child: tile))
                  .toList(),
            );
          },
        ),
        const SizedBox(height: 14),
        if (BatteryForecastCard.hasContent(forecast))
          BatteryForecastCard(forecast: forecast)
        else if (runtime != null)
          _RuntimeFallbackCard(runtime: runtime, estimate: estimate),
        const SizedBox(height: 18),
        SectionHeading('Consumo no período escolhido'),
        Row(
          children: [
            Expanded(
              child: _PeriodSummary(
                color: AppTheme.orange,
                title: 'DIA',
                label: 'Janela solar',
                period: day,
                start: _dayStartHour,
                end: _dayEndHour,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _PeriodSummary(
                color: AppTheme.purple,
                title: 'NOITE',
                label: 'Complementar',
                period: night,
                start: _dayEndHour,
                end: _dayStartHour,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const StatusBadge(
                  label: 'Simulação com bateria cheia às 16h',
                  color: AppTheme.purple,
                ),
                const SizedBox(height: 10),
                Text(
                  selectedNightKwh == null
                      ? 'Sem leituras suficientes para simular este ciclo.'
                      : 'Consumo observado: ${formatEnergy(selectedNightKwh)}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  cycleScenario['autonomy_from_full_hours'] == null
                      ? 'A autonomia depende de cobertura adequada, topologia validada e dados de bateria suficientes.'
                      : 'Autonomia estimada: ${formatValue(cycleScenario['autonomy_from_full_hours'], decimals: 1)} h · ${formatValue(selectedCoverage, decimals: 0)}% de cobertura.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'A carga e a autonomia informam a origem do cálculo. A autonomia usa o consumo de agora, o consumo próprio do inversor e a reserva da bateria.',
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }

  Widget _simulationReport(
    BuildContext context,
    Map<String, dynamic> report,
    Map<String, dynamic> summary,
    String inverterName,
    Map<String, dynamic>? day,
    Map<String, dynamic>? night,
    double? dayKwp,
    double? rechargeKwp,
    Map<String, dynamic> solarScenario,
    List<Map<String, dynamic>> hourly,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(inverterName, style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 4),
      Text(
        'Cenário baseado no dia ${formatDate(_selectedDate)} e nas leituras deste inversor.',
        style: Theme.of(context).textTheme.bodySmall
            ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
      const SizedBox(height: 12),
      Row(
        children: [
          Expanded(
            child: _PeriodSummary(
              color: AppTheme.orange,
              title: 'DIA',
              label: 'Consumo observado',
              period: day,
              start: _dayStartHour,
              end: _dayEndHour,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _PeriodSummary(
              color: AppTheme.purple,
              title: 'NOITE',
              label: 'Complementar',
              period: night,
              start: _dayEndHour,
              end: _dayStartHour,
            ),
          ),
        ],
      ),
      const SizedBox(height: 12),
      Card(
        child: SwitchListTile.adaptive(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 4,
          ),
          value: _includeBatteryRecharge,
          onChanged: (value) => setState(() => _includeBatteryRecharge = value),
          title: const Text('Incluir recarga da bateria'),
          subtitle: const Text(
            'Considerar a energia necessária para recarregar o banco de 10% a 100%.',
          ),
          secondary: const Icon(Icons.battery_charging_full_rounded),
        ),
      ),
      const SizedBox(height: 10),
      _simulationCard(
        context,
        dayKwp,
        rechargeKwp,
        includeBatteryRecharge: _includeBatteryRecharge,
      ),
      const SizedBox(height: 12),
      OutlinedButton.icon(
        onPressed: () => _showCalculation(
          context,
          report,
          summary,
          day,
          night,
          solarScenario,
        ),
        icon: const Icon(Icons.functions_rounded),
        label: const Text('Abrir memória de cálculo'),
        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
      ),
      if (hourly.isNotEmpty) ...[
        const SizedBox(height: 16),
        SectionHeading('Consumo observado, hora a hora'),
        _hourlyGrid(context, hourly),
      ],
      const SizedBox(height: 8),
      Text(
        'Simulação informativa: usa as leituras históricas e a irradiação de referência cadastrada. Não é previsão do tempo nem confirmação de compatibilidade elétrica dos módulos.',
        style: Theme.of(context).textTheme.bodySmall
            ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
    ],
  );

  Widget _report(
    BuildContext context,
    Map<String, dynamic> report,
    List<Map<String, dynamic>> inverters,
    int inverterId,
  ) {
    final selectedInverter = inverters.firstWhere(
      (inverter) => '${inverter['id']}' == '$inverterId',
    );
    final inverterName =
        (selectedInverter['nickname']?.toString().trim().isNotEmpty ?? false)
        ? selectedInverter['nickname'].toString()
        : selectedInverter['name']?.toString() ?? 'Inversor';
    final summaryList = asJsonMaps(
      asJsonMap(report['planning_summary'])['inverters'],
    );
    final summary =
        summaryList
            .where((item) => '${item['inverter_id']}' == '$inverterId')
            .firstOrNull ??
        (summaryList.isNotEmpty ? summaryList.first : <String, dynamic>{});

    if (_reportSection == 'history') {
      return _historyReport(context, report, inverterName);
    }
    if (_reportSection == 'battery') {
      return _batteryReport(context, report, selectedInverter, inverterName);
    }

    final periods = asJsonMaps(report['periods']);
    final dayPeriod = periods
        .where((period) => period['period'] == 'day')
        .firstOrNull;
    final nightPeriod = periods
        .where((period) => period['period'] == 'night')
        .firstOrNull;
    final hourly = asJsonMaps(report['hourly']);
    final dailyPeriod =
        asJsonMaps(summary['daily_periods'])
            .where((period) => period['date']?.toString() == _selectedDate)
            .firstOrNull ??
        <String, dynamic>{};
    final solarScenario = asJsonMap(dailyPeriod['solar_scenario']);
    final solar = asJsonMap(summary['solar']);
    final dayKwp =
        parseNumber(solarScenario['day_window_minimum_kwp']) ??
        parseNumber(solar['minimum_kwp_for_day_consumption']);
    final rechargeKwp =
        parseNumber(solarScenario['minimum_kwp_with_battery_recharge']) ??
        parseNumber(solar['minimum_kwp_with_battery_recharge']);
    final hourlyTotals = asJsonMap(report['hourly_totals']);

    if (_reportSection == 'simulation') {
      return _simulationReport(
        context,
        report,
        summary,
        inverterName,
        dayPeriod,
        nightPeriod,
        dayKwp,
        rechargeKwp,
        solarScenario,
        hourly,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                inverterName,
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            Text(
              _dateModeLabel,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _PeriodSummary(
                color: AppTheme.orange,
                title: 'DIA',
                label: 'Consumo solar',
                period: dayPeriod ?? hourlyTotals['day'],
                start: _dayStartHour,
                end: _dayEndHour,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _PeriodSummary(
                color: AppTheme.purple,
                title: 'NOITE',
                label: 'Complementar',
                period: nightPeriod ?? hourlyTotals['night'],
                start: _dayEndHour,
                end: _dayStartHour,
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        _simulationCard(context, dayKwp, rechargeKwp),
        const SizedBox(height: 18),
        SectionHeading(
          'Energia hora a hora',
          trailing: Text(
            '${hourly.length} h',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        if (hourly.isEmpty)
          const EmptyPanel(
            title: 'Sem leituras neste período',
            message: 'Quando houver dados suficientes, o consumo e a geração medidos aparecerão por hora.',
          )
        else
          _hourlyGrid(context, hourly),
        const SizedBox(height: 14),
        OutlinedButton.icon(
          onPressed: () => _showCalculation(
            context,
            report,
            summary,
            dayPeriod,
            nightPeriod,
            solarScenario,
          ),
          icon: const Icon(Icons.functions_rounded),
          label: const Text('Ver memória de cálculo'),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(50),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'Consumo e geração são exibidos apenas quando foram medidos. As placas são uma estimativa baseada no perfil solar e nos dados disponíveis.',
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }

  String get _dateModeLabel => switch (_dateMode) {
    'battery_night' => '16h–10h',
    'battery_cycle' => '16h–16h',
    _ => '00h–23:59',
  };

  Widget _simulationCard(
    BuildContext context,
    double? dayKwp,
    double? rechargeKwp, {
    bool includeBatteryRecharge = true,
  }) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Placas para este cenário',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              DropdownButton<int>(
                value: _moduleWp,
                underline: const SizedBox.shrink(),
                items: const [460, 500, 550, 600, 650, 700, 715]
                    .map(
                      (wp) =>
                          DropdownMenuItem(value: wp, child: Text('$wp Wp')),
                    )
                    .toList(),
                onChanged: (value) {
                  if (value != null) {
                    setState(() => _moduleWp = value);
                  }
                },
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Estimativa do inversor selecionado · módulos inteiros',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 14),
          _ModuleEstimate(
            label: 'Para o consumo do dia',
            kwp: dayKwp,
            moduleWp: _moduleWp,
            color: AppTheme.orange,
          ),
          if (includeBatteryRecharge) ...[
            const SizedBox(height: 10),
            _ModuleEstimate(
              label: 'Com recarga da bateria',
              kwp: rechargeKwp,
              moduleWp: _moduleWp,
              color: AppTheme.purple,
            ),
          ] else ...[
            const SizedBox(height: 10),
            const StatusBadge(
              label: 'Recarga da bateria fora desta simulação',
              color: AppTheme.purple,
            ),
          ],
          const SizedBox(height: 12),
          const Text(
            'Estimativa: considera consumo observado, irradiação histórica, limites cadastrados de carga e eficiência configurada. Não é previsão do tempo.',
          ),
        ],
      ),
    ),
  );

  Widget _hourlyGrid(BuildContext context, List<Map<String, dynamic>> hourly) {
    final values = hourly
        .map((entry) => parseNumber(entry['consumption_kwh']) ?? 0)
        .toList();
    final maxValue = values.fold<double>(0, math.max);
    return LayoutBuilder(
      builder: (context, constraints) {
        const spacing = 8.0;
        final columns = constraints.maxWidth > 650 ? 3 : 2;
        final width =
            (constraints.maxWidth - spacing * (columns - 1)) / columns;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: hourly.map((entry) {
            final date = DateTime.tryParse(entry['start']?.toString() ?? '')
                ?.toLocal();
            final hour =
                date?.hour ??
                int.tryParse(
                  entry['label']?.toString().split(':').first ?? '',
                ) ??
                -1;
            final isDay = hour >= _dayStartHour && hour < _dayEndHour;
            final color = isDay ? AppTheme.orange : AppTheme.purple;
            final consumption = parseNumber(entry['consumption_kwh']);
            final solar = parseNumber(entry['solar_kwh']);
            final coverage = parseNumber(entry['coverage_percent']);
            final ratio = consumption == null || maxValue <= 0
                ? 0.0
                : (consumption / maxValue).clamp(0.0, 1.0);
            return SizedBox(
              width: width,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.075),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            entry['label']?.toString() ?? '—',
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                        Text(
                          consumption == null
                              ? '— kWh'
                              : formatEnergy(consumption),
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: color,
                              ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: LinearProgressIndicator(
                        value: ratio,
                        minHeight: 5,
                        color: color,
                        backgroundColor: color.withValues(alpha: 0.12),
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      'Solar ${solar == null ? '—' : formatEnergy(solar)} · ${coverage == null ? 'cobertura indisponível' : '${formatValue(coverage, decimals: 0)}% coberto'}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(fontSize: 10),
                    ),
                  ],
                ),
              ),
            );
          }).toList(),
        );
      },
    );
  }

  Future<void> _showCalculation(
    BuildContext context,
    Map<String, dynamic> report,
    Map<String, dynamic> summary,
    Map<String, dynamic>? day,
    Map<String, dynamic>? night,
    Map<String, dynamic> solarScenario,
  ) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) {
      final battery = asJsonMap(summary['battery']);
      final solar = asJsonMap(summary['solar']);
      return SafeArea(
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.78,
          maxChildSize: 0.94,
          builder: (context, scrollController) => ListView(
            controller: scrollController,
            padding: const EdgeInsets.fromLTRB(22, 8, 22, 28),
            children: [
              Text(
                'De onde vêm os números',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 6),
              Text(
                '${formatDate(_selectedDate)} · ${summary['name'] ?? 'Inversor'}',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: 18),
              _CalculationLine(label: 'Consumo no horário solar', period: day),
              const SizedBox(height: 8),
              _CalculationLine(
                label: 'Consumo no horário complementar',
                period: night,
              ),
              const SizedBox(height: 16),
              Text(
                'Banco de baterias',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              _FactLine(
                'Energia nominal',
                formatEnergy(battery['nominal_kwh']),
              ),
              _FactLine(
                'Energia utilizável cadastrada',
                formatEnergy(battery['usable_kwh']),
              ),
              _FactLine(
                'Energia para recarga de 10% a 100%',
                formatEnergy(battery['recharge_10_to_100_dc_kwh']),
              ),
              _FactLine(
                'Reserva mínima',
                formatValue(
                  battery['reserve_soc_percent_used'],
                  decimals: 0,
                  suffix: '%',
                ),
              ),
              _FactLine(
                'Limite de carga do inversor',
                formatValue(
                  battery['charge_current_limit_a'],
                  decimals: 0,
                  suffix: ' A',
                ),
              ),
              _FactLine(
                'Potência de carga permitida',
                formatValue(
                  battery['charge_power_limit_kw'],
                  decimals: 2,
                  suffix: ' kW',
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Cenário solar',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              _FactLine(
                'Irradiação diária usada',
                formatValue(
                  solar['yield_kwh_per_kwp_day'],
                  decimals: 2,
                  suffix: ' kWh/kWp/dia',
                ),
              ),
              _FactLine(
                'Geração por kWp no horário solar',
                formatValue(
                  solarScenario['day_window_yield_kwh_per_kwp'],
                  decimals: 2,
                  suffix: ' kWh/kWp',
                ),
              ),
              _FactLine(
                'Consumo nas horas de sol',
                formatEnergy(solarScenario['daylight_consumption_kwh']),
              ),
              _FactLine(
                'Origem do perfil solar',
                _solarSource(solar['yield_source']),
              ),
              const SizedBox(height: 16),
              Text(
                'Medição e limitações',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Text(
                report['method']?.toString() ?? 'O relatório integra as medições disponíveis e exclui lacunas de leitura.',
              ),
              const SizedBox(height: 8),
              const Text(
                'As placas calculadas são um cenário de dimensionamento. A geração real varia com clima, sombra, orientação, inclinação e instalação elétrica.',
              ),
            ],
          ),
        ),
      );
    },
  );

  String _solarSource(Object? value) => switch (value?.toString()) {
    'pv_profile' => 'Perfil solar histórico',
    'location_estimate' => 'Estimativa pela localização cadastrada',
    'installed_arrays' => 'Arranjos cadastrados',
    _ => 'Sem fonte solar suficiente',
  };
}

class _DailyHistoryCard extends StatelessWidget {
  const _DailyHistoryCard({
    required this.date,
    required this.day,
    required this.night,
    required this.dayStartHour,
    required this.dayEndHour,
  });

  final String date;
  final Map<String, dynamic>? day;
  final Map<String, dynamic>? night;
  final int dayStartHour;
  final int dayEndHour;

  @override
  Widget build(BuildContext context) {
    final parsedDate = DateTime.tryParse(date);
    final title = parsedDate == null
        ? date
        : DateFormat('d MMMM yyyy', 'pt_BR').format(parsedDate);

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(13),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _HistoryPeriodPanel(
                    period: day,
                    title: 'DIA',
                    color: AppTheme.orange,
                    start: dayStartHour,
                    end: dayEndHour,
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: _HistoryPeriodPanel(
                    period: night,
                    title: 'NOITE',
                    color: AppTheme.purple,
                    start: dayEndHour,
                    end: dayStartHour,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MonthlyHistoryCard extends StatelessWidget {
  const _MonthlyHistoryCard({
    required this.month,
    required this.day,
    required this.night,
    required this.dayStartHour,
    required this.dayEndHour,
  });

  final String month;
  final Map<String, dynamic>? day;
  final Map<String, dynamic>? night;
  final int dayStartHour;
  final int dayEndHour;

  @override
  Widget build(BuildContext context) {
    final parsedMonth = DateTime.tryParse('$month-01');
    final title = parsedMonth == null
        ? month
        : DateFormat('MMMM yyyy', 'pt_BR').format(parsedMonth);

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(13),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 7),
            const StatusBadge(
              label: 'Energia registrada',
              color: AppTheme.green,
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _HistoryPeriodPanel(
                    period: day,
                    title: 'DIA',
                    color: AppTheme.orange,
                    start: dayStartHour,
                    end: dayEndHour,
                    monthly: true,
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: _HistoryPeriodPanel(
                    period: night,
                    title: 'NOITE',
                    color: AppTheme.purple,
                    start: dayEndHour,
                    end: dayStartHour,
                    monthly: true,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _HistoryPeriodPanel extends StatelessWidget {
  const _HistoryPeriodPanel({
    required this.period,
    required this.title,
    required this.color,
    required this.start,
    required this.end,
    this.monthly = false,
  });

  final Map<String, dynamic>? period;
  final String title;
  final Color color;
  final int start;
  final int end;
  final bool monthly;

  @override
  Widget build(BuildContext context) {
    final consumption = parseNumber(period?['consumption_kwh']);
    final coverage = parseNumber(period?['coverage_percent']);
    final complete = period?['complete'] == true;
    final goodPeriods = int.tryParse('${period?['complete_periods']}') ?? 0;
    final observedDays = int.tryParse('${period?['observed_days']}') ?? 0;
    final coverageText = monthly
        ? '$goodPeriods dia(s) completos · $observedDays com leitura'
        : period == null || coverage == null
        ? 'Sem cobertura suficiente'
        : '${formatValue(coverage, decimals: 0)}% de cobertura · ${complete ? 'completo' : 'parcial'}';

    return Container(
      constraints: const BoxConstraints(minHeight: 112),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.11),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          StatusBadge(label: title, color: color),
          const SizedBox(height: 8),
          Text(
            consumption == null ? '— kWh' : formatEnergy(consumption),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(color: color, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 3),
          Text(
            '${start.toString().padLeft(2, '0')}h–${end.toString().padLeft(2, '0')}h${end <= start ? ' · dia seguinte' : ''}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelSmall,
          ),
          const SizedBox(height: 4),
          Text(
            coverageText,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _PeriodSummary extends StatelessWidget {
  const _PeriodSummary({
    required this.color,
    required this.title,
    required this.label,
    required this.period,
    required this.start,
    required this.end,
  });

  final Color color;
  final String title;
  final String label;
  final Map<String, dynamic>? period;
  final int start;
  final int end;

  @override
  Widget build(BuildContext context) {
    final consumption = period == null
        ? null
        : parseNumber(period!['consumption_kwh']);
    final coverage = period == null
        ? null
        : parseNumber(period!['coverage_percent']);
    final complete = period?['complete'] == true;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              color: color,
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 1,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 9),
          Text(
            consumption == null ? '—' : formatEnergy(consumption),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 4),
          Text(
            '${start.toString().padLeft(2, '0')}h–${end.toString().padLeft(2, '0')}h${end <= start ? ' · +1 dia' : ''}',
            style: Theme.of(context).textTheme.bodySmall
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 5),
          Text(
            period == null || coverage == null
                ? 'Sem cobertura suficiente'
                : '${formatValue(coverage, decimals: 0)}% de cobertura${complete ? ' · completo' : ' · parcial'}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _ModuleEstimate extends StatelessWidget {
  const _ModuleEstimate({
    required this.label,
    required this.kwp,
    required this.moduleWp,
    required this.color,
  });

  final String label;
  final double? kwp;
  final int moduleWp;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final quantity = requiredModuleCount(kwp, moduleWp);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(15),
      ),
      child: Row(
        children: [
          Icon(Icons.solar_power_rounded, color: color, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: 3),
                Text(
                  kwp == null
                      ? 'Sem dados suficientes'
                      : '${formatValue(kwp, decimals: 2)} kWp',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ],
            ),
          ),
          if (quantity != null)
            Text(
              '$quantity × $moduleWp Wp',
              textAlign: TextAlign.end,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
        ],
      ),
    );
  }
}

class _CalculationLine extends StatelessWidget {
  const _CalculationLine({required this.label, required this.period});

  final String label;
  final Map<String, dynamic>? period;

  @override
  Widget build(BuildContext context) => _FactLine(
    label,
    period == null || parseNumber(period!['consumption_kwh']) == null
        ? 'Sem leitura suficiente'
        : '${formatEnergy(period!['consumption_kwh'])} · ${formatValue(period!['coverage_percent'], decimals: 0)}% de cobertura',
  );
}

class _FactLine extends StatelessWidget {
  const _FactLine(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(label, style: Theme.of(context).textTheme.bodyMedium),
        ),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
      ],
    ),
  );
}

/// Shown when the server has no forecast text: the runtime of right now and
/// where the SoC comes from.
class _RuntimeFallbackCard extends StatelessWidget {
  const _RuntimeFallbackCard({required this.runtime, required this.estimate});

  final RuntimeForecastView runtime;
  final Map<String, dynamic> estimate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final socMessage = asJsonMap(
      estimate['soc_validation'],
    )['message']?.toString();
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
            'Autonomia indicativa agora',
            style: theme.textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.w800,
              color: AppTheme.green,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            runtime.webLine,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            [runtime.basis, ?socMessage].join('. '),
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
