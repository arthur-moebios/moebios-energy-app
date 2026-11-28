import 'dart:math' as math;

import '../common/average_period.dart';
import 'mode_models.dart';

/// "Modos" in charts: the questions, the words and the numbers of the website
/// (`public/js/modes-view.js`), worked out from the answer of
/// `/plants/{id}/inverters/{id}/modes`.
///
/// Nothing is calculated that the server did not already send: what this file
/// does is the website's own choosing and wording (which scenarios win, how
/// wide a bar is, which words replace the inverter's codes). The test
/// `modes_vectors_test.dart` runs the website's JavaScript on the same answers
/// and demands the same text and the same figures.

// ------------------------------------------------------------------ numbers

/// The website's `num`: a finite number.
bool mNum(double? value) => value != null && value.isFinite;

/// The website's `fmt` (`toLocaleString('pt-BR')` with a fixed number of
/// decimals): half away from zero on the shortest decimal form of the number,
/// "." between thousands, "," before the decimals, "—" for what is no number.
String mFmt(double? value, [int decimals = 1]) {
  if (value == null || !value.isFinite) {
    return '—';
  }
  final negative = value.isNegative;
  var (whole, fraction) = _digits(value.abs());
  if (fraction.length > decimals) {
    final roundUp = fraction.codeUnitAt(decimals) >= 0x35; // '5'
    fraction = fraction.substring(0, decimals);
    if (roundUp) {
      final scaled = BigInt.parse('$whole$fraction') + BigInt.one;
      var text = scaled.toString().padLeft(whole.length + decimals, '0');
      whole = text.substring(0, text.length - decimals);
      fraction = text.substring(text.length - decimals);
    }
  } else {
    fraction = fraction.padRight(decimals, '0');
  }
  final grouped = StringBuffer();
  for (var i = 0; i < whole.length; i++) {
    if (i > 0 && (whole.length - i) % 3 == 0) {
      grouped.write('.');
    }
    grouped.write(whole[i]);
  }
  return '${negative ? '-' : ''}$grouped${decimals > 0 ? ',$fraction' : ''}';
}

/// The shortest decimal digits of a non-negative number, as JavaScript writes
/// them, split in the whole part and the fraction.
(String, String) _digits(double value) {
  final text = value.toString();
  final e = text.indexOf('e');
  var mantissa = e < 0 ? text : text.substring(0, e);
  var exponent = e < 0 ? 0 : int.parse(text.substring(e + 1));
  final dot = mantissa.indexOf('.');
  var whole = dot < 0 ? mantissa : mantissa.substring(0, dot);
  var fraction = dot < 0 ? '' : mantissa.substring(dot + 1);
  if (fraction == '0') {
    fraction = '';
  }
  if (exponent > 0) {
    fraction = fraction.padRight(exponent, '0');
    whole += fraction.substring(0, exponent);
    fraction = fraction.substring(exponent);
  } else if (exponent < 0) {
    whole = whole.padLeft(-exponent + 1, '0');
    fraction =
        whole.substring(whole.length + exponent) + fraction; // shift right
    whole = whole.substring(0, whole.length + exponent);
    if (whole.isEmpty) {
      whole = '0';
    }
  }
  whole = whole.replaceFirst(RegExp(r'^0+(?=\d)'), '');
  return (whole, fraction);
}

/// The website's `kwh`: the server writes "<0,1" for the tiny quantities.
String mKwh(double? value) =>
    mNum(value) && value! > 0 && value < 0.05 ? '<0,1' : mFmt(value, 1);

String mUnit(num n, String one, String many) => n == 1 ? one : many;

String mHour(int? hour) => '${hour ?? 'NaN'}h';

String mCap(String text) =>
    text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);

// -------------------------------------------------------------------- words

class ModeWords {
  const ModeWords(this.name, this.code, this.explain);

  final String name;
  final String code;
  final String explain;
}

/// The names in words, in the order of use. The code is what the inverter
/// shows on its own screen (the server sends the same in `label`).
const modeWords = <String, ModeWords>{
  'sbu': ModeWords(
    'Sol, depois bateria, depois rede',
    'SBU',
    'Usa primeiro o sol, depois a bateria, e só depois a rede.',
  ),
  'sub': ModeWords(
    'Sol, depois rede; bateria de reserva',
    'SUB',
    'Usa primeiro o sol, depois a rede; a bateria fica guardada para quando faltar energia.',
  ),
  'uti': ModeWords(
    'Rede primeiro',
    'USB',
    'Usa a rede primeiro; o sol serve só para carregar a bateria.',
  ),
};

String baseKey(String? key) => (key ?? '').replaceFirst(RegExp(r'_p$'), '');

/// Technical terms the server still writes in its sentences, in common words.
final _wordsToPlain = <(RegExp, String)>[
  (
    RegExp('das ten${'sões'} configuradas'),
    'dos valores configurados no inversor',
  ),
  (RegExp('ten${'sões'}'), 'valores'),
  (
    RegExp(
      r'ci'
      r'clo\(s\)',
    ),
    'carga(s) completa(s)',
  ),
  (
    RegExp(
      r'\bci'
      r'clos\b',
    ),
    'cargas completas',
  ),
  (
    RegExp(
      r'\bci'
      r'clo\b',
    ),
    'carga completa',
  ),
  (
    RegExp(
      r'\bkW'
      r'p\b',
    ),
    'kW de placas',
  ),
  (
    RegExp(
      r'\bW'
      r'p\b',
    ),
    'W',
  ),
];

