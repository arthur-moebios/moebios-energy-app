import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../common/sun_rest_style.dart';
import '../day/day_style.dart';
import 'whatif_chart.dart';
import 'whatif_controller.dart';
import 'whatif_controls.dart';
import 'whatif_models.dart';

/// "Simular um dia": pick what to change (the grid failing, more batteries,
/// more panels, another consumption, another sky) and see the whole day for the
/// inverter chosen at the top of the tab. It only draws: the accounts are the
/// server's, and nothing is changed in the equipment or in the registration.
/// It sits where the website puts it, after "A bateria aguenta?" and before the
/// folded "De onde vêm esses números" of the tab.
class WhatIfCard extends ConsumerStatefulWidget {
  const WhatIfCard({
    required this.plantId,
    required this.inverterId,
    super.key,
  });

  final int plantId;

  /// The inverter of the tab; null is the whole plant, which has no
  /// simulation.
  final int? inverterId;

  @override
  ConsumerState<WhatIfCard> createState() => _WhatIfCardState();
}

class _WhatIfCardState extends ConsumerState<WhatIfCard> {
  @override
  void initState() {
    super.initState();
    _follow();
  }

  @override
  void didUpdateWidget(WhatIfCard old) {
    super.didUpdateWidget(old);
    if (old.inverterId != widget.inverterId || old.plantId != widget.plantId) {
      _follow();
    }
  }

  /// The controller follows the inverter of the tab; it may not be touched
  /// while the tree is being built.
  void _follow() {
    final plantId = widget.plantId;
    final inverterId = widget.inverterId;
    unawaited(
      Future<void>.microtask(() {
        if (mounted && plantId == widget.plantId) {
          ref.read(whatIfProvider(plantId).notifier).selectInverter(inverterId);
        }
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = SunRestColors.of(context);
    final provider = whatIfProvider(widget.plantId);
    final state = ref.watch(provider);
    final controller = ref.read(provider.notifier);
    final whole = widget.inverterId == null;
    // The controller catches up with the tab one moment after it is built.
    final synced = state.inverterId == widget.inverterId;
    final answer = state.showsAnswer ? state.answer : null;
    final ready = answer != null && answer.isOk;
    final options = whole || !synced ? null : state.options;
    final subtitle = ready ? answer.subtitle : '';
    final body = theme.textTheme.bodyMedium?.copyWith(
      fontSize: 13.5,
      color: colors.muted,
    );
    return ReportCard(
      key: const ValueKey('whatif-card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('Simular um dia', style: theme.textTheme.titleMedium),
              if (!whole && !state.params.isDefault)
                TextButton(
                  key: const ValueKey('whatif-reset'),
                  onPressed: controller.reset,
                  style: TextButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  child: const Text('Voltar ao padrão'),
                ),
            ],
          ),
          if (subtitle.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              subtitle,
              key: const ValueKey('whatif-subtitle'),
              style: body?.copyWith(fontSize: 12.5),
            ),
          ],
          const SizedBox(height: 6),
          Text(
            'Escolha o que mudar e veja o dia inteiro. É só uma simulação: nada é alterado no equipamento nem no cadastro.',
            style: body,
          ),
          if (options != null)
            WhatIfControls(
              options: options,
              params: state.params,
              controller: controller,
              panelsConnected:
                  state.params.panelsConnected ??
                  answer?.panelsConnected ??
                  options.panelsValue,
            )
          else if (!whole && (!synced || state.phase == WhatIfPhase.loading))
            const _Skeleton(controls: true),
          if (state.phase == WhatIfPhase.waiting && !whole) const _Busy(),
          const SizedBox(height: 4),
          _Result(
            key: const ValueKey('whatif-result'),
            whole: whole,
            synced: synced,
            state: state,
            answer: answer,
            controller: controller,
          ),
          const SizedBox(height: 14),
          _Sources(answer: ready ? answer : null),
        ],
      ),
    );
  }
}

// ----------------------------------------------------------------- states

/// Grey blocks where the controls or the day will be.
class _Skeleton extends StatelessWidget {
  const _Skeleton({this.controls = false});

  final bool controls;

  @override
  Widget build(BuildContext context) {
    final colors = SunRestColors.of(context);
    Widget block(double height, {double? width}) => Container(
      height: height,
      width: width,
      decoration: BoxDecoration(
        color: colors.soft,
        borderRadius: BorderRadius.circular(14),
      ),
    );
    return Semantics(
      label: controls ? 'Carregando os controles' : 'Carregando',
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.only(top: 14),
          child: controls
              ? Column(
                  children: [block(48), const SizedBox(height: 10), block(48)],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    block(22, width: 140),
                    const SizedBox(height: 10),
                    block(190),
                    const SizedBox(height: 10),
                    block(40),
                  ],
                ),
        ),
      ),
    );
  }
}

