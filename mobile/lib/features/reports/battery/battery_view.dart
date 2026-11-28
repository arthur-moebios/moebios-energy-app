import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/app_widgets.dart';
import '../common/inverter_picker.dart';
import '../day/day_style.dart';
import 'battery_view_cards.dart';
import 'battery_view_models.dart';
import 'battery_view_provider.dart';

/// The "Bateria" tab in charts: the level now, what happens if the grid falls,
/// the last hours, the outages of the month and the period without sun, one
/// inverter at a time. Every number and sentence comes from the server.
class BatteryView extends ConsumerStatefulWidget {
  const BatteryView({
    required this.plantId,
    required this.dayStartHour,
    required this.dayEndHour,
    super.key,
    this.inverterId,
    this.onInverterChanged,
    this.onOpenDay,
  });

  final int plantId;

  /// The solar window the period without sun starts from.
  final int dayStartHour;
  final int dayEndHour;

  /// The inverter chosen on the screen (the same one the rest of the tab
  /// uses); the first one with a battery when null or not in the answer.
  final int? inverterId;
  final ValueChanged<int>? onInverterChanged;

  /// Opens a day (yyyy-MM-dd) of an inverter in "Meu dia".
  final void Function(String date, int inverterId)? onOpenDay;

  @override
  ConsumerState<BatteryView> createState() => _BatteryViewState();
}

class _BatteryViewState extends ConsumerState<BatteryView> {
  int? _ownInverterId;
  String? _nightDate;
  String? _range;
  double? _outageCursor;
  double? _historyCursor;
  int? _nightCursor;
  final _stripDay = <int, String?>{};
  BatteryViewData? _last;
  Timer? _poll;
  int _tries = 0;

