import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/app_widgets.dart';
import '../common/inverter_picker.dart';
import '../day/day_style.dart';
import 'solar_outlook_charts.dart';
import 'solar_outlook_models.dart';
import 'solar_outlook_provider.dart';

/// "Previsão": the sun of the next days, what it means for each inverter's
/// panels and battery if the grid falls, and generator advice. The sentences
/// and the numbers come from the server; here they are only drawn.
class SolarOutlookView extends ConsumerStatefulWidget {
  const SolarOutlookView({required this.plantId, super.key});

  final int plantId;

  @override
  ConsumerState<SolarOutlookView> createState() => _SolarOutlookViewState();
}

class _SolarOutlookViewState extends ConsumerState<SolarOutlookView> {
  int _day = 0;
  int? _inverterId;
  int? _skyCursor;
  int? _genCursor;

  void _refresh() => ref.invalidate(solarOutlookProvider(widget.plantId));

  @override
  void didUpdateWidget(SolarOutlookView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.plantId != widget.plantId) {
      _day = 0;
      _inverterId = null;
      _skyCursor = null;
      _genCursor = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final result = ref.watch(solarOutlookProvider(widget.plantId));
    return result.when(
      loading: () => Column(
        key: const ValueKey('outlook-loading'),
        children: [
          const _OutlookHeader(),
          const SizedBox(height: 8),
          Semantics(
            label: 'Carregando a previsão',
            child: const LoadingPanel(),
          ),
        ],
      ),
      error: (error, stackTrace) => ErrorPanel(error: error, onRetry: _refresh),
      data: (outlook) => _content(context, outlook),
    );
  }

  Widget _content(BuildContext context, SolarOutlook outlook) {
    if (outlook.status == OutlookStatus.noLocation) {
      return _NoLocation(message: outlook.message);
    }
    if (!outlook.hasForecast) {
      return _Unavailable(onRetry: _refresh);
    }
    final dayIndex = math.min(_day, outlook.days.length - 1);
    final day = outlook.days[dayIndex];
    final inverter = outlook.inverters.isEmpty
        ? null
        : outlook.inverters.firstWhere(
            (item) => item.id == _inverterId,
            orElse: () => outlook.inverters.first,
          );
    final gap = const SizedBox(height: 14);
    return Column(
      key: const ValueKey('outlook-content'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _OutlookHeader(outlook: outlook, onRefresh: _refresh),
        if (outlook.stale) ...[
          const SizedBox(height: 12),
          _Notice(
            icon: Icons.history_rounded,
            text: plainOutlookText(outlook.message),
            tone: _NoticeTone.warn,
          ),
        ],
        gap,
        if (outlook.now != null) ...[_NowCard(outlook: outlook), gap],
        _DaysCard(
          outlook: outlook,
          selected: dayIndex,
          onSelected: (index) => setState(() {
            _day = index;
            _skyCursor = null;
            _genCursor = null;
          }),
        ),
        gap,
        _SkyCurveCard(
          outlook: outlook,
          day: day,
          isToday: dayIndex == 0,
          cursor: _skyCursor,
          onCursor: (hour) => setState(() => _skyCursor = hour),
        ),
        gap,
        Padding(
          padding: const EdgeInsets.only(top: 6, bottom: 10),
          child: Text(
            'POR INVERSOR',
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              letterSpacing: 2,
              fontWeight: FontWeight.w800,
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
        ),
        if (inverter == null)
          const EmptyPanel(
            title: 'Nenhum inversor nesta planta',
            message:
                'Cadastre um inversor para ver quanto os painéis devem gerar e '
                'quanto a bateria aguenta.',
          )
        else ...[
          if (outlook.inverters.length > 1)
            InverterPicker(
              keyPrefix: 'outlook',
              semanticsLabel: 'Escolha o inversor',
              inverters: [
                for (final item in outlook.inverters)
                  (id: item.id, name: item.name),
              ],
              inverterId: inverter.id,
              onChanged: (id) => setState(() {
                _inverterId = id ?? _inverterId;
                _genCursor = null;
              }),
            )
          else
            Center(
              child: Text(
                inverter.name,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          gap,
          _PanelsCard(
            outlook: outlook,
            inverter: inverter,
            dayIndex: dayIndex,
            cursor: _genCursor,
            onCursor: (hour) => setState(() => _genCursor = hour),
          ),
          gap,
          _OutageCard(outlook: outlook, inverter: inverter),
          if (inverter.outage.available &&
              inverter.outage.generator != null) ...[
            gap,
            _GeneratorCard(inverter: inverter),
          ],
        ],
        ..._advisories(context, outlook, inverter),
        gap,
        _OutlookOrigin(outlook: outlook, inverter: inverter),
      ],
    );
  }

  List<Widget> _advisories(
    BuildContext context,
    SolarOutlook outlook,
    OutlookInverter? inverter,
  ) {
    final own = (inverter?.advisories ?? const <OutlookAdvisory>[])
        .where(
          (a) => a.code != 'outage_outlook' && a.code != 'reduce_consumption',
        )
        .toList();
    final ownCodes = own.map((a) => a.code).toSet();
    final plant = outlook.advisories.where(
      (a) =>
          !(a.code == 'weak_sun_today' &&
              ownCodes.contains('low_generation_today')) &&
          !(a.code == 'weak_sun_tomorrow' &&
              ownCodes.contains('low_generation_tomorrow')),
    );
    const rank = {'critical': 0, 'warning': 1, 'info': 2};
    final list = [
      ...plant,
      ...own,
    ]..sort((a, b) => (rank[a.severity] ?? 2).compareTo(rank[b.severity] ?? 2));
    if (list.isEmpty) {
      return const [];
    }
    final theme = Theme.of(context);
    return [
      const SizedBox(height: 14),
      ReportCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Avisos', style: theme.textTheme.titleMedium),
            for (final item in list) ...[
              const SizedBox(height: 12),
              _AdvisoryRow(advisory: item),
            ],
          ],
        ),
      ),
    ];
  }
}