final _hourText = RegExp(r'\b(\d{1,2}):00\b');

// --------------------------------------------------------------------- spans

/// A piece of a sentence, in bold or not.
typedef Span = ({String text, bool bold});

Span t(String text) => (text: text, bold: false);
Span b(String text) => (text: text, bold: true);

String spansText(Iterable<Span> spans) => spans.map((s) => s.text).join();

// -------------------------------------------------------------------- the plan

/// One group of scenarios: all of them, or "Hoje, sem placas" and "Com 8
/// placas simuladas".
class ModesGroup {
  const ModesGroup(this.title, this.list);

  final String title;
  final List<ModesScenario> list;
}

/// The website's `model(p)`: the scenarios, how they are named and told apart.
class ModesPlan {
  ModesPlan(this.report, {this.periodFallback = defaultAveragePeriod})
    : scs = report.scenarios,
      byKey = {for (final s in report.scenarios) s.key: s},
      n = report.panels.count,
      panelsOn = report.scenarios.any((s) => s.panels) {
    final labels = <(String, ModesScenario)>[
      for (final s in scs)
        if (s.label.isNotEmpty) (s.label, s),
    ];
    // Longest label first, so "SBU + placas" goes before "SBU" (a stable sort).
    final indexed = [for (var i = 0; i < labels.length; i++) (i, labels[i])]
      ..sort((x, y) {
        final byLength = y.$2.$1.length.compareTo(x.$2.$1.length);
        return byLength != 0 ? byLength : x.$1.compareTo(y.$1);
      });
    _labels = [
      for (final (_, (label, s)) in indexed)
        (RegExp('\\b${RegExp.escape(label)}\\b'), name(s)),
    ];
  }

  final ModesReport report;
  final List<ModesScenario> scs;
  final Map<String, ModesScenario> byKey;

  /// How many panels are simulated.
  final int n;
  final bool panelsOn;

  /// The period chosen on the screen, said when the answer does not say it.
  final int periodFallback;

  late final List<(RegExp, String)> _labels;

  ModesCell? cell(String id, String key) {
    for (final row in report.table) {
      if (row.id == id) {
        return row.cellFor(key);
      }
    }
    return null;
  }

  String name(ModesScenario s) {
    final words = modeWords[baseKey(s.key)];
    final base = words != null
        ? words.name
        : (s.description.isNotEmpty ? s.description : s.label);
    return base +
        (s.panels && n != 0 ? ' com $n ${mUnit(n, 'placa', 'placas')}' : '');
  }

  String code(ModesScenario s) {
    final b = byKey[baseKey(s.key)];
    if (b != null && b.label.isNotEmpty) {
      return b.label;
    }
    return modeWords[baseKey(s.key)]?.code ?? s.label;
  }

  /// A sentence of the server in words: the inverter's codes become names,
  /// 18:00 becomes 18h and the technical terms become common words.
  String plain(String text) {
    var out = text;
    for (final (re, name) in _labels) {
      out = out.replaceAll(re, name);
    }
    for (final (re, word) in _wordsToPlain) {
      out = out.replaceAll(re, word);
    }
    return out.replaceAllMapped(_hourText, (m) => '${m[1]}h');
  }

  List<ModesGroup> groups() {
    final today = scs.where((s) => !s.panels).toList();
    final withPanels = scs.where((s) => s.panels).toList();
    return panelsOn && withPanels.isNotEmpty
        ? [
            ModesGroup('Hoje, sem placas', today),
            ModesGroup(
              'Com $n ${mUnit(n, 'placa simulada', 'placas simuladas')}',
              withPanels,
            ),
          ]
        : [ModesGroup('', scs)];
  }

  /// "no inversor: SBU", said under each name.
  String codeTag(ModesScenario s) => 'no inversor: ${code(s)}';
}

// ---------------------------------------------------------------------- cards

class CardHead {
  const CardHead(this.title, {this.sub, this.estimate = true});

  final String title;
  final String? sub;

  /// The "estimativa" label.
  final bool estimate;

  String get text => '$title${sub ?? ''}${estimate ? 'estimativa' : ''}';
}

/// The big figure of a question and the line that says what it is.
class HeroData {
  const HeroData(this.big, this.caption, {this.unit, this.good = false});

  final String big;

  /// Said small after the figure ("kWh por dia").
  final String? unit;
  final List<Span> caption;

  /// The green box (the best answer) instead of the grey one.
  final bool good;

  String get text => '$big${unit ?? ''}${spansText(caption)}';
}

/// "Em que modo está agora?"
class NowCardData {
  const NowCardData({
    this.stateTitle,
    this.stateText,
    this.name,
    this.code,
    this.explain,
    this.chargeLine,
  });