/// "Calculando a simulação…" over the answer that is going to be replaced.
class _Busy extends StatelessWidget {
  const _Busy();

  @override
  Widget build(BuildContext context) {
    final colors = SunRestColors.of(context);
    return Semantics(
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Row(
          key: const ValueKey('whatif-busy'),
          children: [
            const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                'Calculando a simulação…',
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(fontSize: 12.5, color: colors.muted),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A message in a soft box, with "Tentar de novo" when asking again may help.
class _Message extends StatelessWidget {
  const _Message({required this.title, this.text, this.onRetry});

  final String title;
  final String? text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = SunRestColors.of(context);
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
      decoration: BoxDecoration(
        color: colors.soft,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Text(
            title,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium,
          ),
          if (text != null && text!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              text!,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: colors.muted),
            ),
          ],
          if (onRetry != null) ...[
            const SizedBox(height: 12),
            OutlinedButton(
              key: const ValueKey('whatif-retry'),
              onPressed: onRetry,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(48, 48),
                padding: const EdgeInsets.symmetric(horizontal: 18),
              ),
              child: const Text('Tentar de novo'),
            ),
          ],
        ],
      ),
    );
  }
}

// ----------------------------------------------------------------- result

class _Result extends StatelessWidget {
  const _Result({
    required this.whole,
    required this.synced,
    required this.state,
    required this.answer,
    required this.controller,
    super.key,
  });

  final bool whole;
  final bool synced;
  final WhatIfState state;
  final WhatIfAnswer? answer;
  final WhatIfController controller;

  @override
  Widget build(BuildContext context) {
    if (whole) {
      return const _Message(
        title: 'Escolha um inversor',
        text: 'A simulação é feita inversor por inversor, cada um com a sua bateria e o seu consumo. Escolha um inversor acima, no começo desta aba.',
      );
    }
    if (!synced) {
      return const _Skeleton();
    }
    switch (state.phase) {
      case WhatIfPhase.idle:
      case WhatIfPhase.loading:
        return const _Skeleton();
      case WhatIfPhase.failed:
        final failure = state.failure;
        return _Message(
          title: failure?.title ?? 'Não foi possível simular agora',
          text: failure?.text,
          onRetry: failure == null || failure.canRetry
              ? controller.retry
              : null,
        );
      case WhatIfPhase.waiting:
      case WhatIfPhase.ready:
        break;
    }
    final a = answer;
    if (a == null) {
      return const _Skeleton();
    }
    if (!a.isOk) {
      return _Message(
        title: a.status == 'insufficient_history'
            ? 'Ainda sem dados para simular'
            : a.status == 'no_battery' || a.status == 'on_grid_only'
            ? 'A simulação precisa de um inversor com bateria'
            : 'Não dá para simular agora',
        text: a.message,
      );
    }
    final waiting = state.phase == WhatIfPhase.waiting;
    final colors = SunRestColors.of(context);
    final theme = Theme.of(context);
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          margin: const EdgeInsets.only(top: 6),
          padding: const EdgeInsets.only(top: 16),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: colors.rule)),
          ),
          child: Text(
            a.summaryText,
            key: const ValueKey('whatif-headline'),
            style: theme.textTheme.bodyLarge?.copyWith(
              fontSize: 15.5,
              height: 1.55,
            ),
          ),
        ),
        WhatIfChart(answer: a, onRetry: controller.retry),
        _Numbers(answer: a),
        _Warnings(answer: a, controller: controller),
      ],
    );
    // The answer that is going to be replaced stays, faded, and cannot be
    // touched until the new one arrives.
    return waiting
        ? IgnorePointer(child: Opacity(opacity: 0.5, child: content))
        : content;
  }
}

// ---------------------------------------------------------------- numbers

/// "Menor nível da bateria", "Horas sem energia" and "Energia vinda da rede",
/// each as "antes → depois", or once when it did not change.
class _Numbers extends StatelessWidget {
  const _Numbers({required this.answer});

  final WhatIfAnswer answer;

