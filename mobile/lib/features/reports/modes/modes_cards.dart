import 'package:flutter/material.dart';

import '../common/sun_rest_style.dart';
import 'modes_charts.dart';
import 'modes_plan.dart';
import 'modes_style.dart';

// ------------------------------------------------- Em que modo está agora?

class ModesNowCard extends StatelessWidget {
  const ModesNowCard({required this.data, super.key});

  final NowCardData data;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = SunRestColors.of(context);
    if (!data.available) {
      return ModesCard(
        key: const ValueKey('modes-now'),
        children: [
          const ModesHead(NowCardData.head),
          const SizedBox(height: 10),
          _StateBox(title: data.stateTitle!, text: data.stateText ?? ''),
        ],
      );
    }
    return ModesCard(
      key: const ValueKey('modes-now'),
      tint: colors.okSoft,
      border: colors.okBorder,
      children: [
        const ModesHead(NowCardData.head),
        const SizedBox(height: 12),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 6,
          children: [
            Text(
              data.name!,
              style: theme.textTheme.headlineSmall?.copyWith(
                fontSize: 24,
                height: 1.2,
                fontWeight: FontWeight.w500,
                letterSpacing: -0.5,
                color: colors.okInk,
              ),
            ),
            ModeCode(data.code!, big: true),
          ],
        ),
        if (data.explain != null) ...[
          const SizedBox(height: 12),
          Text(
            data.explain!,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontSize: 14,
              height: 1.5,
            ),
          ),
        ],
        if (data.chargeLine != null) ...[
          const SizedBox(height: 6),
          Text(
            data.chargeLine!,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontSize: 13,
              height: 1.5,
              color: colors.muted,
            ),
          ),
        ],
      ],
    );
  }
}

class _StateBox extends StatelessWidget {
  const _StateBox({required this.title, required this.text});

  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = SunRestColors.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 16),
      decoration: BoxDecoration(
        color: colors.soft,
        border: Border.all(color: colors.rule),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Text(
            title,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleSmall,
          ),
          if (text.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              text,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontSize: 13.5,
                height: 1.55,
                color: colors.muted,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ------------------------------- De onde viria a energia da casa em cada modo?

class ModesSourcesCard extends StatelessWidget {
  const ModesSourcesCard({required this.data, super.key});

  final SourcesCardData data;

  @override
  Widget build(BuildContext context) {
    final modes = ModesColors.of(context);
    return ModesCard(
      key: const ValueKey('modes-sources'),
      children: [
        const ModesHead(SourcesCardData.head),
        ModesHero(data.hero),
        ModesLegend([
          (modes.sun, 'Sol'),
          (modes.battery, 'Bateria'),
          (modes.grid, 'Rede'),
        ]),
        for (final (i, group) in data.groups.indexed) ...[
          if (group.title.isNotEmpty) ModesGroupTitle(group.title),
          SizedBox(height: group.title.isEmpty && i == 0 ? 10 : 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (j, column) in group.columns.indexed) ...[
                if (j > 0) const SizedBox(width: 14),
                Expanded(child: _SourceColumn(column)),
              ],
              // Two modes in a group do not stretch over the whole line.
              for (var k = group.columns.length; k < 3; k++) ...[
                const SizedBox(width: 14),
                const Expanded(child: SizedBox.shrink()),
              ],
            ],
          ),
        ],
      ],
    );
  }
}

class _SourceColumn extends StatelessWidget {
  const _SourceColumn(this.column);

  final SourceColumn column;