  static const head = CardHead('Em que modo está agora?', estimate: false);

  /// When the mode could not be read: the title and the sentence.
  final String? stateTitle;
  final String? stateText;
  final String? name;
  final String? code;
  final String? explain;
  final String? chargeLine;

  bool get available => stateTitle == null;

  String get text => stateTitle != null
      ? '${head.text}$stateTitle${stateText ?? ''}'
      : '${head.text}$name$code${explain ?? ''}${chargeLine ?? ''}';
}

/// One column of "De onde viria a energia da casa em cada modo?".
class SourceColumn {
  const SourceColumn({
    required this.name,
    required this.code,
    required this.current,
    required this.flag,
    required this.shares,
    required this.amounts,
  });

  final String name;
  final String code;
  final bool current;

  /// "agora" is said over the column of the current mode, and left empty over
  /// the others of the same group so the columns stay level.
  final bool flag;

  /// Sun, battery and grid, in percent of what the house uses.
  final List<double> shares;

  /// The same three in kWh, as the server wrote them.
  final List<String> amounts;

  static const labels = ['Sol', 'Bateria', 'Rede'];

  String get text {
    final nums = [for (var i = 0; i < 3; i++) '${labels[i]}${amounts[i]}']
        .join();
    return '${flag ? 'agora' : ''}$name$code$nums';
  }
}

class SourcesGroup {
  const SourcesGroup(this.title, this.columns);

  final String title;
  final List<SourceColumn> columns;
}

class SourcesCardData {
  const SourcesCardData({required this.hero, required this.groups});

  static const head = CardHead(
    'De onde viria a energia da casa em cada modo?',
    sub: 'Em um dia típico, em kWh por dia',
  );

  final HeroData hero;
  final List<SourcesGroup> groups;

  String get text =>
      '${head.text}${hero.text}SolBateriaRede${[for (final g in groups) '${g.title}${g.columns.map((c) => c.text).join()}'].join()}';
}

/// One mode as a bar with its figure.
class ModeRow {
  const ModeRow({
    required this.name,
    required this.code,
    required this.current,
    required this.badge,
    required this.best,
    required this.value,
    required this.bars,
  });

  final String name;
  final String code;
  final bool current;

  /// "menos rede" / "mais reserva", on the ones that win.
  final String? badge;
  final bool best;
  final String value;

  /// The bars, in percent of the track: for the grid the part for the house
  /// and the part that recharges the battery; for the reserve one bar.
  final List<double> bars;

  String get text => '$name$code${current ? 'agora' : ''}${badge ?? ''}$value';
}

class RowGroup {
  const RowGroup(this.title, this.rows);

  final String title;
  final List<ModeRow> rows;
}

/// "Quanto cada modo puxa da rede por dia?"
class GridCardData {
  const GridCardData({
    required this.hero,
    required this.baseLine,
    required this.recharge,
    required this.groups,
    required this.cloudNote,
  });

  static const head = CardHead(
    'Quanto cada modo puxa da rede por dia?',
    sub: 'Contando também a rede que recarrega a bateria',
  );

  final HeroData hero;
  final List<Span>? baseLine;

  /// The legend of the two greens (some mode recharges the battery from the
  /// grid).
  final bool recharge;
  final List<RowGroup> groups;
  final String? cloudNote;

  String get text =>
      '${head.text}${hero.text}${spansText(baseLine ?? const [])}${recharge ? 'Para a casaPara recarregar a bateria' : ''}${[for (final g in groups) '${g.title}${g.rows.map((r) => r.text).join()}'].join()}${cloudNote ?? ''}';
}

/// "Se a rede cair, quanto tempo a bateria segura?"
class OutageCardData {
  const OutageCardData({
    required this.hero,
    required this.sectionTitle,
    required this.groups,
    required this.sentence,
  });

  static const head = CardHead(
    'Se a rede cair, quanto tempo a bateria segura?',
    sub: 'Horas até a bateria chegar perto do mínimo',
  );

  final HeroData? hero;
  final String? sectionTitle;
  final List<RowGroup> groups;
  final List<Span>? sentence;

  String get text =>
      '${head.text}${hero?.text ?? ''}${sectionTitle ?? ''}${[for (final g in groups) '${g.title}${g.rows.map((r) => r.text).join()}'].join()}${spansText(sentence ?? const [])}';
}

/// Two lines over 3 days: the data and the axis of one of the two charts.
class LineChartData {
  const LineChartData({
    required this.title,
    required this.max,
    required this.ticks,
    required this.days,
    required this.lines,
    required this.summary,
  });

  /// "Carga da bateria" / "Rede por hora", for whoever cannot see the chart.
  final String title;

  /// The top of the axis.
  final double max;

  /// What is written on the axis, from the bottom up.
  final List<String> ticks;
  final int days;
  final List<ChartLine> lines;
  final String summary;

  int get count => lines.first.values.length;

  String get text =>
      '${ticks.join()}${[for (var d = 1; d <= days; d++) 'Dia $d'].join()}';
}

class ChartLine {
  const ChartLine({
    required this.key,
    required this.values,
    required this.dashed,
  });