// ------------------------------------------------------------------ header

class _OutlookHeader extends StatelessWidget {
  const _OutlookHeader({this.outlook, this.onRefresh});

  final SolarOutlook? outlook;
  final VoidCallback? onRefresh;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final updated = outlook?.updatedAt;
    final clock = updated == null || outlook == null
        ? null
        : clockText(
            updated.millisecondsSinceEpoch / 1000,
            outlook!.generatedOffsetMinutes,
          );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(
                  'Previsão de sol',
                  style: theme.textTheme.titleLarge,
                ),
              ),
              if (outlook?.stale == true)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: StatusBadge(
                    label: clock == null
                        ? 'previsão desatualizada'
                        : 'previsão de $clock, desatualizada',
                    color: AppTheme.orange,
                  ),
                )
              else if (clock != null)
                Text(
                  'Atualizada às $clock',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ),
        if (onRefresh != null)
          IconButton(
            key: const ValueKey('outlook-refresh'),
            tooltip: 'Atualizar a previsão',
            onPressed: onRefresh,
            icon: const Icon(Icons.refresh_rounded),
          ),
      ],
    );
  }
}

// ------------------------------------------------------------------ pieces

enum _NoticeTone { info, warn, good, bad }

class _Notice extends StatelessWidget {
  const _Notice({
    required this.icon,
    required this.text,
    this.title,
    this.tone = _NoticeTone.info,
  });

  final IconData icon;
  final String text;
  final String? title;
  final _NoticeTone tone;

