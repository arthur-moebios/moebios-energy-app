import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/core/providers.dart';
import 'package:moebios_mobile/features/alerts/alert_presentation.dart';
import 'package:moebios_mobile/features/alerts/alerts_screen.dart';

import 'support.dart';

Map<String, dynamic> _event(String type) =>
    ((fixture('events.json')['events'] as List).cast<Map>())
        .firstWhere((event) => event['type'] == type)
        .cast<String, dynamic>();

void main() {
  setUpAll(initPtBr);

  group('presentAlert', () {
    const names = {1: 'Casa 127 V', 2: 'Casa 220 V'};

    test('every informative kind has a title, tone and the server detail', () {
      final expected = {
        'grid_lost': ('Rede caiu — casa na bateria', AlertTone.alert),
        'grid_restored': ('Rede voltou', AlertTone.ok),
        'battery_level': ('Nível da bateria', AlertTone.alert),
        'battery_critical': ('Bateria crítica', AlertTone.alert),
        'battery_full': ('Bateria carregada', AlertTone.ok),
        'high_load': ('Consumo muito alto', AlertTone.alert),
      };
      for (final entry in expected.entries) {
        final event = _event(entry.key);
        final alert = presentAlert(event, inverterNames: names);

        expect(alert.title, entry.value.$1, reason: entry.key);
        expect(alert.tone, entry.value.$2, reason: entry.key);
        expect(
          alert.text.endsWith((event['detail'] as String).trim()),
          isTrue,
          reason: '${entry.key} keeps the whole detail',
        );
        expect(alert.text, isNotEmpty);
      }
    });

    test('names the inverter when the detail does not', () {
      final alert = presentAlert(_event('grid_lost'), inverterNames: names);
      expect(alert.inverterLabel, anyOf('Casa 127 V', 'Casa 220 V'));
      expect(
        alert.text,
        startsWith('${alert.inverterLabel}: a energia da rede caiu.'),
      );

      final already = presentAlert({
        'type': 'battery_level',
        'inverter_id': 1,
        'detail': 'Inversor 1: Bateria em 20%.',
      }, inverterNames: names);
      expect(already.text, 'Inversor 1: Bateria em 20%.');
    });

    test('unknown inverter falls back to "Inversor"', () {
      final alert = presentAlert({
        'type': 'high_load',
        'inverter_id': 99,
        'detail': 'Consumo muito alto.',
      });
      expect(alert.text, 'Inversor: Consumo muito alto.');
    });

    test('source changes keep their arrow and tone', () {
      final toBattery = presentAlert({
        'type': 'source_change',
        'from_state': 'grid',
        'to_state': 'battery',
        'detail': '',
      });
      expect(toBattery.tone, AlertTone.alert);
      expect(toBattery.text, 'Rede elétrica → Bateria');

      final toGrid = presentAlert({
        'type': 'source_change',
        'from_state': 'battery',
        'to_state': 'grid',
        'detail': 'A rede voltou.',
      });
      expect(toGrid.tone, AlertTone.ok);
      expect(toGrid.text, 'A rede voltou.');

      expect(
        presentAlert({'type': 'something_new'}).title,
        'Atualização do equipamento',
      );
    });

    test('inverter names come from the dashboard', () {
      expect(
        inverterNamesFrom([
          {'id': 1, 'nickname': ' Casa ', 'name': 'Inversor 1'},
          {'id': '2', 'name': 'Inversor 2'},
          {'id': 3},
          {'name': 'sem id'},
        ]),
        {1: 'Casa', 2: 'Inversor 2', 3: 'Inversor'},
      );
    });
  });

  testWidgets('the list shows the informative detail of each event', (
    tester,
  ) async {
    useNarrowPhone(tester, height: 6000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      app(
        const AlertsScreen(),
        overrides: [
          selectedPlantProvider.overrideWith(() => FixedPlant(1)),
          eventsProvider(1).overrideWith((ref) async => fixture('events.json')),
          dashboardProvider(1)
              .overrideWith((ref) async => fixture('hybrid_dashboard.json')),
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Rede caiu — casa na bateria'), findsNWidgets(2));
    expect(find.text('Bateria crítica'), findsOneWidget);
    expect(find.text('Bateria carregada'), findsOneWidget);
    expect(find.text('Consumo muito alto'), findsOneWidget);
    expect(
      find.textContaining('Bateria em estado crítico (18%)'),
      findsOneWidget,
    );
    expect(find.textContaining('Desligue algum aparelho'), findsOneWidget);
    expect(find.textContaining('a energia da rede caiu.'), findsWidgets);
    expect(find.textContaining('Casa 127 V: '), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