  /// The scenario this line is of.
  final String key;
  final List<double> values;

  /// With the simulated panels.
  final bool dashed;

  /// The height of each point, 0 (bottom) to 1 (top of the axis).
  List<double> fractions(double max) => [
    for (final v in values) (v.clamp(0, max) / max).toDouble(),
  ];
}

class PickOption {
  const PickOption(this.key, this.text, this.selected);

  final String key;
  final String text;
  final bool selected;
}

class PickGroup {
  const PickGroup(this.label, this.options);

  final String label;
  final List<PickOption> options;
}

class LegendLine {
  const LegendLine({
    required this.key,
    required this.spans,
    required this.dashed,
  });

  final String key;
  final List<Span> spans;
  final bool dashed;
}

/// "Como a bateria fica ao longo de 3 dias de rotina?"
class CurveCardData {
  const CurveCardData({
    required this.a,
    required this.b,
    required this.hero,
    required this.pickA,
    required this.pickB,
    required this.legend,
    required this.charge,
    required this.grid,
  });

  static const head = CardHead(
    'Como a bateria fica ao longo de 3 dias de rotina?',
    sub: 'Carga da bateria a cada hora, em %',
  );
  static const gridTitle = 'E a rede, a que horas entra?';
  static const gridSub =
      'Rede em kWh por hora. Conta também a rede que recarrega a bateria.';

  final ModesScenario a;
  final ModesScenario b;
  final HeroData? hero;
  final List<PickGroup> pickA;
  final List<PickGroup> pickB;
  final List<LegendLine> legend;

  /// Null when there are not two hours to draw.
  final LineChartData? charge;
  final LineChartData? grid;

  String get text {
    String pick(String label, List<PickGroup> groups) =>
        '$label${[for (final g in groups) g.options.map((o) => o.text).join()].join()}';
    return '${head.text}${hero?.text ?? ''}${pick('Comparar', pickA)}${pick('com', pickB)}${[for (final l in legend) spansText(l.spans)].join()}${charge?.text ?? ''}${grid == null ? '' : '$gridTitle$gridSub${grid!.text}'}';
  }
}

// ----------------------------------------------------------------- the table

class TableColumn {
  const TableColumn({
    required this.name,
    required this.code,
    required this.current,
    required this.key,
  });

  final String key;
  final String name;
  final String code;
  final bool current;
}

class TableCell {
  const TableCell({this.text, this.sub, this.best = false});

  /// Null where the row does not apply to the scenario ("—").
  final String? text;
  final String? sub;
  final bool best;
}

class TableRowData {
  const TableRowData({required this.label, required this.cells, this.section});

  /// Said above the row when it opens a new section.
  final String? section;
  final String label;
  final List<TableCell> cells;
}

class NoteData {
  const NoteData(this.name, this.code, this.body);

  final String name;
  final String code;
  final String body;
}

class OriginItem {
  const OriginItem(this.title, this.body);

  final String title;
  final String body;
}

/// "De onde vêm esses números": the full comparison, what each mode does and
/// where the data come from.
class FoldData {
  const FoldData({
    required this.columns,
    required this.rows,
    required this.notes,
    required this.tip,
    required this.origin,
  });

  static const title = 'De onde vêm esses números';
  static const subtitle = 'Ver a comparação completa';
  static const tableTitle = 'Comparação completa';
  static const firstColumn = 'Em um dia típico';
  static const notesTitle = 'O que cada modo faz';
  static const tipTitle = 'Dica';
  static const originTitle = 'De onde vêm os dados';
  static const closing =
      'É uma estimativa feita com o dia médio medido: não prevê clima nem mudanças de consumo. Nos modos que usam a bateria antes da rede, quem decide a hora de trocar é o próprio inversor, por limites configurados nele que não são em porcentagem; por isso as porcentagens daqui são aproximadas. Esta tela só simula: nada é alterado no inversor.';

  final List<TableColumn> columns;
  final List<TableRowData> rows;
  final List<NoteData> notes;
  final String? tip;
  final List<OriginItem> origin;

  String get tableText {
    final heads = [
      for (final c in columns) '${c.name}${c.code}${c.current ? 'agora' : ''}',
    ].join();
    final body = [
      for (final row in rows)
        '${row.section ?? ''}${row.label}${[for (final c in row.cells) c.text == null ? '—' : '${c.text}${c.sub ?? ''}'].join()}',
    ].join();
    return '$firstColumn$heads$body';
  }

  String get text =>
      '$title$subtitle$tableTitle$tableText$notesTitle${[for (final n in notes) '${n.name}${n.code}${n.body}'].join()}${tip == null ? '' : '$tipTitle$tip'}$originTitle${[for (final o in origin) '${o.title}${o.body}'].join()}$closing';
}

// -------------------------------------------------------------------- builders