  @override
  Widget build(BuildContext context) {
    final palette = ReportPalette.of(context);
    final scheme = Theme.of(context).colorScheme;
    final (color, ink) = switch (tone) {
      _NoticeTone.warn => (palette.sun, palette.sunInk),
      _NoticeTone.good => (palette.grid, palette.gridInk),
      _NoticeTone.bad => (palette.absent, palette.absentInk),
      _NoticeTone.info => (scheme.outline, scheme.onSurfaceVariant),
    };
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: ink),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (title != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Text(
                      title!,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: ink,
                        fontSize: 14.5,
                      ),
                    ),
                  ),
                Text(
                  text,
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(color: scheme.onSurface),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _NoLocation extends StatelessWidget {
  const _NoLocation({this.message});

  final String? message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      key: const ValueKey('outlook-no-location'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _OutlookHeader(),
        const SizedBox(height: 14),
        ReportCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.location_off_outlined,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(height: 12),
              Text(
                'Falta o local da planta',
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 6),
              Text(
                plainOutlookText(
                  message ??
                      'Esta planta ainda não tem localização cadastrada. '
                          'Informe o local da planta em Sistema para ver a previsão de sol.',
                ),
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 14),
              OutlinedButton.icon(
                key: const ValueKey('outlook-open-system'),
                onPressed: () => GoRouter.maybeOf(context)?.go('/system'),
                icon: const Icon(Icons.settings_outlined),
                label: const Text('Abrir Sistema'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Unavailable extends StatelessWidget {
  const _Unavailable({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      key: const ValueKey('outlook-unavailable'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _OutlookHeader(),
        const SizedBox(height: 14),
        ReportCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.cloud_off_rounded, color: AppTheme.orange),
              const SizedBox(height: 12),
              Text(
                'Previsão indisponível agora',
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 6),
              Text(
                'Não consegui buscar a previsão do tempo agora. Isso costuma '
                'passar em alguns minutos.',
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 14),
              OutlinedButton.icon(
                key: const ValueKey('outlook-retry'),
                onPressed: onRetry,
                icon: const Icon(Icons.refresh),
                label: const Text('Tentar novamente'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The moment of the forecast as a wall clock: hour of the day (0..23.99).
double _localHour(SolarOutlook outlook) {
  final moment = (outlook.generatedAt ?? DateTime.now()).toUtc().add(
    Duration(minutes: outlook.generatedOffsetMinutes),
  );
  return moment.hour + moment.minute / 60;
}

String _sunWord(double wattsPerSquareMeter) {
  if (wattsPerSquareMeter < 20) {
    return 'Sem sol';
  }
  if (wattsPerSquareMeter < 250) {
    return 'Sol fraco';
  }
  if (wattsPerSquareMeter < 600) {
    return 'Sol médio';
  }
  return 'Sol forte';
}

/// "Agora": what the sky is doing.
class _NowCard extends StatelessWidget {
  const _NowCard({required this.outlook});

  final SolarOutlook outlook;

  @override
  Widget build(BuildContext context) {
    final now = outlook.now!;
    final sky = now.sky;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final palette = ReportPalette.of(context);
    final night = !now.isDay || sky?.code == 'night';
    final kind = night
        ? SkyKind.night
        : sky != null
        ? skyKindOf(sky.code)
        : (now.irradiance ?? 0) >= 600
        ? SkyKind.clear
        : (now.irradiance ?? 0) >= 250
        ? SkyKind.partly
        : SkyKind.cloudy;
    // With the sky of the server its own label is the title ("Noite"). An
    // answer without it (an old one in the cache) says "É noite" at night, as
    // the website does, whatever the old label was.
    final title = sky?.label ?? (night ? 'É noite' : (now.label ?? 'Agora'));
    String? text = sky?.text;
    if (night) {
      final today = outlook.days.first;
      final rise = clockFraction(today.sunrise);
      final before = rise != null && _localHour(outlook) / 24 < rise;
      final next = before
          ? today
          : (outlook.days.length > 1 ? outlook.days[1] : null);
      if (next?.sunrise != null) {
        text =
            'O sol nasce ${before ? 'hoje' : 'amanhã'} às ${next!.sunrise}. '
            'Os painéis só voltam a gerar depois disso.';
      }
    }
    final strength = !night && now.label != null && now.label != title
        ? now.label
        : null;
    return ReportCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SkyIcon(kind: kind, size: 58),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'AGORA',
                  style: theme.textTheme.labelSmall?.copyWith(
                    letterSpacing: 1.6,
                    fontWeight: FontWeight.w800,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  title,
                  style: theme.textTheme.titleLarge?.copyWith(height: 1.2),
                ),
                if (text != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    text,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
                if (strength != null || now.temperatureC != null) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      if (strength != null)
                        ReportChip(
                          text: strength,
                          color: palette.sun,
                          ink: palette.sunInk,
                          icon: Icons.wb_sunny_rounded,
                        ),
                      if (now.temperatureC != null)
                        ReportChip(
                          text: '${oneDecimalText(now.temperatureC!)} °C',
                          icon: Icons.thermostat_rounded,
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The next days: sky, share of a day of sun in a bar, chance of rain.
class _DaysCard extends StatelessWidget {
  const _DaysCard({
    required this.outlook,
    required this.selected,
    required this.onSelected,
  });

  final SolarOutlook outlook;
  final int selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ReportCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Próximos dias', style: theme.textTheme.titleMedium),
          const SizedBox(height: 3),
          Text(
            'Toque em um dia para ver o sol hora a hora.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < outlook.days.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            _DayRow(
              day: outlook.days[i],
              selected: i == selected,
              onTap: () => onSelected(i),
            ),
          ],
        ],
      ),
    );
  }
}

/// Color of the sky chip: gold for sun, blue for rain, neutral for clouds
/// (and for codes this app does not know).
(Color, Color) _skyTone(
  String code,
  ReportPalette palette,
  ColorScheme scheme,
) => switch (code) {
  'clear' || 'partly' => (palette.sun, palette.sunInk),
  'rain' => (palette.rain, palette.rain),
  _ => (scheme.outline, scheme.onSurfaceVariant),
};

class _DayRow extends StatelessWidget {
  const _DayRow({
    required this.day,
    required this.selected,
    required this.onTap,
  });

  final OutlookDay day;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final palette = ReportPalette.of(context);
    final sky = day.sky;
    final percent = day.sunPercent.clamp(0, 100);
    final rainy = day.rainChance >= 60;
    final label =
        '${day.label}${sky == null ? '' : ', ${sky.label}'}: '
        '$percent% de um dia de sol, chance de chuva ${day.rainChance}%';
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: selected
            ? scheme.primary.withValues(alpha: 0.07)
            : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(
            color: selected ? scheme.primary : scheme.outlineVariant,
            width: selected ? 1.6 : 1,
          ),
        ),
        child: InkWell(
          key: ValueKey('outlook-day-${day.date}'),
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 14, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                SkyIcon(kind: skyKindOfDay(day), size: 46),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(day.label, style: theme.textTheme.titleMedium),
                          if (sky != null)
                            ReportChip(
                              text: sky.label,
                              color: _skyTone(sky.code, palette, scheme).$1,
                              ink: _skyTone(sky.code, palette, scheme).$2,
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: Stack(
                          children: [
                            Container(
                              height: 10,
                              color: scheme.surfaceContainerHighest,
                            ),
                            FractionallySizedBox(
                              widthFactor: percent / 100,
                              child: Container(
                                height: 10,
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: [
                                      palette.sun.withValues(alpha: 0.7),
                                      palette.sun,
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: '$percent%',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                color: palette.sunInk,
                              ),
                            ),
                            const TextSpan(text: ' de um dia de sol'),
                          ],
                        ),
                        style: theme.textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          Icon(
                            Icons.water_drop_outlined,
                            size: 15,
                            color: rainy
                                ? palette.rain
                                : scheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              'Chance de chuva: ${day.rainChance}%',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: rainy
                                    ? palette.rain
                                    : scheme.onSurfaceVariant,
                                fontWeight: rainy ? FontWeight.w700 : null,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The hour chosen on a curve: "11:00 agora" and chips.
class _HourBox extends StatelessWidget {
  const _HourBox({required this.hour, required this.tag, required this.chips});

  final int hour;
  final String? tag;
  final List<Widget> chips;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      key: const ValueKey('outlook-instant'),
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(
          alpha: theme.brightness == Brightness.dark ? 0.4 : 0.55,
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                '${hour.toString().padLeft(2, '0')}:00',
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.4,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              if (tag != null) ...[
                const SizedBox(width: 8),
                Text(
                  tag!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 9),
          Wrap(spacing: 8, runSpacing: 6, children: chips),
        ],
      ),
    );
  }
}

/// Sun hour by hour of the chosen day.
class _SkyCurveCard extends StatelessWidget {
  const _SkyCurveCard({
    required this.outlook,
    required this.day,
    required this.isToday,
    required this.cursor,
    required this.onCursor,
  });

  final SolarOutlook outlook;
  final OutlookDay day;
  final bool isToday;
  final int? cursor;
  final ValueChanged<int> onCursor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final palette = ReportPalette.of(context);
    if (!day.hasCurve) {
      return const SizedBox.shrink();
    }
    final values = [for (final hour in day.hourly.take(24)) hour.irradiance];
    var peakAll = 0.0;
    for (final d in outlook.days) {
      for (final hour in d.hourly) {
        peakAll = math.max(peakAll, hour.irradiance);
      }
    }
    final maxValue = math.max(800.0, (peakAll * 1.05 / 200).ceil() * 200.0);
    final peakIndex = values.indexOf(values.reduce(math.max));
    final nowHour = _localHour(outlook);
    final shown = cursor ?? (isToday ? nowHour.floor() : peakIndex);
    final tag = isToday && shown == nowHour.floor()
        ? 'agora'
        : shown == peakIndex && values[peakIndex] > 0
        ? 'hora de mais sol'
        : null;
    final rain = day.hourly[shown].rainChance;
    final watts = values[shown];
    return ReportCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Sol hora a hora · ${day.label}',
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 3),
          if (day.sky?.text != null) ...[
            Text(day.sky!.text!, style: theme.textTheme.bodyMedium),
            const SizedBox(height: 4),
          ],
          Text(
            'Quanto mais alta a curva, mais sol e mais energia dos painéis. '
            'A parte sombreada é a noite.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          HourlyCurve(
            values: values,
            maxValue: maxValue,
            cursor: shown,
            cursorLine: cursor != null,
            onCursor: onCursor,
            sunrise: day.sunrise,
            sunset: day.sunset,
            guides: const [(250, 'médio'), (600, 'forte')],
            nowFraction: isToday ? nowHour / 24 : null,
            semanticsLabel:
                'Força do sol hora a hora, ${day.label}. '
                '${day.sky?.label ?? ''}${day.sunrise == null ? '' : ' O sol nasce às ${day.sunrise} e se põe às ${day.sunset}.'}',
            semanticsValue:
                '${shown.toString().padLeft(2, '0')}:00: ${_sunWord(watts).toLowerCase()}, '
                'chance de chuva $rain%',
          ),
          const SizedBox(height: 4),
          _HourBox(
            hour: shown,
            tag: tag,
            chips: [
              ReportChip(
                text: _sunWord(watts),
                color: watts >= 20 ? palette.sun : null,
                ink: watts >= 20 ? palette.sunInk : null,
              ),
              ReportChip(
                text: 'Chance de chuva',
                value: '$rain%',
                color: rain >= 50 ? palette.rain : null,
                ink: rain >= 50 ? palette.rain : null,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CompareRow extends StatelessWidget {
  const _CompareRow({
    required this.label,
    required this.value,
    required this.fraction,
    required this.color,
  });

  final String label;
  final String value;
  final double fraction;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(label, style: theme.textTheme.bodyMedium)),
              Text(
                value,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: Stack(
              children: [
                Container(
                  height: 10,
                  color: theme.colorScheme.surfaceContainerHighest,
                ),
                FractionallySizedBox(
                  widthFactor: fraction.clamp(0.0, 1.0),
                  child: Container(height: 10, color: color),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// How much the panels of the inverter should generate on the chosen day.
class _PanelsCard extends StatelessWidget {
  const _PanelsCard({
    required this.outlook,
    required this.inverter,
    required this.dayIndex,
    required this.cursor,
    required this.onCursor,
  });

  final SolarOutlook outlook;
  final OutlookInverter inverter;
  final int dayIndex;
  final int? cursor;
  final ValueChanged<int> onCursor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final palette = ReportPalette.of(context);
    if (!inverter.hasPanels) {
      return ReportCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Painéis do ${inverter.name}',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            const _Notice(
              icon: Icons.info_outline_rounded,
              title: 'Este inversor não tem painéis cadastrados',
              text:
                  'Por isso não dá para prever quanto ele vai gerar. Cadastre os '
                  'painéis dele em Sistema para ver a previsão de geração.',
            ),
          ],
        ),
      );
    }
    final expected = dayIndex < inverter.expected.length
        ? inverter.expected[dayIndex]
        : null;
    if (expected == null || !expected.hasCurve) {
      return const SizedBox.shrink();
    }
    final day = outlook.days[dayIndex];
    const whens = ['hoje', 'amanhã', 'depois de amanhã'];
    final when = dayIndex < whens.length
        ? whens[dayIndex]
        : expected.label.toLowerCase();
    final typical = inverter.typicalConsumptionKwh;
    final top = [
      expected.kwh,
      expected.clearDayKwh,
      typical ?? 0.0,
      0.1,
    ].reduce(math.max);
    final isToday = dayIndex == 0;
    final nowHour = _localHour(outlook);
    final peak = expected.hourlyW.reduce(math.max);
    final peakIndex = expected.hourlyW.indexOf(peak);
    final shown = cursor ?? (isToday ? nowHour.floor() : peakIndex);
    final tag = isToday && shown == nowHour.floor()
        ? 'agora'
        : shown == peakIndex && peak > 0
        ? 'hora de mais geração'
        : null;
    final hourWatts = expected.hourlyW[shown];
    final sunWatts = day.hasCurve ? day.hourly[shown].irradiance : 0.0;
    Widget verdict = const SizedBox.shrink();
    if (typical != null && typical > 0) {
      final share = expected.kwh / typical * 100;
      verdict = Padding(
        padding: const EdgeInsets.only(top: 12),
        child: share >= 100
            ? Text.rich(
                TextSpan(
                  children: [
                    const TextSpan(text: 'Isso '),
                    const TextSpan(
                      text: 'cobre o gasto de um dia',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                    TextSpan(
                      text:
                          ' deste inversor (sobra cerca de ${kwhText(expected.kwh - typical)}).',
                    ),
                  ],
                ),
                style: theme.textTheme.bodyMedium,
              )
            : Text.rich(
                TextSpan(
                  children: [
                    const TextSpan(text: 'Isso cobre cerca de '),
                    TextSpan(
                      text: '${share.round()}%',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    const TextSpan(
                      text: ' do que ele costuma gastar em um dia.',
                    ),
                  ],
                ),
                style: theme.textTheme.bodyMedium,
              ),
      );
    }
    final panelsNotice = switch (inverter.panelsConnection) {
      'manual' => _Notice(
        icon: Icons.warning_amber_rounded,
        tone: _NoticeTone.warn,
        title: 'Painéis ainda não ligados a este inversor',
        text: plainOutlookText(
          inverter.panelsNote ??
              'A previsão vale se você ligar os painéis no inversor.',
        ),
      ),
      'connected' => _Notice(
        icon: Icons.check_circle_outline_rounded,
        tone: _NoticeTone.good,
        text: plainOutlookText(
          inverter.panelsNote ??
              'Os painéis estão ligados a este inversor agora.',
        ),
      ),
      _ => null,
    };
    return ReportCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Painéis do ${inverter.name}',
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 10),
          Text(
            'Os painéis devem gerar cerca de',
            style: theme.textTheme.bodyLarge?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 2),
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: kwhNumber(expected.kwh, compact: true),
                  style: TextStyle(
                    fontSize: 38,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -1.2,
                    height: 1.1,
                    color: scheme.onSurface,
                  ),
                ),
                TextSpan(
                  text: ' kWh',
                  style: TextStyle(
                    fontSize: 17,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                TextSpan(
                  text: ' $when',
                  style: TextStyle(fontSize: 17, color: scheme.onSurface),
                ),
              ],
            ),
          ),
          if (isToday && expected.remainingKwh != null) ...[
            const SizedBox(height: 4),
            Text(
              'Faltam cerca de ${kwhText(expected.remainingKwh)} para gerar até o fim do dia.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
          if (panelsNotice != null) ...[
            const SizedBox(height: 12),
            panelsNotice,
          ],
          const SizedBox(height: 6),
          _CompareRow(
            label: 'Previsto para $when',
            value: kwhText(expected.kwh, compact: true),
            fraction: expected.kwh / top,
            color: palette.sun,
          ),
          _CompareRow(
            label: 'Num dia de sol',
            value: kwhText(expected.clearDayKwh, compact: true),
            fraction: expected.clearDayKwh / top,
            color: palette.sun.withValues(alpha: 0.4),
          ),
          if (typical != null && typical > 0)
            _CompareRow(
              label: 'Consumo típico por dia',
              value: kwhText(typical, compact: true),
              fraction: typical / top,
              color: palette.home,
            ),
          verdict,
          const SizedBox(height: 18),
          Text(
            'Geração esperada hora a hora',
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          HourlyCurve(
            values: expected.hourlyW,
            maxValue: niceMaxGeneration(peak),
            cursor: shown,
            cursorLine: cursor != null,
            onCursor: onCursor,
            sunrise: day.sunrise,
            sunset: day.sunset,
            nowFraction: isToday ? nowHour / 24 : null,
            height: 150,
            semanticsLabel:
                'Geração esperada dos painéis de ${inverter.name}, hora a hora, '
                '$when. Total de cerca de ${kwhText(expected.kwh, compact: true)}.',
            semanticsValue:
                '${shown.toString().padLeft(2, '0')}:00: '
                '${hourWatts > 0 ? 'cerca de ${approxWattsText(hourWatts)}' : 'sem geração'}',
          ),
          const SizedBox(height: 4),
          _HourBox(
            hour: shown,
            tag: tag,
            chips: [
              hourWatts > 0
                  ? ReportChip(
                      text: 'Geração: cerca de',
                      value: approxWattsText(hourWatts),
                      color: palette.sun,
                      ink: palette.sunInk,
                    )
                  : const ReportChip(text: 'Sem geração'),
              ReportChip(text: _sunWord(sunWatts)),
            ],
          ),
        ],
      ),
    );
  }
}

int? _minutesOf(String? label, double? hours) {
  final text = label ?? '';
  final h = RegExp(r'(\d+)\s*h').firstMatch(text);
  final m = RegExp(r'(\d+)\s*min').firstMatch(text);
  if (h != null || m != null) {
    return (h == null ? 0 : int.parse(h.group(1)!) * 60) +
        (m == null ? 0 : int.parse(m.group(1)!));
  }
  return hours == null ? null : (hours * 60).round();
}

/// "Se a rede cair agora": how long the battery lasts alone, and with the
/// forecast sun, over the next 48 hours.
class _OutageCard extends StatelessWidget {
  const _OutageCard({required this.outlook, required this.inverter});

  final SolarOutlook outlook;
  final OutlookInverter inverter;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final palette = ReportPalette.of(context);
    final out = inverter.outage;
    if (!out.available) {
      return ReportCard(
        key: const ValueKey('outlook-outage'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Se a rede cair agora', style: theme.textTheme.titleMedium),
            const SizedBox(height: 12),
            _Notice(
              icon: Icons.info_outline_rounded,
              text: plainOutlookText(
                out.message ?? 'Ainda não dá para calcular quanto a bateria deste inversor aguenta.',
              ),
            ),
          ],
        ),
      );
    }
    final timeline = OutageTimeline.of(outlook);
    final start = timeline.start;
    final down = out.gridDownNow;

    // Only with the battery.
    String bigA;
    String smallA;
    double fillA;
    final minutesA = _minutesOf(out.runtimeNoSunLabel, out.runtimeHoursNoSun);
    if (out.runtimeBeyondHorizon) {
      final horizon = RegExp(r'(\d+)').firstMatch(out.runtimeNoSunLabel ?? '');
      final hours = horizon == null ? 36 : int.parse(horizon.group(1)!);
      bigA = 'mais de $hours h';
      smallA = 'a bateria passa disso sem sol';
      fillA = (hours / 48).clamp(0.0, 1.0);
    } else if (minutesA == null || minutesA <= 1) {
      bigA = 'já no limite';
      smallA = 'a bateria está na reserva';
      fillA = 0;
    } else {
      final end = start.add(Duration(minutes: minutesA));
      bigA = 'cerca de ${approxDurationText(minutesA / 60)}';
      smallA = 'até ~${timeline.whenLabel(end)}';
      fillA = timeline.fractionOf(end);
    }

    // With the forecast sun.
    String? bigB;
    String? smallB;
    double? fillB;
    var holds = false;
    if (inverter.hasPanels) {
      final empty = out.batteryEmptyAt;
      if (empty != null) {
        final hours = empty.difference(start).inMinutes / 60;
        bigB = 'até ${timeline.whenLabel(empty)}';
        smallB = 'cerca de ${approxDurationText(hours)}';
        fillB = timeline.fractionOf(empty);
      } else {
        holds = true;
        bigB = 'aguenta os 2 dias';
        smallB = out.dependsOnPanels
            ? 'se você ligar os painéis no inversor'
            : 'o sol previsto recarrega a bateria';
        fillB = 1;
      }
    }

    final load = out.loadW == null
        ? ''
        : ' · consumo ${out.basis == 'current' ? 'de agora' : 'médio considerado'}: '
              'cerca de ${approxWattsText(out.loadW!)}';
    final sub = out.batteryPercent == null
        ? ''
        : 'Bateria em ${percentText(out.batteryPercent!)} agora$load.';
    final goneAny = fillA < 0.995 || (fillB != null && fillB < 0.995);
    final summary = [
      'Só com a bateria: $bigA, $smallA.',
      if (bigB != null) 'Com o sol previsto: $bigB, $smallB.',
    ].join(' ');
    final d24 = out.deficitKwh24h;
    final d48 = out.deficitKwh48h;
    String? deficit;
    if (d48 >= 0.1 || d24 >= 0.1) {
      final worst = d24 >= 0.1
          ? 'Faltariam cerca de ${kwhText(d24)} nas próximas 24 h'
                '${d48 > d24 + 0.05 ? ' e ${kwhText(d48)} em 2 dias' : ''}.'
          : 'Faltariam cerca de ${kwhText(d48)} em 2 dias.';
      deficit =
          '$worst${inverter.hasPanels ? ' Já contando com o sol previsto.' : ''}';
    }

    Widget bar(double fill, Color color, {bool label = true}) => SizedBox(
      height: 24,
      width: double.infinity,
      child: CustomPaint(
        painter: OutageBarPainter(
          nights: timeline.nights,
          fill: fill,
          fillColor: color,
          trackColor: scheme.surfaceContainerHighest.withValues(alpha: 0.7),
          nightColor: theme.brightness == Brightness.dark
              ? Colors.black.withValues(alpha: 0.4)
              : const Color(0xFF2B3A6B).withValues(alpha: 0.16),
          goneColor: palette.absent,
          markerColor: scheme.onSurface,
          textColor: palette.absentInk,
          textStyle: theme.textTheme.bodySmall ?? const TextStyle(),
          showGoneLabel: label,
        ),
      ),
    );

    Widget block(String title, String big, String small, Widget track) =>
        Padding(
          padding: const EdgeInsets.only(top: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                big,
                style: const TextStyle(
                  fontSize: 25,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.6,
                  height: 1.2,
                ),
              ),
              Text(small, style: theme.textTheme.bodyMedium),
              const SizedBox(height: 8),
              track,
            ],
          ),
        );

    return ReportCard(
      key: const ValueKey('outlook-outage'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  down ? 'A rede está fora agora' : 'Se a rede cair agora',
                  style: theme.textTheme.titleMedium,
                ),
              ),
              if (down)
                const StatusBadge(label: 'sem rede', color: AppTheme.orange),
            ],
          ),
          if (sub.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(
              sub,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
          const SizedBox(height: 12),
          Semantics(
            container: true,
            label: summary,
            child: ExcludeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    height: 38,
                    width: double.infinity,
                    child: CustomPaint(
                      painter: OutageAxisPainter(
                        timeline: timeline,
                        textColor: scheme.onSurfaceVariant,
                        strongColor: scheme.onSurface,
                        textStyle:
                            theme.textTheme.bodySmall ?? const TextStyle(),
                      ),
                    ),
                  ),
                  block(
                    'Só com a bateria',
                    bigA,
                    smallA,
                    bar(fillA, palette.battery),
                  ),
                  if (bigB != null && smallB != null && fillB != null)
                    block(
                      'Com o sol previsto',
                      bigB,
                      smallB,
                      bar(fillB, holds ? palette.charging : palette.sun),
                    )
                  else
                    Padding(
                      padding: const EdgeInsets.only(top: 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Com o sol previsto',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Este inversor não tem painéis cadastrados, então a '
                            'conta não conta com o sol: só a bateria sustenta a '
                            'casa até a rede voltar.',
                            style: theme.textTheme.bodyMedium,
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 14,
            runSpacing: 4,
            children: [
              _MiniLegend(
                color: theme.brightness == Brightness.dark
                    ? Colors.black
                    : const Color(0xFF2B3A6B),
                label: 'noite',
              ),
              if (goneAny)
                _MiniLegend(color: palette.absent, label: 'sem energia'),
            ],
          ),
          if (deficit != null) ...[
            const SizedBox(height: 12),
            _Notice(
              icon: Icons.warning_amber_rounded,
              text: deficit,
              tone: d24 >= 0.1 ? _NoticeTone.bad : _NoticeTone.warn,
            ),
          ],
          if (out.reduceToW != null) ...[
            const SizedBox(height: 10),
            _Notice(
              icon: Icons.lightbulb_outline_rounded,
              tone: _NoticeTone.good,
              title: 'Dá para economizar',
              text:
                  'Baixando o consumo para cerca de ${approxWattsText(out.reduceToW!)}, '
                  'a bateria chega até o sol voltar.',
            ),
          ],
          const SizedBox(height: 10),
          Text(
            'Mostra as próximas 48 horas a partir de agora, só para ${inverter.name}.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniLegend extends StatelessWidget {
  const _MiniLegend({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 12,
        height: 12,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.7),
          border: Border.all(color: color),
          borderRadius: BorderRadius.circular(4),
        ),
      ),
      const SizedBox(width: 6),
      Text(
        label,
        style: Theme.of(context).textTheme.bodySmall
            ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
    ],
  );
}

/// Whether a generator is worth having, in three steps.
class _GeneratorCard extends StatelessWidget {
  const _GeneratorCard({required this.inverter});

  final OutlookInverter inverter;

  static const _steps = [
    ('none', 'Não precisa'),
    ('prepare', 'Vale deixar preparado'),
    ('recommended', 'Recomendado'),
  ];

  @override
  Widget build(BuildContext context) {
    final advice = inverter.outage.generator!;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final palette = ReportPalette.of(context);
    final level = _steps.any((s) => s.$1 == advice.level)
        ? advice.level
        : 'none';
    final (color, ink, icon) = switch (level) {
      'recommended' => (
        palette.absent,
        palette.absentInk,
        Icons.warning_amber_rounded,
      ),
      'prepare' => (
        palette.sun,
        palette.sunInk,
        Icons.electrical_services_rounded,
      ),
      _ => (palette.grid, palette.gridInk, Icons.check_circle_outline_rounded),
    };
    final power = advice.minPowerW;
    var text = plainOutlookText(advice.text);
    if (power != null) {
      text = text
          .replaceFirst(
            RegExp(
              r'\s*Um gerador de pelo menos [\d.\s]+W atende[^.]*\.',
              caseSensitive: false,
            ),
            '',
          )
          .trim();
    }
    final title = advice.levelLabel.isEmpty
        ? _steps.firstWhere((s) => s.$1 == level).$2
        : advice.levelLabel;
    return Semantics(
      container: true,
      label:
          'Gerador externo: $title. ${power == null ? '' : 'Um gerador de pelo menos ${wattsText(power)}. '}$text',
      child: ExcludeSemantics(
        child: ReportCard(
          key: const ValueKey('outlook-generator'),
          tint: color.withValues(alpha: 0.08),
          borderColor: color.withValues(alpha: 0.45),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(icon, color: ink),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'GERADOR EXTERNO',
                          style: theme.textTheme.labelSmall?.copyWith(
                            letterSpacing: 1.6,
                            fontWeight: FontWeight.w800,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        Text(
                          title,
                          style: theme.textTheme.titleLarge?.copyWith(
                            color: ink,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  for (final (key, label) in _steps)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              height: 5,
                              decoration: BoxDecoration(
                                color: key == level
                                    ? color
                                    : scheme.outlineVariant,
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              label,
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontWeight: key == level
                                    ? FontWeight.w800
                                    : FontWeight.w400,
                                color: key == level
                                    ? scheme.onSurface
                                    : scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
              if (power != null) ...[
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(13),
                  decoration: BoxDecoration(
                    color: scheme.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: scheme.outlineVariant),
                  ),
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: level == 'none'
                              ? 'Se um dia precisar: um gerador de pelo menos '
                              : 'Um gerador de pelo menos ',
                        ),
                        TextSpan(
                          text: wattsText(power),
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        TextSpan(
                          text:
                              ' atende o consumo normal deste inversor'
                              '${advice.typicalPeakW == null ? '' : ' (o consumo costuma chegar a ${approxWattsText(advice.typicalPeakW!)} nos horários de pico)'}.',
                        ),
                      ],
                    ),
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
              ],
              if (text.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(text, style: theme.textTheme.bodyMedium),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _AdvisoryRow extends StatelessWidget {
  const _AdvisoryRow({required this.advisory});

  final OutlookAdvisory advisory;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = ReportPalette.of(context);
    final (color, ink, icon, word) = switch (advisory.severity) {
      'critical' => (
        palette.absent,
        palette.absentInk,
        Icons.warning_amber_rounded,
        'Atenção',
      ),
      'warning' => (
        palette.sun,
        palette.sunInk,
        Icons.warning_amber_rounded,
        'Cuidado',
      ),
      _ => (
        theme.colorScheme.outline,
        theme.colorScheme.onSurfaceVariant,
        Icons.info_outline_rounded,
        '',
      ),
    };
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(11),
          ),
          child: Icon(icon, size: 19, color: ink),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: plainOutlookText(advisory.title),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    if (word.isNotEmpty)
                      TextSpan(
                        text: '  $word',
                        style: TextStyle(
                          color: ink,
                          fontWeight: FontWeight.w800,
                          fontSize: 12,
                        ),
                      ),
                  ],
                ),
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 2),
              Text(
                plainOutlookText(advisory.text),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _OutlookOrigin extends StatelessWidget {
  const _OutlookOrigin({required this.outlook, this.inverter});

  final SolarOutlook outlook;
  final OutlookInverter? inverter;

  @override
  Widget build(BuildContext context) {
    final name = inverter?.name;
    final basis = inverter?.outage.basisText;
    final calibration = inverter?.calibrationText;
    final clock = outlook.updatedAt == null
        ? null
        : clockText(
            outlook.updatedAt!.millisecondsSinceEpoch / 1000,
            outlook.generatedOffsetMinutes,
          );
    return ReportOrigin(
      children: [
        if (basis != null)
          ReportOriginNote(
            title: 'Autonomia e gerador${name == null ? '' : ' · $name'}',
            text: plainOutlookText(basis),
          ),
        if (calibration != null)
          ReportOriginNote(
            title: 'Geração dos painéis${name == null ? '' : ' · $name'}',
            text: plainOutlookText(calibration),
          ),
        ReportOriginNote(
          title: 'Previsão do tempo',
          text:
              'Fonte: ${outlook.sourceName ?? 'serviço de previsão do tempo'}. '
              '${outlook.sourceText != null ? plainOutlookText(outlook.sourceText) : 'Previsão para o local cadastrado da planta${clock == null ? '' : ', atualizada às $clock'}.'}',
        ),
        const ReportOriginNote(
          title: 'Quanto confiar',
          text:
              'Previsão de dia chuvoso erra mais: uma nuvem de chuva a mais ou a '
              'menos muda bastante a geração. Use como orientação, não como '
              'garantia.',
        ),
      ],
    );
  }
}
