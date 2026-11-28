import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/network/report_query.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../shared/app_widgets.dart';
import '../../shared/formatters.dart';
import 'day/day_timeline_view.dart';
import 'battery/battery_report.dart';
import 'battery/battery_view.dart';
import 'growatt/growatt_report_models.dart';
import 'growatt/growatt_report_section.dart';
import 'history/history_cards.dart';
import 'history/history_controls.dart';
import 'history/history_models.dart';
import 'history/history_report.dart';
import 'modes/modes_section.dart';
import 'outlook/solar_outlook_view.dart';
import 'planning/planning_controls.dart';
import 'planning/planning_models.dart';
import 'planning/planning_report.dart';
import 'simulations/simulation_report.dart';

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

  /// Histórico opens on one inverter; "Planta inteira" is an option, not the
  /// default.
  bool _wholePlant = false;

  /// The same for Planejamento: one inverter first, the whole plant on ask.
  bool _planningWhole = false;
  bool _includeBatteryRecharge = true;

  /// A day chosen from the Bateria tab ("Ver esse dia"), opened in Meu dia.
  String? _dayDate;
  int? _dayInverterId;

  /// The dashboard asked for a battery cycle: that cycle comes first, above
  /// the charts of the Bateria tab, until the tab is left.
  bool _cycleOnTop = false;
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
    _cycleOnTop = true;
  }

  /// "Ver esse dia" of the Bateria tab: that day of that inverter in Meu dia.
  void _openDay(String date, int inverterId) {
    setState(() {
      _reportSection = 'day';
      _dateMode = 'day';
      _dayDate = date;
      _dayInverterId = inverterId;
      _inverterId = inverterId;
    });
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
        final isHistory = _reportSection == 'history';
        final isPlanning = _reportSection == 'planning';
        final request = ReportQuery(
          plantId: plantId,
          // The planning summary covers every inverter of the plant whatever
          // the one asked for, so Planejamento asks for none and picking an
          // inverter there does not ask the server again.
          inverterId: isHistory
              ? (_wholePlant ? null : chosenInverter)
              : isPlanning
              ? null
              : chosenInverter,
          date: _selectedDate,
          dateMode: _dateMode,
          dayStartHour: _dayStartHour,
          dayEndHour: _dayEndHour,
          scale: isHistory ? _historyScale : 'date',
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
        final isBattery = _reportSection == 'battery';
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
                color: _accent(context),
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 7),
            Text(
              isDay
                  ? 'O seu dia, hora a hora.'
                  : isOutlook
                  ? 'O sol dos próximos dias.'
                  : isBattery
                  ? 'A sua bateria.'
                  : isHistory
                  ? 'O consumo da casa.'
                  : isPlanning
                  ? 'O consumo e as placas.'
                  : 'Consumo, do seu jeito.',
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            const SizedBox(height: 6),
            Text(
              isDay
                  ? 'De onde veio a energia da casa, em cada inversor.'
                  : isOutlook
                  ? 'O que a previsão do tempo significa para cada inversor.'
                  : isBattery
                  ? 'Quanta carga tem agora, quanto tempo dura e como se comportou.'
                  : isHistory
                  ? 'Quanto a casa gastou, hora a hora ou dia a dia, e quanto disso foi nas horas de sol.'
                  : isPlanning
                  ? 'Quanto a casa gasta nas horas de sol e no resto do dia, e quantas placas dariam conta.'
                  : 'Escolha um equipamento e um dia. Cada número vem das leituras gravadas.',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 18),
            _reportSections(context),
            const SizedBox(height: 12),
            if (isBattery && !_cycleOnTop)
              ..._batteryCharts(plantId, chosenInverter, after: false),
            if (!ownsScreen) ...[
              if (isBattery) ...[SectionHeading('Período escolhido')],
              if (isHistory)
                _historyControls(
                  inverters,
                  chosenInverter,
                  updated: updatedText(
                    ref.watch(energyReportProvider(request)).value,
                  ),
                )
              else if (isPlanning)
                _planningControls(
                  inverters,
                  chosenInverter,
                  windows: planningWindowsOf(
                    ref.watch(energyReportProvider(request)).value,
                  ),
                )
              else
                _filters(context, inverters, chosenInverter),
              const SizedBox(height: 16),
            ],
            if (isDay)
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: DayTimelineView(
                    key: ValueKey('day-$_dayDate-$_dayInverterId'),
                    plantId: plantId,
                    initialDate: _dayDate,
                    initialInverterId: _dayInverterId,
                  ),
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
            if (isBattery && _cycleOnTop)
              ..._batteryCharts(plantId, chosenInverter, after: true),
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

  /// The Bateria tab in charts. It sits above the cycle of the chosen day, or
  /// below it when the dashboard asked for a cycle.
  List<Widget> _batteryCharts(
    int plantId,
    int inverterId, {
    required bool after,
  }) => [
    if (after) const SizedBox(height: 26),
    BatteryView(
      plantId: plantId,
      dayStartHour: _dayStartHour,
      dayEndHour: _dayEndHour,
      inverterId: inverterId,
      onInverterChanged: (id) => setState(() => _inverterId = id),
      onOpenDay: _openDay,
    ),
    if (!after) const SizedBox(height: 26),
  ];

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
              color: _accent(context),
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
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const HistoryStateCard(
                    title: 'Esta planta não tem inversor com bateria',
                    text: 'Por isso não há consumo da casa medido aqui. Logo abaixo está a geração do equipamento ligado à rede.',
                  ),
                  const SizedBox(height: 20),
                  GrowattReportSection(devices: devices),
                ],
              );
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
          if (_reportSection != 'modes') ...[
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
          if (_reportSection == 'battery') ...[
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _dateMode,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Como quer acompanhar?',
              ),
              items: [
                for (final (value, label) in HistoryControls.modes)
                  DropdownMenuItem(
                    value: value,
                    child: Text(
                      label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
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
                    'Início das horas de sol',
                    _dayStartHour,
                    List.generate(9, (index) => index + 6),
                    _setDayStart,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _hourDropdown(
                    context,
                    'Fim das horas de sol',
                    _dayEndHour,
                    List.generate(9, (index) => index + 12),
                    _setDayEnd,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    ),
  );

  /// The sun hours are at least three hours long: moving one end moves the
  /// other when it has to.
  void _setDayStart(int value) => setState(() {
    _dayStartHour = value;
    if (_dayEndHour < value + 3) {
      _dayEndHour = math.min(20, value + 3);
    }
  });

  void _setDayEnd(int value) => setState(() {
    _dayEndHour = value;
    if (value < _dayStartHour + 3) {
      _dayStartHour = math.max(6, value - 3);
    }
  });

  /// The choices of Planejamento, in the words of the website.
  Widget _planningControls(
    List<Map<String, dynamic>> inverters,
    int chosenInverter, {
    String? windows,
  }) => PlanningControls(
    windowsText: windows,
    days: _summaryDays,
    inverters: [
      for (final inverter in inverters)
        (
          id: int.tryParse('${inverter['id']}') ?? 0,
          name: _inverterLabel(inverter),
        ),
    ],
    inverterId: _planningWhole ? null : chosenInverter,
    dayStartHour: _dayStartHour,
    dayEndHour: _dayEndHour,
    panelWatts: _moduleWp,
    onDays: (value) => setState(() => _summaryDays = value),
    onInverter: (value) => setState(() {
      _planningWhole = value == null;
      if (value != null) {
        _inverterId = value;
      }
    }),
    onStart: _setDayStart,
    onEnd: _setDayEnd,
    onPanelWatts: (value) => setState(() => _moduleWp = value),
  );

  /// The choices of Histórico, in the words of the website.
  Widget _historyControls(
    List<Map<String, dynamic>> inverters,
    int chosenInverter, {
    String? updated,
  }) => HistoryControls(
    scale: _historyScale,
    date: _date,
    dateMode: _dateMode,
    inverters: [
      for (final inverter in inverters)
        (
          id: int.tryParse('${inverter['id']}') ?? 0,
          name: _inverterLabel(inverter),
        ),
    ],
    inverterId: _wholePlant ? null : chosenInverter,
    updatedText: updated,
    onScale: (value) => setState(() => _historyScale = value),
    onChooseDate: _chooseDate,
    onDateMode: (value) => setState(() => _dateMode = value),
    onInverter: (value) => setState(() {
      _wholePlant = value == null;
      if (value != null) {
        _inverterId = value;
      }
    }),
  );

  /// "127v": the nickname the owner gave, else the registered name.
  static String _inverterLabel(Map<String, dynamic> inverter) {
    final nickname = inverter['nickname']?.toString().trim();
    return nickname != null && nickname.isNotEmpty
        ? nickname
        : inverter['name']?.toString() ?? 'Inversor';
  }

  /// The green of the screen as text: the brand green on the light theme, the
  /// light green of the theme on the dark one (the brand green is too dark
  /// there to read).
  static Color _accent(BuildContext context) {
    final theme = Theme.of(context);
    return theme.brightness == Brightness.dark
        ? theme.colorScheme.primary
        : AppTheme.green;
  }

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
                  _cycleOnTop = false;
                  if (value == 'day') {
                    _dayDate = null;
                    _dayInverterId = null;
                  }
                  if (value == 'battery' && _dateMode == 'day') {
                    _dateMode = 'battery_cycle';
                  }
                  if (value != 'battery') {
                    _dateMode = 'day';
                  }
                  if (value != 'history') {
                    _wholePlant = false;
                  }
                  if (value != 'planning') {
                    _planningWhole = false;
                  }
                  if (value == 'history' && _historyScale != 'date') {
                    _historyScale = 'date';
                  }
                });
              }
            },
            selectedColor: _accent(context).withValues(alpha: 0.16),
            labelStyle: TextStyle(
              color: _reportSection == value ? _accent(context) : null,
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
        .map((hour) => DropdownMenuItem(value: hour, child: Text('${hour}h')))
        .toList(),
    onChanged: (hour) {
      if (hour != null) {
        onChanged(hour);
      }
    },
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
      return HistoryReport(
        report: report,
        inverterName: inverterName,
        selectedDate: _selectedDate,
        dayStartHour: _dayStartHour,
        dayEndHour: _dayEndHour,
        scale: _historyScale,
        dateMode: _dateMode,
      );
    }
    if (_reportSection == 'battery') {
      return BatteryReport(
        report: report,
        inverter: selectedInverter,
        inverterName: inverterName,
        dayStartHour: _dayStartHour,
        dayEndHour: _dayEndHour,
      );
    }

    if (_reportSection == 'planning') {
      return PlanningReport(
        report: report,
        inverterId: _planningWhole ? null : inverterId,
        moduleWp: _moduleWp,
      );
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
    return SimulationReport(
      report: report,
      summary: summary,
      inverterName: inverterName,
      selectedDate: _selectedDate,
      day: dayPeriod,
      night: nightPeriod,
      dayKwp: dayKwp,
      rechargeKwp: rechargeKwp,
      solarScenario: solarScenario,
      hourly: hourly,
      dayStartHour: _dayStartHour,
      dayEndHour: _dayEndHour,
      moduleWp: _moduleWp,
      onModuleWpChanged: (value) => setState(() => _moduleWp = value),
      includeBatteryRecharge: _includeBatteryRecharge,
      onIncludeBatteryRechargeChanged: (value) =>
          setState(() => _includeBatteryRecharge = value),
    );
  }
}