const _rowLabels = {
  'grid_total': 'Rede por dia (total)',
  'grid_to_load': 'Rede para a casa',
  'grid_to_battery': 'Rede para recarregar a bateria',
  'grid_hours': 'Horas por dia na rede',
  'battery_energy': 'Energia que a bateria entrega por dia',
  'min_soc': 'Menor carga da bateria no dia',
  'cycles': 'Uso da bateria por dia (1,00 = uma carga completa)',
  'solar_recharge': 'Recarga vinda do sol',
  'solar_used': 'Sol aproveitado',
  'solar_wasted': 'Sol desperdiçado',
  'life_noticeable':
      'Anos até a primeira perda perceptível (cerca de 90% da capacidade)',
  'life_end': 'Anos até 80% da capacidade',
};

const _sectionLabels = {
  'Rede': 'Rede',
  'Bateria': 'Bateria',
  'Se faltar energia': 'Se a rede cair',
  'Sol': 'Sol',
  'Vida útil': 'Vida da bateria (estimativa)',
};

double _zero(double? value) => value != null && value.isFinite ? value : 0.0;

extension ModesCards on ModesPlan {
  NowCardData now() {
    final cur = report.current;
    if (!cur.available) {
      return NowCardData(
        stateTitle: cur.title.isEmpty
            ? 'Não foi possível ler o modo atual do inversor agora.'
            : cur.title,
        stateText: plain(cur.detail),
      );
    }
    final s = byKey[cur.modeKey];
    final mode = modeWords[cur.modeKey];
    final charge = report.provenance.chargingDescription;
    return NowCardData(
      name: s != null ? name(s) : (mode?.name ?? cur.modeLabel ?? ''),
      code:
          'no inversor: ${(cur.modeLabel?.isNotEmpty ?? false) ? cur.modeLabel : (mode?.code ?? '')}',
      explain: mode?.explain,
      chargeLine: (charge?.isNotEmpty ?? false)
          ? 'Carregamento da bateria: ${plain(charge!)}.'
          : null,
    );
  }

  SourcesCardData? sources() {
    final first = scs.where((s) => mNum(s.balance.load)).firstOrNull;
    if (first == null) {
      return null;
    }
    SourceColumn column(ModesScenario s, bool flag) {
      final bal = s.balance;
      final load = math.max(_zero(bal.load), 0.001);
      final parts = [bal.solarToLoad, bal.batteryToLoad, bal.gridToLoad];
      return SourceColumn(
        name: name(s),
        code: codeTag(s),
        current: s.isCurrent,
        flag: flag,
        shares: [for (final v in parts) math.max(0.0, _zero(v)) / load * 100],
        amounts: [for (final v in parts) mKwh(v)],
      );
    }

    return SourcesCardData(
      hero: HeroData(mFmt(first.balance.load, 1), unit: 'kWh por dia', const [
        (
          text: 'é o que a casa usa. Em qualquer modo ela recebe a mesma energia: o que muda é de onde ela vem.',
          bold: false,
        ),
      ]),
      groups: [
        for (final g in groups())
          SourcesGroup(g.title, [
            for (final s in g.list) column(s, g.list.any((x) => x.isCurrent)),
          ]),
      ],
    );
  }

  GridCardData? grid() {
    final rows = <(ModesScenario, ModesCell)>[
      for (final s in scs)
        if (cell('grid_total', s.key) case final c?)
          if (c.applies && mNum(c.value)) (s, c),
    ];
    if (rows.isEmpty) {
      return null;
    }
    final values = [for (final (_, c) in rows) c.value!];
    final low = values.reduce(math.min);
    final high = values.reduce(math.max);
    final equal = high - low < 0.05;
    final scale = math.max(high, 0.001);
    final winners = equal
        ? <(ModesScenario, ModesCell)>[]
        : rows.where((r) => r.$2.value! <= low + 0.05).toList();
    final lead = winners.firstOrNull ?? rows.first;
    final recharge = rows.any(
      (r) => _zero(r.$1.metric('grid_to_battery_kwh_day')) >= 0.05,
    );
    ModeRow row((ModesScenario, ModesCell) r) {
      final s = r.$1;
      final best = winners.contains(r);
      final toLoad = math.max(0.0, _zero(s.metric('grid_to_load_kwh_day')));
      final toBattery = math.max(
        0.0,
        _zero(s.metric('grid_to_battery_kwh_day')),
      );
      return ModeRow(
        name: name(s),
        code: codeTag(s),
        current: s.isCurrent,
        badge: best ? 'menos rede' : null,
        best: best,
        value: r.$2.text,
        bars: [
          (toLoad / scale * 100).clamp(0, 100).toDouble(),
          (toBattery / scale * 100).clamp(0, 100).toDouble(),
        ],
      );
    }

    final base = byKey[report.baselineKey];
    final baseCell = base == null ? null : cell('grid_total', base.key);
    final baseLine = baseCell != null && baseCell.applies
        ? [
            t(
              '${base!.isCurrent ? 'Hoje, no modo de agora' : 'Tomando como ponto de partida'} (',
            ),
            b(name(base)),
            t(') e sem placas, a casa puxa '),
            b(baseCell.text),
            t(' por dia da rede.'),
          ]
        : null;
    final List<Span> caption;
    if (equal) {
      caption = [
        t('por dia em qualquer modo: o uso da rede é praticamente igual.'),
      ];
    } else if (winners.length == 1) {
      caption = [
        t('por dia no que menos puxa da rede: '),
        b(name(winners[0].$1)),
        t('.'),
      ];
    } else if (winners.length == 2) {
      caption = [
        t('por dia nos que menos puxam da rede: '),
        b(name(winners[0].$1)),
        t(' e '),
        b(name(winners[1].$1)),
        t('.'),
      ];
    } else {
      caption = [
        t('por dia nos ${winners.length} modos que menos puxam da rede.'),
      ];
    }
    final cloud = report.cloudNote;
    return GridCardData(
      hero: HeroData(lead.$2.text, caption, good: true),
      baseLine: baseLine,
      recharge: recharge,
      groups: [
        for (final g in groups())
          if (rows.where((r) => g.list.contains(r.$1)).toList() case final list
              when list.isNotEmpty)
            RowGroup(g.title, [for (final r in list) row(r)]),
      ],
      cloudNote: cloud != null && cloud.isNotEmpty ? plain(cloud) : null,
    );
  }

