/// Catalogue of the Growatt MIN inverter readings (Modbus function 04).
///
/// Ported from `public/js/growatt-telemetry.js`: key, label, unit, decimals and
/// the register address (or range) where the inverter reports the value.
library;

import 'package:intl/intl.dart';

import '../../shared/formatters.dart';

class GrowattField {
  const GrowattField(
    this.key,
    this.label,
    this.unit,
    this.decimals,
    this.registers,
  );

  final String key;
  final String label;
  final String unit;
  final int decimals;
  final String registers;

  /// "1.234,5 W" in pt-BR, or "—" when the value is missing.
  String format(Object? value) {
    final number = parseNumber(value);
    if (number == null) {
      return '—';
    }
    final text = NumberFormat.decimalPatternDigits(
      locale: 'pt_BR',
      decimalDigits: decimals,
    ).format(number);
    return '$text $unit';
  }
}

const growattTelemetryFields = <GrowattField>[
  GrowattField('status', 'Código bruto de estado Modbus', 'código', 0, '3000'),
  GrowattField(
    'pv_power_w',
    'Potência FV total · entrada CC',
    'W',
    1,
    '3001–3002',
  ),
  GrowattField('pv1_voltage_v', 'Grupo de placas 1 · tensão', 'V', 1, '3003'),
  GrowattField('pv1_current_a', 'Grupo de placas 1 · corrente', 'A', 1, '3004'),
  GrowattField(
    'pv1_power_w',
    'Grupo de placas 1 · potência CC',
    'W',
    1,
    '3005–3006',
  ),
  GrowattField('pv2_voltage_v', 'Grupo de placas 2 · tensão', 'V', 1, '3007'),
  GrowattField('pv2_current_a', 'Grupo de placas 2 · corrente', 'A', 1, '3008'),
  GrowattField(
    'pv2_power_w',
    'Grupo de placas 2 · potência CC',
    'W',
    1,
    '3009–3010',
  ),
  GrowattField('pv3_voltage_v', 'Grupo de placas 3 · tensão', 'V', 1, '3011'),
  GrowattField('pv3_current_a', 'Grupo de placas 3 · corrente', 'A', 1, '3012'),
  GrowattField(
    'pv3_power_w',
    'Grupo de placas 3 · potência CC',
    'W',
    1,
    '3013–3014',
  ),
  GrowattField(
    'pv4_voltage_raw',
    'Grupo de placas 4 · tensão (código bruto; escala ausente no mapa)',
    'código',
    0,
    '3015',
  ),
  GrowattField(
    'pv4_current_raw',
    'Grupo de placas 4 · corrente (código bruto; escala ausente no mapa)',
    'código',
    0,
    '3016',
  ),
  GrowattField(
    'pv4_power_raw',
    'Grupo de placas 4 · potência (código bruto; escala ausente no mapa)',
    'código',
    0,
    '3017–3018',
  ),
  GrowattField(
    'system_output_power_w',
    'Potência de saída do sistema',
    'W',
    1,
    '3019–3020',
  ),
  GrowattField(
    'reactive_power_var',
    'Potência reativa informada',
    'var',
    1,
    '3021–3022',
  ),
  GrowattField(
    'ac_power_w',
    'Potência ativa de saída · CA',
    'W',
    1,
    '3023–3024',
  ),
  GrowattField('grid_frequency_hz', 'Frequência da rede', 'Hz', 2, '3025'),
  GrowattField('grid_voltage_v', 'Tensão da rede · fase 1', 'V', 1, '3026'),
  GrowattField('grid_current_a', 'Corrente da rede · fase 1', 'A', 1, '3027'),
  GrowattField(
    'ac_apparent_power_va',
    'Potência aparente · fase 1',
    'VA',
    1,
    '3028–3029',
  ),
  GrowattField(
    'grid_voltage_phase_2_v',
    'Tensão da rede · fase 2',
    'V',
    1,
    '3030',
  ),
  GrowattField(
    'grid_current_phase_2_a',
    'Corrente da rede · fase 2',
    'A',
    1,
    '3031',
  ),
  GrowattField(
    'ac_apparent_power_phase_2_va',
    'Potência aparente · fase 2',
    'VA',
    1,
    '3032–3033',
  ),
  GrowattField(
    'grid_voltage_phase_3_v',
    'Tensão da rede · fase 3',
    'V',
    1,
    '3034',
  ),
  GrowattField(
    'grid_current_phase_3_a',
    'Corrente da rede · fase 3',
    'A',
    1,
    '3035',
  ),
  GrowattField(
    'ac_apparent_power_phase_3_va',
    'Potência aparente · fase 3',
    'VA',
    1,
    '3036–3037',
  ),
  GrowattField('grid_voltage_rs_v', 'Tensão de linha R–S', 'V', 1, '3038'),
  GrowattField('grid_voltage_st_v', 'Tensão de linha S–T', 'V', 1, '3039'),
  GrowattField('grid_voltage_tr_v', 'Tensão de linha T–R', 'V', 1, '3040'),
  GrowattField(
    'power_to_user_w',
    'Potência “para usuário” reportada pelo inversor',
    'W',
    1,
    '3041–3042',
  ),
  GrowattField(
    'power_to_grid_w',
    'Potência “para rede” reportada pelo inversor',
    'W',
    1,
    '3043–3044',
  ),
  GrowattField(
    'load_power_w',
    'Potência de carga reportada pelo inversor',
    'W',
    1,
    '3045–3046',
  ),
  GrowattField(
    'work_time_seconds',
    'Tempo total de operação',
    's',
    1,
    '3047–3048',
  ),
  GrowattField(
    'energy_today_kwh',
    'Energia CA gerada hoje',
    'kWh',
    1,
    '3049–3050',
  ),
  GrowattField(
    'energy_total_kwh',
    'Energia CA gerada acumulada',
    'kWh',
    1,
    '3051–3052',
  ),
  GrowattField(
    'pv_energy_total_kwh',
    'Energia FV acumulada',
    'kWh',
    1,
    '3053–3054',
  ),
  GrowattField(
    'pv1_energy_today_kwh',
    'Grupo de placas 1 · energia hoje',
    'kWh',
    1,
    '3055–3056',
  ),
  GrowattField(
    'pv1_energy_total_kwh',
    'Grupo de placas 1 · energia acumulada',
    'kWh',
    1,
    '3057–3058',
  ),
  GrowattField(
    'pv2_energy_today_kwh',
    'Grupo de placas 2 · energia hoje',
    'kWh',
    1,
    '3059–3060',
  ),
  GrowattField(
    'pv2_energy_total_kwh',
    'Grupo de placas 2 · energia acumulada',
    'kWh',
    1,
    '3061–3062',
  ),
  GrowattField(
    'pv3_energy_today_kwh',
    'Grupo de placas 3 · energia hoje',
    'kWh',
    1,
    '3063–3064',
  ),
  GrowattField(
    'pv3_energy_total_kwh',
    'Grupo de placas 3 · energia acumulada',
    'kWh',
    1,
    '3065–3066',
  ),
  GrowattField(
    'energy_to_user_today_kwh',
    'Energia “para usuário” hoje (medição do inversor)',
    'kWh',
    1,
    '3067–3068',
  ),
  GrowattField(
    'energy_to_user_total_kwh',
    'Energia “para usuário” acumulada (medição do inversor)',
    'kWh',
    1,
    '3069–3070',
  ),
  GrowattField(
    'energy_to_grid_today_kwh',
    'Energia “para rede” hoje (medição do inversor)',
    'kWh',
    1,
    '3071–3072',
  ),
  GrowattField(
    'energy_to_grid_total_kwh',
    'Energia “para rede” acumulada (medição do inversor)',
    'kWh',
    1,
    '3073–3074',
  ),
  GrowattField(
    'load_energy_today_kwh',
    'Energia de carga hoje (medição do inversor)',
    'kWh',
    1,
    '3075–3076',
  ),
  GrowattField(
    'load_energy_total_kwh',
    'Energia de carga acumulada (medição do inversor)',
    'kWh',
    1,
    '3077–3078',
  ),
  GrowattField(
    'pv4_energy_today_kwh',
    'Grupo de placas 4 · energia hoje',
    'kWh',
    1,
    '3079–3080',
  ),
  GrowattField(
    'pv4_energy_total_kwh',
    'Grupo de placas 4 · energia acumulada',
    'kWh',
    1,
    '3081–3082',
  ),
  GrowattField(
    'pv_energy_today_kwh',
    'Energia FV gerada hoje',
    'kWh',
    1,
    '3083–3084',
  ),
  GrowattField(
    'derating_mode_code',
    'Código bruto de limitação de potência',
    'código',
    0,
    '3085',
  ),
  GrowattField(
    'pv_iso_resistance_kohm',
    'Resistência de isolamento FV',
    'kΩ',
    0,
    '3087',
  ),
  GrowattField('dci_r_ma', 'Corrente de injeção CC · R', 'mA', 1, '3088'),
  GrowattField('dci_s_ma', 'Corrente de injeção CC · S', 'mA', 1, '3089'),
  GrowattField('dci_t_ma', 'Corrente de injeção CC · T', 'mA', 1, '3090'),
  GrowattField('gfci_ma', 'Corrente GFCI', 'mA', 0, '3091'),
  GrowattField('dc_bus_voltage_v', 'Tensão do barramento CC', 'V', 1, '3092'),
  GrowattField(
    'inverter_temperature_c',
    'Temperatura do inversor',
    '°C',
    1,
    '3093',
  ),
  GrowattField('ipm_temperature_c', 'Temperatura interna IPM', '°C', 1, '3094'),
  GrowattField('boost_temperature_c', 'Temperatura do boost', '°C', 1, '3095'),
  GrowattField(
    'communication_board_temperature_c',
    'Temperatura da placa de comunicação',
    '°C',
    1,
    '3097',
  ),
  GrowattField('p_bus_voltage_v', 'Tensão do barramento P', 'V', 1, '3098'),
  GrowattField('n_bus_voltage_v', 'Tensão do barramento N', 'V', 1, '3099'),
  GrowattField(
    'power_factor_raw',
    'Fator de potência (código bruto; escala não definida no mapa)',
    'código',
    0,
    '3100',
  ),
  GrowattField(
    'output_power_percent',
    'Potência de saída indicada',
    '%',
    0,
    '3101',
  ),
  GrowattField(
    'output_max_power_w',
    'Limite máximo de potência de saída',
    'W',
    1,
    '3102–3103',
  ),
  GrowattField(
    'standby_flag_raw',
    'Flags brutas de espera',
    'código',
    0,
    '3104',
  ),
  GrowattField(
    'fault_maincode_raw',
    'Código principal bruto de falha',
    'código',
    0,
    '3105',
  ),
  GrowattField(
    'warning_maincode_raw',
    'Código principal bruto de aviso',
    'código',
    0,
    '3106',
  ),
  GrowattField(
    'fault_subcode_raw',
    'Subcódigo bruto de falha',
    'código',
    0,
    '3107',
  ),
  GrowattField(
    'warning_subcode_raw',
    'Subcódigo bruto de aviso',
    'código',
    0,
    '3108',
  ),
  GrowattField(
    'afci_present_fft_raw',
    'AFCI · valor FFT bruto',
    'código',
    0,
    '3111',
  ),
  GrowattField('afci_status_raw', 'AFCI · estado bruto', 'código', 0, '3112'),
  GrowattField(
    'afci_strength_raw',
    'AFCI · intensidade bruta',
    'código',
    0,
    '3113',
  ),
  GrowattField(
    'afci_self_check_raw',
    'AFCI · autoverificação bruta',
    'código',
    0,
    '3114',
  ),
  GrowattField(
    'self_use_power_w',
    'Potência de autoconsumo reportada pelo inversor',
    'W',
    1,
    '3121–3122',
  ),
  GrowattField(
    'system_energy_today_kwh',
    'Energia do sistema hoje',
    'kWh',
    1,
    '3123–3124',
  ),
  GrowattField(
    'system_energy_total_kwh',
    'Energia total do sistema',
    'kWh',
    1,
    '3137–3138',
  ),
  GrowattField(
    'self_energy_today_kwh',
    'Energia de autoconsumo hoje (medição do inversor)',
    'kWh',
    1,
    '3139–3140',
  ),
  GrowattField(
    'self_energy_total_kwh',
    'Energia de autoconsumo acumulada (medição do inversor)',
    'kWh',
    1,
    '3141–3142',
  ),
];

final Map<String, GrowattField> growattFieldsByKey = {
  for (final field in growattTelemetryFields) field.key: field,
};
