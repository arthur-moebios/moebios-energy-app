import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/core/auth/auth_repository.dart';
import 'package:moebios_mobile/core/network/api_client.dart';
import 'package:moebios_mobile/core/providers.dart';
import 'package:moebios_mobile/features/reports/reports_screen.dart';

import 'support.dart';

/// Long enough not to fit the buttons even on the wide screen of the tests.
const _long = 'Inversor da casa de cima, no segundo bloco';

/// The fixture with the first inverter named [_long].
Map<String, dynamic> _named(String name) {
  final data = fixture(name);
  ((data['inverters'] as List).first as Map<String, dynamic>)['name'] = _long;
  return data;
}

class _Api extends ApiClient {
  _Api() : super(AuthRepository());

  @override
  Future<JsonMap> dayTimeline(
    int plantId, {
    String? date,
    int? inverterId,
  }) async => _named('day_timeline_today.json');

  @override
  Future<JsonMap> batteryView(
    int plantId, {
    int? dayStartHour,
    int? dayEndHour,
    String? nightDate,
  }) async => _named('battery_view_normal.json');

  @override
  Future<JsonMap> solarOutlook(int plantId) async =>
      _named('solar_outlook_strong.json');
}

/// An inverter name is never cut: Meu dia, Previsão and Bateria pick the
/// inverter from buttons while every name fits whole, and from the
/// "Inversor" list when one would not.
void main() {
  setUpAll(initPtBr);

  Future<void> pump(WidgetTester tester, {String? tab}) async {
    useNarrowPhone(tester, width: 900, height: 14000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      app(
        const ReportsScreen(),
        overrides: [
          apiClientProvider.overrideWithValue(_Api()),
          ...averagePeriodStandIn(),
          selectedPlantProvider.overrideWith(() => FixedPlant(1)),
          dashboardProvider(1)
              .overrideWith((ref) async => fixture('hybrid_dashboard.json')),
          energyReportProvider.overrideWith(
            (ref, query) async => fixture('hybrid_report.json'),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    if (tab != null) {
      await tester.tap(find.widgetWithText(ChoiceChip, tab));
      await tester.pumpAndSettle();
    }
  }

  for (final (tab, prefix) in const [
    ('Meu dia', 'day'),
    ('Previsão', 'outlook'),
    ('Bateria', 'battery'),
  ]) {
    testWidgets('$tab: a long name is picked from the list, whole', (
      tester,
    ) async {
      await pump(tester, tab: tab == 'Meu dia' ? null : tab);
      expect(find.byKey(ValueKey('$prefix-inverters')), findsNothing);
      final field = find.byKey(ValueKey('$prefix-inverter-1'));
      expect(field, findsOneWidget);
      expect(find.text(_long), findsWidgets);
      expect(find.text('Inversor'), findsWidgets);

      // The other inverter is one tap away and its name is whole too.
      await tester.tap(field);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Inversor B').last);
      await tester.pumpAndSettle();
      expect(find.text('Inversor B'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('short names stay on buttons', (tester) async {
    useNarrowPhone(tester, width: 900, height: 14000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      app(
        const ReportsScreen(),
        overrides: [
          apiClientProvider.overrideWithValue(_ShortApi()),
          ...averagePeriodStandIn(),
          selectedPlantProvider.overrideWith(() => FixedPlant(1)),
          dashboardProvider(1)
              .overrideWith((ref) async => fixture('hybrid_dashboard.json')),
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('day-inverters')), findsOneWidget);
    expect(find.text('Inversor A'), findsWidgets);
  });
}

class _ShortApi extends _Api {
  @override
  Future<JsonMap> dayTimeline(
    int plantId, {
    String? date,
    int? inverterId,
  }) async => fixture('day_timeline_today.json');
}