  OutageCardData? outage() {
    final now = report.now;
    final rows = <(ModesScenario, ModesCell)>[
      for (final s in scs)
        if (cell('night_autonomy', s.key) case final c?)
          if (c.applies && mNum(c.value)) (s, c),
    ];
    if (rows.isEmpty && now == null) {
      return null;
    }
    final high = rows.map((r) => r.$2.value!).fold(0.001, math.max);
    final h = mHour(report.nightHour);
    final winKeys = report.night?.winners ?? const <String>[];
    final partial = winKeys.isNotEmpty && winKeys.length < scs.length;
    ModeRow row((ModesScenario, ModesCell) r) {
      final s = r.$1;
      final best = partial && winKeys.contains(s.key);
      return ModeRow(
        name: name(s),
        code: codeTag(s),
        current: s.isCurrent,
        badge: best ? 'mais reserva' : null,
        best: best,
        value: plain(r.$2.text),
        bars: [(r.$2.value! / high * 100).clamp(0, 100).toDouble()],
      );
    }

    List<Span>? sentence;
    if (rows.isNotEmpty) {
      final win = partial
          ? rows.where((r) => winKeys.contains(r.$1.key)).toList()
          : <(ModesScenario, ModesCell)>[];
      final first = win.firstOrNull ?? rows.first;
      final value = plain(first.$2.text);
      if (partial) {
        if (win.length > 2) {
          sentence = [
            t(
              'Às $h, ${win.length} modos guardam a maior reserva, com $value.',
            ),
          ];
        } else {
          sentence = [
            t('Às $h, quem mais guarda reserva: '),
            for (final (i, r) in win.indexed) ...[
              if (i > 0) t(' e '),
              b(name(r.$1)),
            ],
            t(', com $value.'),
          ];
        }
      } else {
        sentence = [
          t('Às $h, todos os modos seguram a casa por cerca de $value.'),
        ];
      }
    }
    final unread = report.provenance.socKnown == false
        ? ' Sem leitura da bateria agora: contei como cheia.'
        : '';
    return OutageCardData(
      hero: now == null
          ? null
          : HeroData(plain(now.value), [
              t(
                'Se faltar agora (${mHour(report.nowHour)}), no modo de agora, ${plain(now.detail)}.$unread',
              ),
            ]),
      sectionTitle: rows.isEmpty ? null : 'Se faltar às $h, em cada modo',
      groups: [
        for (final g in groups())
          if (rows.where((r) => g.list.contains(r.$1)).toList() case final list
              when list.isNotEmpty)
            RowGroup(g.title, [for (final r in list) row(r)]),
      ],
      sentence: sentence,
    );
  }