  @override
  Widget build(BuildContext context) {
    final colors = SunRestColors.of(context);
    final modes = ModesColors.of(context);
    final theme = Theme.of(context);
    final paints = [modes.sun, modes.battery, modes.grid];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (column.flag)
          // Left empty over the other columns so the bars start level.
          Align(
            alignment: Alignment.center,
            child: ExcludeSemantics(
              excluding: !column.current,
              child: Opacity(
                opacity: column.current ? 1 : 0,
                child: const Padding(
                  padding: EdgeInsets.only(bottom: 6),
                  child: ModePill('agora'),
                ),
              ),
            ),
          ),
        Container(
          key: ValueKey('modes-column-${column.name}'),
          height: 170,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: colors.soft,
            borderRadius: BorderRadius.circular(12),
            boxShadow: column.current
                ? [BoxShadow(color: colors.okBorder, spreadRadius: 2)]
                : null,
          ),
          child: Semantics(
            label:
                '${column.name}: sol ${column.amounts[0]} kWh, bateria ${column.amounts[1]} kWh, rede ${column.amounts[2]} kWh por dia',
            child: ExcludeSemantics(
              child: Column(
                verticalDirection: VerticalDirection.up,
                children: [
                  for (var i = 0; i < 3; i++)
                    if (column.shares[i] > 0)
                      Expanded(
                        flex: (column.shares[i] * 1000).round().clamp(
                          1,
                          1000000,
                        ),
                        child: ColoredBox(
                          color: paints[i],
                          child: const SizedBox.expand(),
                        ),
                      ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          column.name,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontSize: 13,
            height: 1.35,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 4),
        Align(alignment: Alignment.centerLeft, child: ModeCode(column.code)),
        const SizedBox(height: 8),
        for (var i = 0; i < 3; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: Row(
              children: [
                Container(
                  width: 11,
                  height: 11,
                  decoration: BoxDecoration(
                    color: paints[i],
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    SourceColumn.labels[i],
                    style: TextStyle(fontSize: 12, color: colors.muted),
                  ),
                ),
                Text(
                  column.amounts[i],
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colors.ink,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

// ------------------------------------- Quanto cada modo puxa da rede por dia?

class ModesGridCard extends StatelessWidget {
  const ModesGridCard({required this.data, super.key});

  final GridCardData data;

  @override
  Widget build(BuildContext context) {
    final modes = ModesColors.of(context);
    final colors = SunRestColors.of(context);
    final theme = Theme.of(context);
    return ModesCard(
      key: const ValueKey('modes-grid'),
      children: [
        const ModesHead(GridCardData.head),
        ModesHero(data.hero),
        if (data.baseLine != null) ...[
          const SizedBox(height: 12),
          ModesSentence(
            data.baseLine!,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontSize: 14,
              height: 1.5,
              color: colors.ink,
            ),
          ),
        ],
        if (data.recharge)
          ModesLegend([
            (modes.grid, 'Para a casa'),
            (modes.gridSoft, 'Para recarregar a bateria'),
          ]),
        for (final group in data.groups) ...[
          if (group.title.isNotEmpty) ModesGroupTitle(group.title),
          const SizedBox(height: 8),
          for (final (i, row) in group.rows.indexed) ...[
            if (i > 0) const SizedBox(height: 14),
            ModeRowView(row: row, fills: [modes.grid, modes.gridSoft]),
          ],
        ],
        if (data.cloudNote != null) ...[
          const SizedBox(height: 12),
          Text(
            data.cloudNote!,
            style: theme.textTheme.bodySmall?.copyWith(
              fontSize: 12.5,
              height: 1.5,
              color: colors.muted,
            ),
          ),
        ],
      ],
    );
  }
}

/// One mode: its name, what the inverter calls it, a bar and the figure.
class ModeRowView extends StatelessWidget {
  const ModeRowView({required this.row, required this.fills, super.key});

  final ModeRow row;

  /// The color of each bar, in the order of [ModeRow.bars].
  final List<Color> fills;

  @override
  Widget build(BuildContext context) {
    final colors = SunRestColors.of(context);
    final theme = Theme.of(context);
    return Column(
      key: ValueKey('modes-row-${row.name}'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          row.name,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontSize: 13,
            height: 1.35,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ModeCode(row.code),
            if (row.current) const ModePill('agora'),
            if (row.badge != null) ModePill(row.badge!),
          ],
        ),
        const SizedBox(height: 5),
        Row(
          children: [
            Expanded(
              child: Semantics(
                label: '${row.name}: ${row.value}',
                child: ExcludeSemantics(
                  child: Container(
                    height: 26,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: colors.soft,
                      borderRadius: BorderRadius.circular(8),
                      boxShadow: row.best
                          ? [BoxShadow(color: colors.okBorder, spreadRadius: 2)]
                          : null,
                    ),
                    child: Row(
                      children: [
                        for (final (i, percent) in row.bars.indexed)
                          if (percent > 0)
                            Expanded(
                              flex: (percent * 100).round().clamp(1, 1000000),
                              child: ColoredBox(
                                color: fills[i],
                                child: const SizedBox.expand(),
                              ),
                            ),
                        // What is left of the track, so the bars keep their
                        // size in percent of it.
                        Expanded(
                          flex:
                              ((100 - row.bars.fold(0.0, (a, b) => a + b)) *
                                      100)
                                  .round()
                                  .clamp(0, 1000000),
                          child: const SizedBox.shrink(),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: 94,
              child: Text(
                row.value,
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: colors.ink,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

// --------------------------- Se a rede cair, quanto tempo a bateria segura?

class ModesOutageCard extends StatelessWidget {
  const ModesOutageCard({required this.data, super.key});

  final OutageCardData data;

  @override
  Widget build(BuildContext context) {
    final modes = ModesColors.of(context);
    final colors = SunRestColors.of(context);
    final theme = Theme.of(context);
    return ModesCard(
      key: const ValueKey('modes-outage'),
      children: [
        const ModesHead(OutageCardData.head),
        if (data.hero != null) ModesHero(data.hero!),
        if (data.sectionTitle != null) ...[
          const SizedBox(height: 18),
          Semantics(
            header: true,
            child: Text(
              data.sectionTitle!,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontSize: 13.5,
                height: 1.35,
                fontWeight: FontWeight.w600,
                color: colors.restInk,
              ),
            ),
          ),
        ],
        for (final group in data.groups) ...[
          if (group.title.isNotEmpty) ModesGroupTitle(group.title),
          const SizedBox(height: 8),
          for (final (i, row) in group.rows.indexed) ...[
            if (i > 0) const SizedBox(height: 14),
            ModeRowView(
              row: row,
              fills: [row.best ? modes.holdBest : modes.hold],
            ),
          ],
        ],
        if (data.sentence != null) ...[
          const SizedBox(height: 12),
          ModesSentence(
            data.sentence!,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontSize: 14,
              height: 1.5,
              color: colors.ink,
            ),
          ),
        ],
      ],
    );
  }
}

// ----------- Como a bateria fica ao longo de 3 dias de rotina?

class ModesCurveCard extends StatelessWidget {
  const ModesCurveCard({required this.data, required this.onPick, super.key});

  final CurveCardData data;

  /// A new scenario for the first (`a`) or the second (`b`) line.
  final void Function(bool first, String key) onPick;

  @override
  Widget build(BuildContext context) {
    final colors = SunRestColors.of(context);
    final modes = ModesColors.of(context);
    final theme = Theme.of(context);
    return ModesCard(
      key: const ValueKey('modes-curve'),
      children: [
        const ModesHead(CurveCardData.head),
        if (data.hero != null) ModesHero(data.hero!),
        const SizedBox(height: 6),
        _Pick(
          label: 'Comparar',
          keyName: 'modes-pick-a',
          groups: data.pickA,
          onChanged: (key) => onPick(true, key),
        ),
        _Pick(
          label: 'com',
          keyName: 'modes-pick-b',
          groups: data.pickB,
          onChanged: (key) => onPick(false, key),
        ),
        const SizedBox(height: 14),
        for (final line in data.legend)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              children: [
                CustomPaint(
                  size: const Size(30, 8),
                  painter: _LineKey(modes.lineOf(line.key), line.dashed),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ModesSentence(
                    line.spans,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontSize: 13,
                      height: 1.4,
                      color: colors.restInk,
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (data.charge != null) ...[
          const SizedBox(height: 6),
          ModesLineChart(data: data.charge!),
        ],
        if (data.grid != null) ...[
          const SizedBox(height: 18),
          Semantics(
            header: true,
            child: Text(
              CurveCardData.gridTitle,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: colors.restInk,
              ),
            ),
          ),
          const SizedBox(height: 3),
          Text(
            CurveCardData.gridSub,
            style: theme.textTheme.bodySmall?.copyWith(
              fontSize: 12.5,
              height: 1.45,
              color: colors.muted,
            ),
          ),
          const SizedBox(height: 8),
          ModesLineChart(data: data.grid!),
        ],
      ],
    );
  }
}

class _LineKey extends CustomPainter {
  _LineKey(this.color, this.dashed);

  final Color color;
  final bool dashed;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    final y = size.height / 2;
    if (!dashed) {
      canvas.drawLine(Offset(1, y), Offset(size.width - 1, y), paint);
      return;
    }
    for (final span in dashSpans(size.width - 2)) {
      canvas.drawLine(Offset(1 + span.dx, y), Offset(1 + span.dy, y), paint);
    }
  }

  @override
  bool shouldRepaint(_LineKey old) =>
      old.color != color || old.dashed != dashed;
}

/// One of the two lists of "Comparar … com …": the names of the modes, never
/// cut, the ones with simulated panels under their own heading.
class _Pick extends StatelessWidget {
  const _Pick({
    required this.label,
    required this.keyName,
    required this.groups,
    required this.onChanged,
  });

  final String label;
  final String keyName;
  final List<PickGroup> groups;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = SunRestColors.of(context);
    final theme = Theme.of(context);
    final headings = groups.length > 1;
    // One entry for each line of the list: a heading (not pickable) or a mode.
    final entries = <(String value, String text, bool heading)>[
      for (final (i, group) in groups.indexed) ...[
        if (headings) ('#group-$i', group.label, true),
        for (final option in group.options) (option.key, option.text, false),
      ],
    ];
    final selected = [
      for (final group in groups)
        for (final option in group.options)
          if (option.selected) option.key,
    ].first;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            label,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: colors.restInk,
            ),
          ),
          const SizedBox(height: 6),
          DropdownButtonFormField<String>(
            key: ValueKey('$keyName-$selected'),
            initialValue: selected,
            isExpanded: true,
            itemHeight: null,
            isDense: false,
            decoration: const InputDecoration(
              contentPadding: EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 12,
              ),
            ),
            items: [
              for (final (value, text, heading) in entries)
                DropdownMenuItem(
                  value: value,
                  enabled: !heading,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      text,
                      style: heading
                          ? TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: colors.muted,
                            )
                          : null,
                    ),
                  ),
                ),
            ],
            // The chosen mode is written whole, in as many lines as it takes.
            selectedItemBuilder: (context) => [
              for (final (_, text, _) in entries)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(text, softWrap: true),
                ),
            ],
            onChanged: (value) {
              if (value != null && !value.startsWith('#group-')) {
                onChanged(value);
              }
            },
          ),
        ],
      ),
    );
  }
}

// --------------------------------------------- De onde vêm esses números

/// Folded: the full comparison, what each mode does, and where the data come
/// from.
class ModesFold extends StatelessWidget {
  const ModesFold({required this.data, super.key});

  final FoldData data;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = SunRestColors.of(context);
    Widget title(String text) => Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 8),
      child: Semantics(
        header: true,
        child: Text(
          text,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontSize: 13.5,
            height: 1.35,
            fontWeight: FontWeight.w600,
            color: colors.restInk,
          ),
        ),
      ),
    );
    final body = theme.textTheme.bodyMedium?.copyWith(
      fontSize: 13.5,
      height: 1.55,
      color: colors.restInk,
    );
    return Card(
      key: const ValueKey('modes-fold'),
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: theme.copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 16),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          title: Text(FoldData.title, style: theme.textTheme.titleMedium),
          subtitle: Text(
            FoldData.subtitle,
            style: theme.textTheme.bodySmall?.copyWith(
              fontSize: 12.5,
              color: colors.muted,
            ),
          ),
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 8),
              child: Semantics(
                header: true,
                child: Text(
                  FoldData.tableTitle,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: colors.restInk,
                  ),
                ),
              ),
            ),
            _ComparisonTable(data: data),
            title(FoldData.notesTitle),
            for (final (i, note) in data.notes.indexed) ...[
              if (i > 0) const SizedBox(height: 10),
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '${note.name} ',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: colors.ink,
                      ),
                    ),
                    TextSpan(text: '(${note.code})\n'),
                    TextSpan(text: note.body),
                  ],
                ),
                style: body,
              ),
            ],
            if (data.tip != null) ...[
              title(FoldData.tipTitle),
              Text(data.tip!, style: body),
            ],
            title(FoldData.originTitle),
            for (final (i, item) in data.origin.indexed)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  border: i == 0
                      ? null
                      : Border(top: BorderSide(color: colors.rule)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: colors.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(item.body, style: body),
                  ],
                ),
              ),
            const SizedBox(height: 12),
            Text(
              FoldData.closing,
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 12.5,
                height: 1.5,
                color: colors.muted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The comparison of every mode, side by side; it scrolls sideways when the
/// screen is narrow.
class _ComparisonTable extends StatelessWidget {
  const _ComparisonTable({required this.data});

  final FoldData data;

  static const _first = 150.0;
  static const _column = 118.0;

  @override
  Widget build(BuildContext context) {
    final colors = SunRestColors.of(context);
    final modes = ModesColors.of(context);
    final theme = Theme.of(context);
    final width = _first + _column * data.columns.length;
    Widget cell(double w, Widget child, {Color? fill, Alignment? at}) =>
        Container(
          width: w,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: fill,
            border: Border(bottom: BorderSide(color: colors.rule)),
          ),
          alignment: at ?? Alignment.topRight,
          child: child,
        );
    final small = TextStyle(fontSize: 13, color: colors.ink);
    return Container(
      key: const ValueKey('modes-table'),
      decoration: BoxDecoration(
        border: Border.all(color: colors.rule),
        borderRadius: BorderRadius.circular(12),
      ),
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        // A key of its own: inside the folded card the screen's page storage
        // would hand it the "open or closed" of the card as a scroll position.
        key: const PageStorageKey<String>('modes-table-scroll'),
        scrollDirection: Axis.horizontal,
        child: SizedBox(
          width: width,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    cell(
                      _first,
                      Text(
                        FoldData.firstColumn,
                        style: small.copyWith(fontWeight: FontWeight.w500),
                      ),
                      fill: colors.soft,
                      at: Alignment.bottomLeft,
                    ),
                    for (final column in data.columns)
                      cell(
                        _column,
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 11,
                                  height: 11,
                                  margin: const EdgeInsets.only(
                                    top: 3,
                                    right: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: modes.lineOf(column.key),
                                    borderRadius: BorderRadius.circular(3),
                                  ),
                                ),
                                Flexible(
                                  child: Text(
                                    column.name,
                                    textAlign: TextAlign.right,
                                    style: small.copyWith(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      height: 1.3,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            ModeCode(column.code),
                            if (column.current) ...[
                              const SizedBox(height: 4),
                              const ModePill('agora'),
                            ],
                          ],
                        ),
                        fill: column.current ? colors.okSoft : colors.soft,
                      ),
                  ],
                ),
              ),
              for (final row in data.rows) ...[
                if (row.section != null)
                  Container(
                    width: width,
                    padding: const EdgeInsets.fromLTRB(10, 14, 10, 4),
                    decoration: BoxDecoration(
                      border: Border(bottom: BorderSide(color: colors.rule)),
                    ),
                    child: Text(
                      row.section!,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: colors.okInk,
                      ),
                    ),
                  ),
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      cell(
                        _first,
                        Text(
                          row.label,
                          style: small.copyWith(color: colors.restInk),
                        ),
                        at: Alignment.topLeft,
                      ),
                      for (final c in row.cells)
                        cell(
                          _column,
                          c.text == null
                              ? Text('—', style: small)
                              : Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    Text(
                                      c.text!,
                                      textAlign: TextAlign.right,
                                      style: small.copyWith(
                                        fontWeight: c.best
                                            ? FontWeight.w700
                                            : null,
                                        color: c.best
                                            ? colors.okInk
                                            : colors.ink,
                                      ),
                                    ),
                                    if (c.sub != null)
                                      Text(
                                        c.sub!,
                                        textAlign: TextAlign.right,
                                        style: TextStyle(
                                          fontSize: 11,
                                          height: 1.3,
                                          color: colors.muted,
                                        ),
                                      ),
                                  ],
                                ),
                          fill: c.best ? colors.okSoft : null,
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
