import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/core/auth/auth_repository.dart';
import 'package:moebios_mobile/core/network/api_client.dart';
import 'package:moebios_mobile/core/network/report_query.dart';
import 'package:moebios_mobile/core/providers.dart';
import 'package:moebios_mobile/features/reports/reports_screen.dart';

import 'support.dart';

class _FakeApi extends ApiClient {
  _FakeApi() : super(AuthRepository());

  int dayCalls = 0;
  int outlookCalls = 0;
  int batteryCalls = 0;
  final dayDates = <String?>[];

  @override
  Future<JsonMap> dayTimeline(
    int plantId, {
    String? date,
    int? inverterId,
  }) async {
    dayCalls++;
    dayDates.add(date);
    return fixture('day_timeline_today.json');
  }

  @override
  Future<JsonMap> batteryView(
    int plantId, {
    int? dayStartHour,
    int? dayEndHour,
    String? nightDate,
  }) async {
    batteryCalls++;
    return fixture('battery_view_normal.json');
  }

  @override
  Future<JsonMap> solarOutlook(int plantId) async {
    outlookCalls++;
    return fixture('solar_outlook_strong.json');
  }
}

void main() {
  setUpAll(initPtBr);

  final energyQueries = <ReportQuery>[];
  late _FakeApi api;

  List<Override> overrides({ReportsLaunch? launch}) => [
    apiClientProvider.overrideWithValue(api),
    ...averagePeriodStandIn(),
    selectedPlantProvider.overrideWith(() => FixedPlant(1)),
    dashboardProvider(1)
        .overrideWith((ref) async => fixture('hybrid_dashboard.json')),
    energyReportProvider.overrideWith((ref, query) async {
      energyQueries.add(query);
      return fixture('hybrid_report.json');
    }),
    if (launch != null)
      reportsLaunchProvider.overrideWith(() => _PresetLaunch(launch)),
  ];

  setUp(() {
    api = _FakeApi();
    energyQueries.clear();
  });

  Future<void> pump(WidgetTester tester, {ReportsLaunch? launch}) async {
    useNarrowPhone(tester, width: 900, height: 14000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      app(const ReportsScreen(), overrides: overrides(launch: launch)),
    );
    await tester.pumpAndSettle();
  }

  bool selected(WidgetTester tester, String label) => tester
      .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, label))
      .selected;

  testWidgets('Relatórios opens on "Meu dia", the first view', (tester) async {
    await pump(tester);

    final labels = tester
        .widgetList<ChoiceChip>(find.byType(ChoiceChip))
        .map((chip) => (chip.label as Text).data)
        .toList();
    expect(labels.take(3), ['Meu dia', 'Previsão', 'Planejamento']);
    expect(selected(tester, 'Meu dia'), isTrue);
    expect(find.text('Hoje, sex 27/11'), findsOneWidget);
    expect(find.text('Rede faltou por 2 h 45 min'), findsOneWidget);
    expect(api.dayCalls, 1);
    // No energy report and no date/filter card for this view.
    expect(energyQueries, isEmpty);
    expect(find.text('Visualização'), findsNothing);
    expect(find.text('Faixa do relatório'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('"Previsão" is the second view and has its own pickers', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.text('Previsão'));
    await tester.pumpAndSettle();

    expect(selected(tester, 'Previsão'), isTrue);
    expect(find.text('Previsão de sol'), findsOneWidget);
    expect(api.outlookCalls, 1);
    expect(find.text('Visualização'), findsNothing);
    expect(energyQueries, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the other views still work and come back to Meu dia', (
    tester,
  ) async {
    await pump(tester);

    await tester.tap(find.text('Histórico'));
    await tester.pumpAndSettle();
    expect(selected(tester, 'Histórico'), isTrue);
    // Its own choices, in the words of the website.
    expect(find.text('Como quer acompanhar?'), findsOneWidget);
    expect(find.text('Visualização'), findsNothing);
    expect(energyQueries.last.scale, 'date');
    expect(find.text('Hoje, sex 27/11'), findsNothing);

    await tester.tap(find.text('Meu dia'));
    await tester.pumpAndSettle();
    expect(find.text('Hoje, sex 27/11'), findsOneWidget);
    expect(find.text('Visualização'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the battery-cycle shortcut still opens its report', (
    tester,
  ) async {
    await pump(
      tester,
      launch: const ReportsLaunch(date: '2026-11-25', inverterId: 2),
    );

    // The request made before the tab existed wins over the default view.
    expect(selected(tester, 'Bateria'), isTrue);
    expect(selected(tester, 'Meu dia'), isFalse);
    final query = energyQueries.last;
    expect(query.date, '2026-11-25');
    expect(query.dateMode, 'battery_cycle');
    expect(query.inverterId, 2);
    expect(find.text('Hoje, sex 27/11'), findsNothing);
    expect(
      ProviderScope.containerOf(tester.element(find.byType(ReportsScreen)))
          .read(reportsLaunchProvider),
      isNull,
    );
    // The cycle asked for comes first, the charts of the tab below it, on
    // the inverter the dashboard named.
    final cycle = tester.getTopLeft(find.text('Período escolhido'));
    final charts = tester.getTopLeft(find.text('Bateria agora'));
    expect(cycle.dy, lessThan(charts.dy));
    expect(find.text('Cheia e parada'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the Bateria tab shows the charts, the cycle waits below', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Bateria'));
    await tester.pumpAndSettle();

    expect(find.text('A sua bateria.'), findsOneWidget);
    expect(api.batteryCalls, 1);
    final charts = tester.getTopLeft(find.text('Bateria agora'));
    final cycle = tester.getTopLeft(find.text('Período escolhido'));
    expect(charts.dy, lessThan(cycle.dy));
    // The inverter chosen on the charts is the one of the cycle too.
    expect(energyQueries.last.inverterId, 1);
    await tester.tap(find.text('Inversor B'));
    await tester.pumpAndSettle();
    expect(energyQueries.last.inverterId, 2);
    expect(find.text('Cheia e parada'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('"Ver esse dia" of an outage opens that day in Meu dia', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Bateria'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Inversor B'));
    await tester.pumpAndSettle();
    api.dayDates.clear();

    final open = find.text('Ver esse dia ›').first;
    await tester.ensureVisible(open);
    await tester.pumpAndSettle();
    await tester.tap(open);
    await tester.pumpAndSettle();

    expect(selected(tester, 'Meu dia'), isTrue);
    expect(api.dayDates, ['2026-11-26']);
    expect(find.text('Cheia e parada'), findsNothing);
    // The inverter of the outage is the one opened.
    expect(find.text('Inversor B'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a shortcut used while Meu dia is open leaves it', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('Hoje, sex 27/11'), findsOneWidget);

    ProviderScope.containerOf(tester.element(find.byType(ReportsScreen)))
        .read(reportsLaunchProvider.notifier)
        .open(const ReportsLaunch(date: '2026-11-24', inverterId: 1));
    await tester.pumpAndSettle();

    expect(selected(tester, 'Bateria'), isTrue);
    expect(energyQueries.last.date, '2026-11-24');
    expect(energyQueries.last.dateMode, 'battery_cycle');
    expect(find.text('Hoje, sex 27/11'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

class _PresetLaunch extends ReportsLaunchNotifier {
  _PresetLaunch(this.launch);

  final ReportsLaunch launch;

  @override
  ReportsLaunch? build() => launch;
}
