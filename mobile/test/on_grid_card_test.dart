import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/features/dashboard/on_grid_card.dart';

import 'support.dart';

Map<String, dynamic> _device() =>
    ((fixture('growatt_dashboard.json')['generation_devices'] as List).first
        as Map<String, dynamic>);

// The fixture sample was captured at 2026-11-26T20:46:48Z.
final _captured = DateTime.utc(2026, 11, 26, 20, 46, 48);

void main() {
  setUpAll(initPtBr);

  group('OnGridReading', () {
    test('a local sample is recent for 150 s and stale afterwards', () {
      final fresh = OnGridReading.fromDevice(
        _device(),
        now: _captured.add(const Duration(seconds: 30)),
      );
      expect(fresh.isLocal, isTrue);
      expect(fresh.isRecent, isTrue);
      expect(fresh.acPowerW, closeTo(142.7, 0.001));
      expect(fresh.pvInputPowerW, closeTo(480.9, 0.001));

      final old = OnGridReading.fromDevice(
        _device(),
        now: _captured.add(const Duration(seconds: 151)),
      );
      expect(old.isRecent, isFalse);
      expect(old.isStale, isTrue);
      expect(OnGridReading.ageText(old.ageSeconds), 'há 3 min');
    });

    test('a clock slightly behind the server still counts as recent', () {
      final reading = OnGridReading.fromDevice(
        _device(),
        now: _captured.subtract(const Duration(seconds: 30)),
      );
      expect(reading.isRecent, isTrue);
      final far = OnGridReading.fromDevice(
        _device(),
        now: _captured.subtract(const Duration(minutes: 5)),
      );
      expect(far.isRecent, isFalse);
    });

    test('a portal sample needs the portal to say it is online', () {
      final device = _device();
      final energy = Map<String, dynamic>.from(device['latest_energy'] as Map)
        ..['sample_source'] = 'shineserver'
        ..['device_updated_at'] = '2026-11-26T20:40:00+00:00'
        ..['portal_status'] = '1';
      final online = OnGridReading.fromDevice({
        ...device,
        'latest_energy': energy,
      }, now: DateTime.utc(2026, 11, 26, 20, 50));
      expect(online.isLocal, isFalse);
      expect(online.isRecent, isTrue);
      expect(online.isStale, isFalse);

      energy['portal_status'] = '-1';
      final offline = OnGridReading.fromDevice({
        ...device,
        'latest_energy': energy,
      }, now: DateTime.utc(2026, 11, 26, 20, 50));
      expect(offline.isRecent, isFalse);
      expect(offline.isStale, isTrue);
    });

    test('age wording', () {
      expect(OnGridReading.ageText(null), 'horário indisponível');
      expect(OnGridReading.ageText(40), 'agora há pouco');
      expect(OnGridReading.ageText(600), 'há 10 min');
      expect(OnGridReading.ageText(7200), 'há 2 h');
      expect(OnGridReading.ageText(86400 * 3), 'há 3 dias');
    });
  });

  group('OnGridCard', () {
    Future<void> pump(WidgetTester tester, DateTime now) async {
      useNarrowPhone(tester);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        app(
          SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: OnGridCard(device: _device(), now: now),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
    }

    testWidgets('shows DC, AC, strings, grid and when it was read', (
      tester,
    ) async {
      await pump(tester, _captured.add(const Duration(seconds: 20)));

      expect(find.text('Inversor on-grid de teste'), findsNothing);
      expect(find.text('MIN 8000tl-x'), findsOneWidget);
      expect(find.text('Growatt · MIN 8000TL-X(E)'), findsOneWidget);
      expect(find.text('Lendo agora'), findsOneWidget);
      expect(find.text('Saída do inversor (CA)'), findsOneWidget);
      expect(find.text('143 W'), findsOneWidget);
      expect(find.text('Placas solares (CC)'), findsOneWidget);
      expect(find.text('481 W'), findsOneWidget);
      expect(find.text('Última leitura agora há pouco'), findsOneWidget);
      expect(find.text('Placas · grupo 1'), findsOneWidget);
      expect(find.text('382,8 V · 1,1 A · 423 W'), findsOneWidget);
      expect(find.text('Placas · grupo 2'), findsOneWidget);
      expect(find.text('206,3 V · 0,2 A · 58 W'), findsOneWidget);
      expect(find.text('220,0 V · 0,7 A · 60,05 Hz'), findsOneWidget);
      expect(find.text('18,6 kWh'), findsOneWidget);
      expect(find.text('342,4 kWh'), findsOneWidget);
      expect(find.text('38.711,4 kWh'), findsOneWidget);
      expect(find.textContaining('Leitura direta do inversor'), findsOneWidget);
      expect(find.byKey(const ValueKey('on-grid-flow')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('never presents a battery or the house consumption', (
      tester,
    ) async {
      await pump(tester, _captured.add(const Duration(seconds: 20)));

      expect(find.textContaining('Bateria'), findsNothing);
      expect(find.textContaining('bateria'), findsNothing);
      expect(find.text('Consumo da casa'), findsNothing);
      expect(find.text('Consumo'), findsNothing);
    });

    testWidgets('pauses the animation and warns when the reading is old', (
      tester,
    ) async {
      await pump(tester, _captured.add(const Duration(minutes: 40)));
      await tester.pumpAndSettle();

      expect(find.text('Sem leitura recente'), findsOneWidget);
      expect(find.text('Última leitura há 40 min'), findsOneWidget);
      expect(find.textContaining('Animação pausada'), findsOneWidget);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('opens the full telemetry sheet from "Ver todos os dados"', (
      tester,
    ) async {
      // An old reading keeps the flow still, so the page can settle.
      await pump(tester, _captured.add(const Duration(minutes: 40)));

      await tester.ensureVisible(
        find.byKey(const ValueKey('on-grid-all-data')),
      );
      expect(find.text('Ver todos os dados (82 medições)'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('on-grid-all-data')));
      await tester.pumpAndSettle();

      expect(find.text('Todas as medições'), findsOneWidget);
      expect(
        find.textContaining('82 campos lidos do inversor'),
        findsOneWidget,
      );
      expect(find.text('Potência FV total · entrada CC'), findsOneWidget);
      expect(find.text('Registrador 3001–3002'), findsOneWidget);
      expect(find.text('480,9 W'), findsWidgets);
    });
  });
}
