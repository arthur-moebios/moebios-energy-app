import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/network/report_query.dart';
import '../../core/providers.dart';
import '../../core/theme/app_theme.dart';
import '../../shared/app_widgets.dart';
import '../../shared/formatters.dart';
import '../generation/generation_freshness.dart';
import 'day/day_timeline_view.dart';
import 'battery/battery_report.dart';
import 'common/average_period.dart';
import 'common/average_period_view.dart';
import 'battery/battery_view.dart';
import 'growatt/generation_day_view.dart';
import 'growatt/growatt_report_models.dart';
import 'growatt/growatt_report_section.dart';
import 'history/history_controls.dart';
import 'history/history_models.dart';
import 'history/history_report.dart';
import 'modes/modes_section.dart';
import 'outlook/solar_outlook_view.dart';
import 'planning/planning_controls.dart';
import 'planning/planning_models.dart';
import 'planning/planning_report.dart';
import 'simulations/simulation_controls.dart';
import 'simulations/simulation_models.dart';
import 'simulations/simulation_report.dart';
import 'simulations/whatif_card.dart';
import 'simulations/whatif_controller.dart';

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
  String _dateMode = 'day';
  // Meu dia is the first view and the one Relatórios opens on.
  String _reportSection = 'day';
  String _historyScale = 'date';

  /// Histórico opens on one inverter; "Planta inteira" is an option, not the
  /// default.
  bool _wholePlant = false;

  /// The same for Planejamento: one inverter first, the whole plant on ask.
  bool _planningWhole = false;

  /// And Simulações: one inverter first, the whole plant on ask.
  bool _simulationWhole = false;

  /// What was typed in Simulações: how many panels in all ("" is the
  /// recommended number) and the hours the battery has to last; and the switch
  /// of "E se eu mudar as placas?" (the one of "Quantas placas dariam conta?"
  /// is [_includeBatteryRecharge]).
  String _simCountRaw = '';
  String _simHoursRaw = '16';
  bool _simRecharge = false;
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
          return _generationOnlyReports(context, plantId, dashboardData);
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
        final isSimulation = _reportSection == 'simulation';
        final isModes = _reportSection == 'modes';
        if (isSimulation) {
          // "Simular um dia" keeps what was chosen while Simulações recalculates
          // its averages (the card is replaced by the "Calculando" box then).
          ref.listen(whatIfProvider(plantId), (previous, next) {});
        }
        // The period of the averages (Simulações, Planejamento, Modos): one
        // choice for the three, kept on the device. They wait for it to be
        // read so a 7 day request does not go out before the 6 months chosen.
        final periodChoice = ref.watch(averagePeriodProvider);
        final period = periodChoice.value ?? defaultAveragePeriod;
        if ((isPlanning || isSimulation || isModes) && !periodChoice.hasValue) {
          return const LoadingPanel();
        }
        final request = ReportQuery(
          plantId: plantId,
          // The planning summary covers every inverter of the plant whatever
          // the one asked for, so Planejamento asks for none and picking an
          // inverter there does not ask the server again.
          inverterId: isHistory
              ? (_wholePlant ? null : chosenInverter)
              : isPlanning
              ? null
              : isSimulation
              ? (_simulationWhole ? null : chosenInverter)
              : chosenInverter,
          date: _selectedDate,
          dateMode: _dateMode,
          dayStartHour: _dayStartHour,
          dayEndHour: _dayEndHour,
          // Simulações works from the period of the average (the averages of
          // the sun hours and of the rest of the day, and the sun of the
          // month).
          scale: isHistory
              ? _historyScale
              : isSimulation
              ? 'day'
              : 'date',
          days: isSimulation
              ? period
              : switch (_historyScale) {
                  'hour' || 'date' => 1,
                  'month' || 'year' => 365,
                  _ => 7,
                },
          summaryDays: isPlanning || isSimulation
              ? period
              : defaultAveragePeriod,
        );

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
                  : isSimulation
                  ? 'E se eu mudar o sistema?'
                  : 'Os modos do inversor.',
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
                  : isSimulation
                  ? 'Escolha o inversor, mexa nos números e veja o que muda logo abaixo. Nada aqui altera o seu cadastro.'
                  : 'Como a casa seria atendida em cada modo de operação, em gráficos.',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 18),
            _reportSections(context),
            const SizedBox(height: 12),
            if (isBattery && !_cycleOnTop)
              ..._batteryCharts(plantId, chosenInverter, after: false),
            if (!ownsScreen && !isModes) ...[
              if (isBattery) ...[SectionHeading('Período escolhido')],
              if (isHistory)
                _historyControls(
                  inverters,
                  chosenInverter,
                  updated: updatedText(
                    ref.watch(energyReportProvider(request)).value,
                  ),
                )
              else if (isSimulation)
                _simulationControls(
                  inverters,
                  chosenInverter,
                  period,
                  ref.watch(energyReportProvider(request)).value,
                )
              else if (isPlanning)
                _planningControls(
                  inverters,
                  chosenInverter,
                  period,
                  ref.watch(energyReportProvider(request)).value,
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
                    days: period,
                    inverters: [
                      for (final inverter in inverters)
                        (
                          id: int.tryParse('${inverter['id']}') ?? 0,
                          name: _inverterLabel(inverter),
                        ),
                    ],
                    onInverter: (id) => setState(() => _inverterId = id),
                    onPeriod: _choosePeriod,
                  ),
                ),
              )
            else
              ref
                  .watch(energyReportProvider(request))
                  .when(
                    // Simulações and Planejamento say which average is being
                    // worked out; the controls above stay where they are.
                    loading: () => isPlanning || isSimulation
                        ? AverageCalculating(days: period)
                        : const LoadingPanel(),
                    error: (error, stackTrace) => ErrorPanel(
                      error: error,
                      retryLabel: isPlanning || isSimulation
                          ? 'Tentar de novo'
                          : 'Tentar novamente',
                      onRetry: () =>
                          ref.invalidate(energyReportProvider(request)),
                    ),
                    data: (report) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _report(
                          context,
                          plantId,
                          report,
                          inverters,
                          chosenInverter,
                        ),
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
  /// screen is the day of sun of the inverter, with the technical numbers
  /// closed under "Para o instalador".
  Widget _generationOnlyReports(
    BuildContext context,
    int plantId,
    Map<String, dynamic> dashboard,
  ) {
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
            'Geração solar.',
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          const SizedBox(height: 6),
          Text(
            'Veja quanto as placas geraram, por dia e hora a hora. Este '
            'inversor só gera energia e entrega para a rede; não tem bateria.',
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
              // The state of each inverter comes from the overview: the same
              // words and the same numbers as the home screen.
              final freshness = <int, GenerationFreshness>{
                for (final device in asJsonMaps(
                  dashboard['generation_devices'],
                ))
                  if (int.tryParse('${device['id']}') != null)
                    int.parse('${device['id']}'): GenerationFreshness.of(
                      device,
                    ),
              };
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  GenerationDayView(devices: devices, freshness: freshness),
                  _InstallerFold(
                    child: GrowattReportSection(
                      devices: devices,
                      scopes: {
                        for (final entry in freshness.entries)
                          if (entry.value.valuesLabel != null)
                            entry.key: entry.value.valuesLabel!,
                      },
                    ),
                  ),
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
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _chooseDate,
            icon: const Icon(Icons.calendar_month_outlined),
            label: Text(DateFormat('EEEE, d MMMM yyyy', 'pt_BR').format(_date)),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(50),
              alignment: Alignment.centerLeft,
            ),
          ),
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
        ],
      ),
    ),
  );

  /// "Período da média": one choice for Simulações, Planejamento and Modos,
  /// kept on the device.
  void _choosePeriod(int days) =>
      ref.read(averagePeriodProvider.notifier).choose(days);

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

  /// The choices of Simulações, in the words of the website.
  SimulationInputs _simulationInputs(int chosenInverter) => SimulationInputs(
    inverterId: _simulationWhole ? null : chosenInverter,
    countRaw: _simCountRaw,
    panelWatts: _moduleWp,
    simRecharge: _simRecharge,
    planRecharge: _includeBatteryRecharge,
    hoursRaw: _simHoursRaw,
    periodDays: ref.read(averagePeriodProvider).value ?? defaultAveragePeriod,
  );

  Widget _simulationControls(
    List<Map<String, dynamic>> inverters,
    int chosenInverter,
    int period,
    Map<String, dynamic>? answer,
  ) => SimulationControls(
    windowsText: planningWindowsOf(answer),
    period: period,
    onPeriod: _choosePeriod,
    notices: averageHistoryNotices(
      answer,
      inverterId: _simulationWhole ? null : chosenInverter,
    ),
    model: answer == null
        ? null
        : SimulationModel.fromReport(answer, _simulationInputs(chosenInverter)),
    inverters: [
      for (final inverter in inverters)
        (
          id: int.tryParse('${inverter['id']}') ?? 0,
          name: _inverterLabel(inverter),
        ),
    ],
    inverterId: _simulationWhole ? null : chosenInverter,
    countRaw: _simCountRaw,
    hoursRaw: _simHoursRaw,
    panelWatts: _moduleWp,
    dayStartHour: _dayStartHour,
    dayEndHour: _dayEndHour,
    onInverter: (value) => setState(() {
      _simulationWhole = value == null;
      if (value != null) {
        _inverterId = value;
      }
    }),
    onCount: (value) => setState(() => _simCountRaw = value),
    onHours: (value) => setState(() => _simHoursRaw = value),
    onPanelWatts: (value) => setState(() => _moduleWp = value),
    onOpenPlanning: () => setState(() => _openSection('planning')),
  );

  /// The choices of Planejamento, in the words of the website.
  Widget _planningControls(
    List<Map<String, dynamic>> inverters,
    int chosenInverter,
    int period,
    Map<String, dynamic>? answer,
  ) => PlanningControls(
    windowsText: planningWindowsOf(answer),
    notices: averageHistoryNotices(
      answer,
      inverterId: _planningWhole ? null : chosenInverter,
    ),
    days: period,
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
    onDays: _choosePeriod,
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

  /// Opens a tab of Relatórios (call it inside `setState`).
  void _openSection(String value) {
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
    if (value != 'simulation') {
      _simulationWhole = false;
    }
    if (value == 'history' && _historyScale != 'date') {
      _historyScale = 'date';
    }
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
                setState(() => _openSection(value));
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

  Widget _report(
    BuildContext context,
    int plantId,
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

    return SimulationReport(
      report: report,
      inputs: _simulationInputs(inverterId),
      whatIf: WhatIfCard(
        plantId: plantId,
        inverterId: _simulationWhole ? null : inverterId,
      ),
      onSimRecharge: (value) => setState(() => _simRecharge = value),
      onPlanRecharge: (value) =>
          setState(() => _includeBatteryRecharge = value),
      onCount: (value) => setState(() => _simCountRaw = value),
    );
  }
}

/// "Para o instalador": the technical report of the inverter, closed.
class _InstallerFold extends StatelessWidget {
  const _InstallerFold({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Theme(
    data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
    child: ExpansionTile(
      key: const ValueKey('generation-report-installer'),
      tilePadding: EdgeInsets.zero,
      childrenPadding: const EdgeInsets.only(top: 8),
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      title: Text(
        'Para o instalador',
        style: Theme.of(context).textTheme.titleSmall,
      ),
      children: [child],
    ),
  );
}
