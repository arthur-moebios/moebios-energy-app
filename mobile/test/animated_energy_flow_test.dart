import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/shared/animated_energy_flow.dart';

void main() {
  testWidgets('shows the inverter and only labeled, measured flow endpoints', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 360,
              child: AnimatedEnergyFlow(
                inverter: {
                  'name': '127 V',
                  'model': 'Felicity IVEM5048-LV',
                  'online': true,
                  'pv_power': 1200,
                  'ac_output_power': 640,
                  'battery_power': 560,
                  'flow': {
                    'pv_generating': true,
                    'grid_direction': 'importing',
                    'battery_direction': 'charging',
                  },
                },
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 700));

    expect(find.text('Felicity IVEM5048-LV'), findsOneWidget);
    expect(find.text('SOLAR'), findsOneWidget);
    expect(find.text('REDE'), findsOneWidget);
    expect(find.text('BATERIA'), findsOneWidget);
    expect(find.text('CASA'), findsOneWidget);
    expect(find.text('Carregando'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('renders safely when the inverter is offline without flow data', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: AnimatedEnergyFlow(
            inverter: {
              'name': '127 V',
              'model': 'Felicity IVEM5048-LV',
              'online': false,
            },
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Felicity IVEM5048-LV'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  group('the dots of the flow', () {
    Map<String, dynamic> inverter() => {
      'name': '127 V',
      'model': 'Felicity IVEM5048-LV',
      'online': true,
      'pv_power': 1200,
      'ac_output_power': 640,
      'battery_power': 560,
      'flow': {
        'pv_generating': true,
        'grid_direction': 'importing',
        'battery_direction': 'charging',
      },
    };

    Widget flow({
      required bool reduceMotion,
      bool? live,
      Map<String, dynamic>? data,
    }) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduceMotion),
        child: Scaffold(
          body: Center(
            child: SizedBox(
              width: 340,
              child: AnimatedEnergyFlow(
                inverter: data ?? inverter(),
                live: live,
              ),
            ),
          ),
        ),
      ),
    );

    /// How far along the line the dots are (0 to 1), read from the painter.
    double dots(WidgetTester tester) {
      final paint = tester
          .widgetList<CustomPaint>(
            find.descendant(
              of: find.byType(AnimatedEnergyFlow),
              matching: find.byType(CustomPaint),
            ),
          )
          .firstWhere(
            (paint) => paint.painter.runtimeType.toString().contains('Flow'),
          );
      return (paint.painter! as dynamic).progress as double;
    }

    /// The vertical shift of the inverter box (its swaying): a translation
    /// and a scale wrap it, the two nearest transforms.
    double sway(WidgetTester tester) {
      final boxes = find
          .ancestor(
            of: find.text('Felicity IVEM5048-LV'),
            matching: find.byType(Transform),
          )
          .evaluate()
          .take(2);
      return boxes
          .map((e) => (e.widget as Transform).transform.getTranslation().y)
          .fold(0.0, (sum, y) => sum + y);
    }

    testWidgets('run while the card is live, even with fewer animations', (
      tester,
    ) async {
      await tester.pumpWidget(flow(reduceMotion: true, live: true));
      await tester.pump(const Duration(milliseconds: 300));
      final first = dots(tester);
      await tester.pump(const Duration(milliseconds: 300));
      final second = dots(tester);

      expect(tester.binding.hasScheduledFrame, isTrue);
      expect(first, greaterThan(0));
      expect(second, isNot(first), reason: 'the dots moved');
      expect(sway(tester), 0, reason: 'the swaying obeys the device');
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('run with the animations on, and the inverter sways', (
      tester,
    ) async {
      await tester.pumpWidget(flow(reduceMotion: false, live: true));
      await tester.pump(const Duration(milliseconds: 300));
      final first = dots(tester);
      await tester.pump(const Duration(milliseconds: 300));

      expect(dots(tester), isNot(first));
      expect(sway(tester), isNot(0));
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('stand still with an old reading, with or without animations', (
      tester,
    ) async {
      for (final reduce in [true, false]) {
        await tester.pumpWidget(flow(reduceMotion: reduce, live: false));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));

        expect(dots(tester), 0, reason: 'reduce: $reduce');
        expect(sway(tester), 0, reason: 'reduce: $reduce');
        expect(
          tester.binding.hasScheduledFrame,
          isFalse,
          reason: 'nothing runs, reduce: $reduce',
        );
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });

    testWidgets('stand still when the inverter is offline', (tester) async {
      final offline = inverter()..['online'] = false;
      await tester.pumpWidget(flow(reduceMotion: true, data: offline));
      await tester.pump(const Duration(milliseconds: 300));

      expect(dots(tester), 0);
      expect(tester.binding.hasScheduledFrame, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('without a say from outside they follow the online flag', (
      tester,
    ) async {
      await tester.pumpWidget(flow(reduceMotion: true));
      await tester.pump(const Duration(milliseconds: 300));
      expect(dots(tester), greaterThan(0));
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('start and stop when the reading becomes live or old', (
      tester,
    ) async {
      await tester.pumpWidget(flow(reduceMotion: true, live: true));
      await tester.pump(const Duration(milliseconds: 300));
      expect(dots(tester), greaterThan(0));

      await tester.pumpWidget(flow(reduceMotion: true, live: false));
      await tester.pump(const Duration(milliseconds: 300));
      expect(dots(tester), 0);
      expect(tester.binding.hasScheduledFrame, isFalse);

      await tester.pumpWidget(flow(reduceMotion: true, live: true));
      await tester.pump(const Duration(milliseconds: 300));
      expect(dots(tester), greaterThan(0));
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('with fewer animations and no line carrying energy, the '
        'clock does not run for nothing', (tester) async {
      final idle = inverter()
        ..['pv_power'] = 0
        ..['ac_output_power'] = 0
        ..['battery_power'] = 0
        ..['flow'] = {
          'pv_generating': false,
          'grid_direction': 'idle',
          'battery_direction': 'idle',
        };
      await tester.pumpWidget(flow(reduceMotion: true, live: true, data: idle));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.binding.hasScheduledFrame, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}