  /// [savedPair] is what the owner picked last time for this inverter:
  /// the two scenarios and the mode the inverter was in when they were
  /// picked (a change of mode starts over from the server's pair).
  CurveCardData? curve({({String a, String b, String? mode})? savedPair}) {
    if (scs.length < 2 || !scs.every((s) => s.socSeries != null)) {
      return null;
    }
    final cur = report.current.modeKey ?? '';
    final valid =
        savedPair != null &&
        (savedPair.mode ?? '') == cur &&
        byKey.containsKey(savedPair.a) &&
        byKey.containsKey(savedPair.b) &&
        savedPair.a != savedPair.b;
    final a = byKey[valid ? savedPair.a : report.defaultA];
    final bScenario = byKey[valid ? savedPair.b : report.defaultB];
    if (a == null || bScenario == null) {
      return null;
    }
    List<PickGroup> picks(ModesScenario selected) {
      PickGroup? group(String label, List<ModesScenario> list) => list.isEmpty
          ? null
          : PickGroup(label, [
              for (final s in list)
                PickOption(
                  s.key,
                  '${name(s)}${s.isCurrent ? ' (agora)' : ''}',
                  identical(s, selected),
                ),
            ]);
      return [
        ?group('Hoje, sem placas', scs.where((s) => !s.panels).toList()),
        if (panelsOn)
          ?group(
            'Com $n ${mUnit(n, 'placa simulada', 'placas simuladas')}',
            scs.where((s) => s.panels).toList(),
          ),
      ];
    }

    final pair = [a, bScenario];
    final lows = <(ModesScenario, ModesCell)>[
      for (final s in pair)
        if (cell('min_soc', s.key) case final c?)
          if (c.applies && mNum(c.value)) (s, c),
    ];
    (ModesScenario, ModesCell)? low;
    for (final r in lows) {
      low = low == null || r.$2.value! < low.$2.value! ? r : low;
    }
    LineChartData? chart(
      String title,
      List<double> Function(ModesScenario) series,
      double max,
      List<double> ticks,
      String Function(double) label,
      String Function(ModesScenario) summaryOf,
    ) {
      final count = pair.map((s) => series(s).length).reduce(math.min);
      if (count <= 1) {
        return null;
      }
      return LineChartData(
        title: title,
        max: max,
        ticks: [for (final v in ticks) label(v)],
        days: math.max(1, (count / 24 + 0.5).floor()),
        lines: [
          for (final s in pair)
            ChartLine(
              key: s.key,
              values: series(s).sublist(0, count),
              dashed: s.panels,
            ),
        ],
        summary: pair.map(summaryOf).join('; '),
      );
    }

    final gridSeriesAll = scs.every((s) => s.gridSeries != null);
    final gridMax = math.max(
      0.2,
      scs.expand((s) => s.gridSeries ?? const <double>[0]).fold(0.2, math.max),
    );
    final axisMax = (gridMax * 5).ceil() / 5;
    return CurveCardData(
      a: a,
      b: bScenario,
      hero: low == null
          ? null
          : HeroData(low.$2.text, [
              t(
                'é a menor carga da bateria em um dia de rotina${lows.length > 1 ? ', no modo ' : ''}',
              ),
              if (lows.length > 1) b(name(low.$1)),
              t(
                '. Quanto mais baixa a linha, menos reserva sobra se a rede cair.',
              ),
            ]),
      pickA: picks(a),
      pickB: picks(bScenario),
      legend: [
        for (final s in pair)
          LegendLine(
            key: s.key,
            dashed: s.panels,
            spans: [
              b(name(s)),
              if (cell('min_soc', s.key) case final c? when c.applies)
                t(' · menor carga ${c.text}'),
              if (cell('grid_total', s.key) case final g? when g.applies)
                t(' · rede por dia ${g.text}'),
            ],
          ),
      ],
      charge: chart(
        'Carga da bateria',
        (s) => s.socSeries ?? const [],
        100,
        const [0, 50, 100],
        (v) => '${v.round()}%',
        (s) {
          final c = cell('min_soc', s.key);
          return '${name(s)}: menor carga ${c?.text ?? '—'}';
        },
      ),
      grid: gridSeriesAll
          ? chart(
              'Rede por hora',
              (s) => s.gridSeries ?? const [],
              axisMax,
              [0, axisMax / 2, axisMax],
              (v) => mFmt(v, 1),
              (s) {
                final g = cell('grid_total', s.key);
                return '${name(s)}: ${g?.text ?? '—'} por dia';
              },
            )
          : null,
    );
  }

  String rowLabel(ModesRow row) {
    final h = mHour(report.nightHour);
    if (row.id == 'night_soc') {
      return 'Carga da bateria às $h';
    }
    if (row.id == 'night_autonomy') {
      return 'Quanto a bateria segura se faltar às $h';
    }
    if (row.id == 'savings') {
      final base = byKey[report.baselineKey];
      return 'Rede em relação a hoje${base == null ? '' : ' (${name(base)})'}';
    }
    return _rowLabels[row.id] ?? plain(row.label);
  }

  /// The two sentences of people for the server's technical one about how the
  /// life of the battery was worked out; another format falls back to the
  /// server's own words in common words.
  String lifeBasis(String raw) {
    String fallback() => mCap(plain(raw));
    final parts = RegExp(r'^(.+?), calendário de (\d+) anos, (.+)$')
        .firstMatch(raw);
    if (parts == null) {
      return fallback();
    }
    final rated = RegExp(
      r'^([\d.]+) ci'
      r'clos nominais do catálogo$',
    ).firstMatch(parts[1]!);
    final typical = RegExp(
      r'^valor típico para lítio LFP \((\d+) ci'
      r'clos a (\d+)% de descarga\)$',
    ).firstMatch(parts[1]!);
    final first = rated != null
        ? 'O fabricante informa ${rated[1]} cargas completas e ${parts[2]} anos de vida.'
        : typical != null
        ? 'Sem o dado do fabricante, usei o valor típico das baterias de lítio: ${typical[1]} cargas completas (cada uma gastando ${typical[2]}% da bateria) e ${parts[2]} anos de vida.'
        : null;
    final isNew = RegExp(
      r'^bateria considerada nova \(o sistema não mede a saúde nem a contagem de ci'
      r'clos\)$',
    ).hasMatch(parts[3]!);
    final health = RegExp(r'^saúde atual de (\d+)%$').firstMatch(parts[3]!);
    final second = isNew
        ? 'A conta trata a bateria como nova, porque o sistema não mede o desgaste nem quantas cargas ela já fez.'
        : health != null
        ? 'A conta parte da saúde atual da bateria: ${health[1]}%.'
        : null;
    return first != null && second != null
        ? '$first $second'.replaceFirst(RegExp(r'\.$'), '')
        : fallback();
  }

