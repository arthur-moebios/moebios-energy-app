import '../../../shared/formatters.dart';
import '../common/average_period.dart';
import '../planning/planning_models.dart';
import 'simulation_calc.dart';

/// What the Simulações tab shows: the accounts of `simulation_calc.dart` over
/// the answer of `/reports/energy` (the last 7 days of the chosen inverter, or
/// of the plant) and what was chosen on the screen.

/// What was chosen on the screen.
class SimulationInputs {
  const SimulationInputs({
    required this.inverterId,
    required this.countRaw,
    required this.panelWatts,
    required this.simRecharge,
    required this.planRecharge,
    required this.hoursRaw,
    this.periodDays = defaultAveragePeriod,
  });

  /// The "Período da média" asked for (what the answer says it was asked for
  /// wins, see [SimulationModel.periodDays]).
  final int periodDays;

  /// Null for the whole plant.
  final int? inverterId;

  /// "Quantas placas ao todo": the typed text, "" for the recommended number.
  final String countRaw;

  /// "Potência de cada placa", in watts.
  final int panelWatts;

  /// "Contar a recarga da bateria" of "E se eu mudar as placas?".
  final bool simRecharge;

  /// "Contar a recarga da bateria" of "Quantas placas dariam conta?".
  final bool planRecharge;

  /// "Horas que a bateria deve aguentar": the typed text.
  final String hoursRaw;

  /// `Math.max(1, Math.min(48, Number(hours) || 16))`.
  double get targetHours {
    final typed = jsNumber(hoursRaw);
    final value = typed.isNaN || typed == 0 ? 16.0 : typed;
    return value < 1 ? 1 : (value > 48 ? 48 : value);
  }
}

class SimulationModel {
  SimulationModel._({
    required this.inputs,
    required this.plant,
    required this.sol,
    required this.need,
    required this.plantSim,
    required this.periodDays,
    required this.sunStart,
    required this.sunEnd,
    required this.restStart,
    required this.restEnd,
    required this.hasInverters,
  });

  /// Null while the answer has no planning summary.
  static SimulationModel? fromReport(
    Map<String, dynamic> report,
    SimulationInputs inputs,
  ) {
    final summary = asJsonMap(report['planning_summary']);
    if (summary.isEmpty) {
      return null;
    }
    final inverters = asJsonMaps(summary['inverters']);
    final plant = inputs.inverterId == null;
    // The inverters of the plant, with the bank the server validated.
    final banks = <String, SimBank>{
      for (final item in inverters)
        '${item['inverter_id']}':
            item['battery'] is Map && asJsonMap(item['battery']).isNotEmpty
            ? SimBank.fromPlanning(asJsonMap(item['battery']))
            : const SimBank(registered: false, nominalKwh: double.nan),
    };
    final sol = calcSolar(
      report,
      asJsonMaps(report['inverters']),
      SolarInputs(
        selected: plant ? '' : '${inputs.inverterId}',
        countRaw: inputs.countRaw,
        watts: '${inputs.panelWatts}',
        recharge: inputs.simRecharge,
      ),
      bankOf: (inverter) => banks['${inverter['id']}'],
    );
    InverterSim? need;
    PlantSim? plantSim;
    if (plant) {
      plantSim = calcPlant(
        summary,
        moduleWp: inputs.panelWatts.toDouble(),
        includeRecharge: inputs.planRecharge,
      );
    } else {
      final chosen = inverters
          .where((item) => '${item['inverter_id']}' == '${inputs.inverterId}')
          .firstOrNull;
      if (chosen != null) {
        need = calcInverter(
          chosen,
          moduleWp: inputs.panelWatts.toDouble(),
          targetHours: inputs.targetHours,
          includeRecharge: inputs.planRecharge,
        );
      }
    }
    final dayWindow = asJsonMap(summary['day_window']);
    final restWindow = asJsonMap(summary['night_window']);
    int hour(Map<String, dynamic> window, String key, int fallback) =>
        parseNumber(window[key])?.round() ?? fallback;
    return SimulationModel._(
      inputs: inputs,
      plant: plant,
      sol: sol,
      need: need,
      plantSim: plantSim,
      periodDays:
          parseNumber(summary['days_requested'])?.round() ??
          parseNumber(
            asJsonMap(report['solar_simulation_basis'])['days_requested'],
          )?.round() ??
          inputs.periodDays,
      sunStart: hour(dayWindow, 'start_hour', 10),
      sunEnd: hour(dayWindow, 'end_hour', 16),
      restStart: hour(restWindow, 'start_hour', 16),
      restEnd: hour(restWindow, 'end_hour', 10),
      hasInverters: inverters.isNotEmpty,
    );
  }

  final SimulationInputs inputs;
  final bool plant;

  /// "E se eu mudar as placas?".
  final SolarSim sol;

  /// "Quantas placas dariam conta?" and "A bateria aguenta?" of one inverter.
  final InverterSim? need;

  /// The same for the whole plant.
  final PlantSim? plantSim;

  /// The days the averages are made from: what the answer says it was asked
  /// for, else what the screen asked.
  final int periodDays;

  /// "dos últimos 30 dias", "dos últimos 6 meses".
  String get periodText => averagePeriodPhrase(periodDays);
  final int sunStart;
  final int sunEnd;
  final int restStart;
  final int restEnd;
  final bool hasInverters;

  /// "10h às 16h" (said "das 10h às 16h").
  String get sunText => '${hourText(sunStart)} às ${hourText(sunEnd)}';

  /// "16h às 10h" (said "das 16h às 10h da manhã seguinte").
  String get restText => '${hourText(restStart)} às ${hourText(restEnd)}';

  /// The panels of the simulation, or the recommended number when the text is
  /// empty: what the "−" and "+" start from.
  int get stepBase {
    final typed = jsNumber(inputs.countRaw);
    if (inputs.countRaw.trim().isNotEmpty && typed.isFinite) {
      return typed.round();
    }
    return sol.state == SolarState.ok ? sol.panelCount : 1;
  }
}

/// `unit(n, one, many)`.
String unit(Object? n, String one, String many) =>
    jsNumber(n) == 1 ? one : many;
