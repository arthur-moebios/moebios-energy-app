import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart' show WidgetTester;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:intl/date_symbol_data_local.dart';
import 'package:moebios_mobile/core/providers.dart';
import 'package:moebios_mobile/core/theme/app_theme.dart';
import 'package:moebios_mobile/features/reports/common/average_period.dart';

/// Anonymized copies of real API responses (see test/fixtures).
Map<String, dynamic> fixture(String name) =>
    jsonDecode(File('test/fixtures/$name').readAsStringSync())
        as Map<String, dynamic>;

/// Keeps the selected plant fixed in widget tests.
class FixedPlant extends SelectedPlantNotifier {
  FixedPlant(this.plantId);

  final int plantId;

  @override
  int? build() => plantId;
}

Widget app(Widget child, {List<Override> overrides = const []}) =>
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(body: child),
      ),
    );

void useNarrowPhone(
  WidgetTester tester, {
  double width = 360,
  double height = 3000,
}) {
  tester.view.physicalSize = Size(width * 2, height * 2);
  tester.view.devicePixelRatio = 2.0;
}

/// The app initializes pt_BR date symbols at startup; tests do it here.
Future<void> initPtBr() => initializeDateFormatting('pt_BR');

/// The "Período da média" kept in memory, so tests never reach the device's
/// secure storage.
class MemoryAveragePeriodStore implements AveragePeriodStore {
  MemoryAveragePeriodStore([this.days]);

  /// What is "kept on the device".
  int? days;

  /// Every value saved, in order.
  final saves = <int>[];

  @override
  Future<int?> load() async => days;

  @override
  Future<void> save(int days) async {
    this.days = days;
    saves.add(days);
  }
}

/// Relatórios reads the period before it asks for an average: tests answer
/// with [saved] (null is "nothing saved yet", so 7 days).
List<Override> averagePeriodStandIn([
  int? saved,
  MemoryAveragePeriodStore? store,
]) => [
  averagePeriodStoreProvider.overrideWithValue(
    store ?? MemoryAveragePeriodStore(saved),
  ),
];