  @override
  Widget build(BuildContext context) {
    final tiles = [
      for (final tile in whatIfNumberTiles(answer)) _Tile(tile: tile),
    ];
    if (tiles.isEmpty) {
      return const SizedBox.shrink();
    }
    return Semantics(
      container: true,
      label: whatIfNumbersLabel(whatIfNumberTiles(answer)),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 560;
          return Padding(
            key: const ValueKey('whatif-numbers'),
            padding: const EdgeInsets.only(top: 16),
            child: wide
                ? IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final (i, tile) in tiles.indexed) ...[
                          if (i > 0) const SizedBox(width: 10),
                          Expanded(child: tile),
                        ],
                      ],
                    ),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (i, tile) in tiles.indexed) ...[
                        if (i > 0) const SizedBox(height: 8),
                        tile,
                      ],
                    ],
                  ),
          );
        },
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.tile});

  final WhatIfNumberTile tile;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = SunRestColors.of(context);
    final big = TextStyle(
      fontSize: 24,
      height: 1.15,
      fontWeight: FontWeight.w500,
      letterSpacing: -0.5,
      color: colors.ink,
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
      decoration: BoxDecoration(
        border: Border.all(color: colors.rule),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tile.title,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              height: 1.3,
            ),
          ),
          const SizedBox(height: 3),
          if (tile.changed)
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.end,
              spacing: 6,
              children: [
                Semantics(
                  label: 'Antes: ${tile.beforeSaid ?? tile.before}',
                  child: ExcludeSemantics(
                    child: Text(
                      tile.before,
                      style: TextStyle(fontSize: 14, color: colors.muted),
                    ),
                  ),
                ),
                ExcludeSemantics(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Icon(
                      Icons.arrow_forward_rounded,
                      size: 16,
                      color: colors.faint,
                    ),
                  ),
                ),
                Semantics(
                  label: 'Depois: ${tile.after}',
                  child: ExcludeSemantics(
                    child: Text(
                      tile.after,
                      key: ValueKey('whatif-after-${tile.title}'),
                      style: tile.bad
                          ? big.copyWith(
                              fontWeight: FontWeight.w700,
                              color: colors.palette.absentInk,
                            )
                          : big,
                    ),
                  ),
                ),
              ],
            )
          else
            Text(
              tile.after,
              key: ValueKey('whatif-after-${tile.title}'),
              style: big,
            ),
          const SizedBox(height: 3),
          Text(
            tile.hint,
            style: theme.textTheme.bodySmall?.copyWith(
              fontSize: 12,
              color: colors.muted,
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- warnings

/// What the server warns about, in a yellow box; with more panels while the
/// panels already owned were off out of habit, the way to turn them on.
class _Warnings extends StatelessWidget {
  const _Warnings({required this.answer, required this.controller});

  final WhatIfAnswer answer;
  final WhatIfController controller;

  @override
  Widget build(BuildContext context) {
    if (answer.warnings.isEmpty) {
      return const SizedBox.shrink();
    }
    final colors = SunRestColors.of(context);
    final theme = Theme.of(context);
    final offer = whatIfPanelsOffer(answer);
    return Container(
      key: const ValueKey('whatif-warnings'),
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.fromLTRB(12, 12, 14, 12),
      decoration: BoxDecoration(
        color: colors.warnSoft,
        border: Border.all(color: colors.warnBorder),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(
              Icons.warning_amber_rounded,
              size: 20,
              color: colors.warn,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (i, text) in answer.warnings.indexed) ...[
                  if (i > 0) const SizedBox(height: 6),
                  Text(
                    text,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontSize: 13.5,
                      height: 1.5,
                      color: colors.warn,
                    ),
                  ),
                ],
                if (offer != null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      key: const ValueKey('whatif-panels-on'),
                      onPressed: () => controller.setPanelsConnected(true),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(48, 48),
                        padding: EdgeInsets.zero,
                        alignment: Alignment.centerLeft,
                      ),
                      child: Text(offer, textAlign: TextAlign.left),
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

// ----------------------------------------------------------------- sources

/// "De onde vêm esses números": the confidence, what the account assumed and
/// that it is an estimate. Folded.
class _Sources extends StatelessWidget {
  const _Sources({required this.answer});

  final WhatIfAnswer? answer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = SunRestColors.of(context);
    final a = answer;
    final body = theme.textTheme.bodyMedium?.copyWith(
      fontSize: 13.5,
      height: 1.5,
      color: colors.muted,
    );
    final children = <Widget>[
      if (a == null)
        Text('Os números aparecem quando a simulação carregar.', style: body)
      else ...[
        if (a.confidenceTitle != null)
          Text(
            a.confidenceTitle!,
            style: body?.copyWith(
              fontWeight: FontWeight.w700,
              color: colors.ink,
            ),
          ),
        if (a.confidenceSentence != null)
          Text(a.confidenceSentence!, style: body),
        for (final text in a.assumptions)
          Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.only(top: 9),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: colors.rule)),
            ),
            child: Text(text, style: body?.copyWith(color: colors.ink)),
          ),
        const SizedBox(height: 8),
        Text(
          'É uma estimativa, não uma previsão exata. Nada aqui altera o equipamento nem o seu cadastro.',
          style: body?.copyWith(fontSize: 12.5),
        ),
      ],
    ];
    return Container(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: colors.rule)),
      ),
      child: Theme(
        data: theme.copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          key: const ValueKey('whatif-sources'),
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(bottom: 4),
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          shape: const Border(),
          collapsedShape: const Border(),
          title: Text(
            'De onde vêm esses números',
            style: theme.textTheme.titleSmall?.copyWith(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: colors.ink,
            ),
          ),
          children: children,
        ),
      ),
    );
  }
}