  BatteryViewQuery get _query =>
      (widget.plantId, widget.dayStartHour, widget.dayEndHour, _nightDate);

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(BatteryView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.plantId != widget.plantId) {
      _nightDate = null;
      _last = null;
      _ownInverterId = null;
      _resetCursors();
    } else if (oldWidget.dayStartHour != widget.dayStartHour ||
        oldWidget.dayEndHour != widget.dayEndHour) {
      _nightDate = null;
      _nightCursor = null;
    }
  }

  void _resetCursors() {
    _outageCursor = null;
    _historyCursor = null;
    _nightCursor = null;
  }

  void _refresh() {
    _tries = 0;
    ref.invalidate(batteryViewProvider(_query));
  }

  /// The server builds the slow blocks in the background: ask again in a few
  /// seconds while any of them is still loading.
  void _schedulePoll(BatteryViewData data) {
    _poll?.cancel();
    if (!data.loading || _tries >= 24) {
      _tries = 0;
      return;
    }
    _poll = Timer(Duration(milliseconds: _tries < 4 ? 2500 : 6000), () {
      if (!mounted) {
        return;
      }
      _tries++;
      ref.invalidate(batteryViewProvider(_query));
    });
  }

  @override
  Widget build(BuildContext context) {
    final result = ref.watch(batteryViewProvider(_query));
    return result.when(
      loading: () {
        final last = _last;
        if (last != null && last.status == BatteryViewStatus.ok) {
          // Walking to another night: keep the page, dim the answer.
          return _content(context, last, busy: true);
        }
        return Column(
          key: const ValueKey('battery-loading'),
          children: [
            const SizedBox(height: 8),
            Semantics(
              label: 'Carregando a bateria',
              child: const LoadingPanel(),
            ),
          ],
        );
      },
      error: (error, stackTrace) => ErrorPanel(error: error, onRetry: _refresh),
      data: (data) {
        _last = data;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            _schedulePoll(data);
          }
        });
        return _content(context, data);
      },
    );
  }

  Widget _content(
    BuildContext context,
    BatteryViewData data, {
    bool busy = false,
  }) {
    final theme = Theme.of(context);
    if (data.status == BatteryViewStatus.noBattery) {
      return ReportCard(
        key: const ValueKey('battery-no-battery'),
        child: Column(
          children: [
            Icon(
              Icons.battery_unknown_rounded,
              size: 38,
              color: BatteryStateColors.muted(context),
            ),
            const SizedBox(height: 12),
            Text(
              'Esta planta não tem bateria para mostrar',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 6),
            Text(
              data.message ??
                  'Nenhum inversor desta planta tem bateria cadastrada.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      );
    }
    if (data.status != BatteryViewStatus.ok || data.inverters.isEmpty) {
      return ReportCard(
        key: const ValueKey('battery-unavailable'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.cloud_off_rounded),
            const SizedBox(height: 10),
            Text(
              'Não foi possível montar a bateria',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 5),
            Text(
              data.message ?? 'Tente de novo em instantes.',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _refresh,
              icon: const Icon(Icons.refresh),
              label: const Text('Tentar novamente'),
            ),
          ],
        ),
      );
    }
    final wanted = widget.inverterId ?? _ownInverterId;
    final inverter = data.inverters.firstWhere(
      (item) => item.id == wanted,
      orElse: () => data.inverters.first,
    );
    final now = data.nowEpoch;
    final offset = data.offsetMinutes;
    const gap = SizedBox(height: 14);
    return Opacity(
      opacity: busy ? 0.6 : 1,
      child: Column(
        key: ValueKey('battery-content-${inverter.id}'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: BatteryLiveChip(inverter: inverter),
                ),
              ),
              IconButton(
                key: const ValueKey('battery-refresh'),
                tooltip: 'Atualizar',
                onPressed: busy ? null : _refresh,
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          if (data.inverters.length > 1) ...[
            const SizedBox(height: 6),
            InverterPicker(
              keyPrefix: 'battery',
              semanticsLabel: 'Escolha o inversor',
              inverters: [
                for (final item in data.inverters)
                  (id: item.id, name: item.name),
              ],
              inverterId: inverter.id,
              onChanged: (id) {
                if (id == null) {
                  return;
                }
                setState(() {
                  _ownInverterId = id;
                  _resetCursors();
                });
                widget.onInverterChanged?.call(id);
              },
            ),
          ] else ...[
            const SizedBox(height: 4),
            Center(
              child: Text(
                inverter.name,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
          gap,
          BatteryNowCard(inverter: inverter),
          gap,
          BatteryOutageCard(
            inverter: inverter,
            nowEpoch: now,
            offsetMinutes: offset,
            cursor: _outageCursor,
            onCursor: (value) => setState(() => _outageCursor = value),
          ),
          gap,
          BatteryHistoryCard(
            inverter: inverter,
            rangeKey: _range,
            onRange: (key) => setState(() {
              _range = key;
              _historyCursor = null;
            }),
            nowEpoch: now,
            offsetMinutes: offset,
            cursor: _historyCursor,
            onCursor: (value) => setState(() => _historyCursor = value),
          ),
          gap,
          BatteryOutagesCard(
            inverter: inverter,
            selectedDay: _stripDay[inverter.id],
            onDay: (date) => setState(
              () => _stripDay[inverter.id] = _stripDay[inverter.id] == date
                  ? null
                  : date,
            ),
            onOpenDay: (date) => widget.onOpenDay?.call(date, inverter.id),
          ),
          gap,
          BatteryNightCard(
            inverter: inverter,
            nowEpoch: now,
            offsetMinutes: offset,
            cursor: _nightCursor,
            busy: busy,
            onCursor: (value) => setState(() => _nightCursor = value),
            onPrevious: () => _walkNight(inverter.night.previousDate),
            onNext: () => _walkNight(inverter.night.nextDate),
          ),
          gap,
          BatterySources(inverter: inverter),
          if (data.withoutBattery.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              '${data.withoutBattery.join(' e ')}: sem bateria cadastrada, por isso não aparece aqui.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Another night: asks the server again for that date (the one it calls the
  /// last night goes back to the plain request).
  void _walkNight(String? date) {
    if (date == null) {
      return;
    }
    setState(() {
      _nightDate = date;
      _nightCursor = null;
    });
  }
}

/// Muted icon color of the empty states.
abstract final class BatteryStateColors {
  static Color muted(BuildContext context) =>
      Theme.of(context).colorScheme.onSurfaceVariant;
}