  FoldData fold() {
    final pv = report.provenance;
    final columns = [
      for (final s in scs)
        TableColumn(
          key: s.key,
          name: name(s),
          code: codeTag(s),
          current: s.isCurrent,
        ),
    ];
    String? section;
    final rows = <TableRowData>[];
    for (final row in report.table) {
      final opens = row.section != section;
      section = row.section;
      final eligible = [
        for (final s in scs)
          if (row.cellFor(s.key) case final c?)
            if (c.applies && mNum(c.value)) c,
      ];
      final values = [for (final c in eligible) c.value!];
      final best = row.direction != null && values.length > 1
          ? _bestOf(values, row.direction!)
          : null;
      rows.add(
        TableRowData(
          section: opens ? (_sectionLabels[row.section] ?? row.section) : null,
          label: rowLabel(row),
          cells: [
            for (final s in scs)
              if (row.cellFor(s.key) case final c? when c.applies)
                TableCell(
                  text: plain(c.text),
                  sub: c.sub == null ? null : plain(c.sub!),
                  best: best != null && c.value == best,
                )
              else
                const TableCell(),
          ],
        ),
      );
    }
    final tip = report.tip;
    return FoldData(
      columns: columns,
      rows: rows,
      notes: [
        for (final s in scs)
          NoteData(name(s), codeTag(s), mCap(plain(s.noteBody))),
      ],
      tip: tip == null ? null : mCap(plain(tip.body)),
      origin: _origin(pv),
    );
  }

  List<OriginItem> _origin(ModesProvenance pv) {
    final days = pv.daysUsed;
    final filled = pv.filledHours;
    final requested = report.daysRequested;
    final phrase = averagePeriodPhrase(
      requested != null && requested != 0 ? requested : periodFallback,
    );
    final items = <OriginItem>[
      OriginItem(
        'Dia médio medido',
        'Média de ${days != null && days > 0 ? '$days ${mUnit(days, 'dia completo', 'dias completos')}' : 'poucos dias'} de histórico da casa, $phrase.'
            '${filled != null && filled > 0 ? ' $filled ${mUnit(filled, 'hora', 'horas')} sem leitura ${filled == 1 ? 'foi completada' : 'foram completadas'} pela média das horas vizinhas.' : ''}',
      ),
      OriginItem(
        'Sol',
        '${panelsOn ? 'Hoje, sem placas, e com $n ${mUnit(n, 'placa simulada', 'placas simuladas')} nos modos com placas (estimativa). ' : ''}Geração solar medida: ${mKwh(pv.measuredSolarKwhDay)} kWh por dia.',
      ),
      OriginItem(
        'Bateria agora',
        pv.socKnown == true
            ? 'Bateria em ${mFmt(pv.socPercent, 0)}% agora.'
            : 'Sem leitura da carga da bateria agora; contei como cheia.',
      ),
      OriginItem(
        'Banco de baterias',
        '${report.bankLabel != null ? '${report.bankLabel}: ' : ''}${mFmt(pv.capacityKwh, 1)} kWh úteis.',
      ),
      OriginItem(
        'Quando o inversor troca',
        'O inversor volta para a rede perto de ${mFmt(pv.socMinPercent, 0)}% e para a bateria perto de ${mFmt(pv.socReturnPercent, 0)}% (${(pv.thresholds?.isNotEmpty ?? false) ? plain(pv.thresholds!) : 'estimativa'}).',
      ),
    ];
    // The basis of the life of the battery only comes inside the server's
    // sentence: that piece is copied, in common words.
    final basis = pv.text
        .split(' · ')
        .where((x) => x.startsWith('vida da bateria: '))
        .firstOrNull;
    if (basis != null) {
      final raw = basis
          .substring(17)
          .split(RegExp(r'\.\s'))
          .first
          .replaceFirst(RegExp(r'\.$'), '');
      items.add(OriginItem('Base da vida da bateria', '${lifeBasis(raw)}.'));
    }
    final life = report.life;
    if (life != null) {
      items.add(
        OriginItem(
          plain(
            life.title.isEmpty ? 'Vida da bateria (estimativa):' : life.title,
          ).replaceFirst(RegExp(r':$'), ''),
          mCap(plain(life.body)),
        ),
      );
    }
    return items;
  }

  /// "mais econômico" for the cells of a row: the one best value, when it is
  /// alone and the others are not the same.
  double? _bestOf(List<double> values, String direction) {
    final best = direction == 'min'
        ? values.reduce(math.min)
        : values.reduce(math.max);
    final ties = values.where((v) => (v - best).abs() < 0.05).length;
    final spread = values.reduce(math.max) - values.reduce(math.min);
    return ties == 1 && spread >= 0.05 ? best : null;
  }
}
