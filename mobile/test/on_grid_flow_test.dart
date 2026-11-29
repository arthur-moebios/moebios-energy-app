import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/shared/on_grid_energy_flow.dart';

import 'support.dart';

Widget _flow({double? pv = 480.9, double? ac = 142.7, bool recent = true}) =>
    app(
      Center(
        child: SizedBox(
          width: 340,
          child: OnGridEnergyFlow(
            pvPowerW: pv,
            acPowerW: ac,
            readingIsRecent: recent,
            modelLabel: 'MIN 8000TL-X(E)',
          ),
        ),
      ),
    );

void main() {
  setUpAll(initPtBr);

  group('shouldAnimate', () {
    bool animate({double? pv, double? ac, bool recent = true}) =>
        OnGridEnergyFlow.shouldAnimate(
          pvPowerW: pv,
          acPowerW: ac,
          readingIsRecent: recent,
        );

    test('moves only with positive power and a recent reading', () {
      expect(animate(pv: 480, ac: 140), isTrue);
      expect(animate(pv: 480), isTrue, reason: 'one leg is enough');
      expect(animate(ac: 140), isTrue);
      expect(animate(pv: 5, ac: 5), isFalse, reason: '5 W is the noise floor');
      expect(animate(pv: 0, ac: 0), isFalse);
      expect(animate(pv: -20, ac: -3), isFalse);
      expect(animate(), isFalse, reason: 'no reading at all');
      expect(animate(pv: 480, ac: 140, recent: false), isFalse);
    });
  });

  testWidgets('shows only the panels, the inverter and the AC output', (
    tester,
  ) async {
    useNarrowPhone(tester);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_flow());
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('PLACAS · ENTRADA CC'), findsOneWidget);
    expect(find.text('481 W CC'), findsOneWidget);
    expect(find.text('INVERSOR'), findsOneWidget);
    expect(find.text('MIN 8000TL-X(E)'), findsOneWidget);
    expect(find.text('SAÍDA CA'), findsOneWidget);
    expect(find.text('143 W CA'), findsOneWidget);
    expect(find.textContaining('BATERIA'), findsNothing);
    expect(find.textContaining('CASA'), findsNothing);
    expect(find.textContaining('REDE'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('animates while power is positive and the reading is recent', (
    tester,
  ) async {
    await tester.pumpWidget(_flow());
    await tester.pump(const Duration(milliseconds: 300));

    expect(tester.binding.hasScheduledFrame, isTrue);

    // Dispose the repeating ticker before the test ends.
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('pauses when the reading is no longer recent', (tester) async {
    await tester.pumpWidget(_flow());
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.binding.hasScheduledFrame, isTrue);

    await tester.pumpWidget(_flow(recent: false));
    // pumpAndSettle only returns when nothing animates any more.
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('does not animate without power (night)', (tester) async {
    await tester.pumpWidget(_flow(pv: 0, ac: 0));
    await tester.pumpAndSettle();

    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(find.text('0 W CC'), findsOneWidget);
  });

  group('with the device asking for fewer animations', () {
    void reduceMotion(WidgetTester tester) {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
    }

    /// What the painter of the legs has: [progress] along the line and
    /// whether the dots are running (otherwise they sit evenly spaced).
    ({double progress, bool running}) dots(WidgetTester tester) {
      final paint = tester
          .widgetList<CustomPaint>(
            find.descendant(
              of: find.byType(OnGridEnergyFlow),
              matching: find.byType(CustomPaint),
            ),
          )
          .firstWhere(
            (paint) => paint.painter.runtimeType.toString().contains('OnGrid'),
          );
      final painter = paint.painter! as dynamic;
      return (
        progress: painter.progress as double,
        running: painter.animated as bool,
      );
    }

    testWidgets('the dots still run while the card is live', (tester) async {
      reduceMotion(tester);
      await tester.pumpWidget(_flow());
      await tester.pump(const Duration(milliseconds: 300));
      final first = dots(tester);
      await tester.pump(const Duration(milliseconds: 300));
      final second = dots(tester);

      expect(tester.binding.hasScheduledFrame, isTrue);
      expect(first.running, isTrue);
      expect(second.progress, isNot(first.progress), reason: 'they moved');
      expect(find.text('481 W CC'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('they stand still when the reading is old', (tester) async {
      reduceMotion(tester);
      await tester.pumpWidget(_flow(recent: false));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      expect(dots(tester).running, isFalse);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('they stop when a live card turns old, and run again', (
      tester,
    ) async {
      reduceMotion(tester);
      await tester.pumpWidget(_flow());
      await tester.pump(const Duration(milliseconds: 300));
      expect(dots(tester).running, isTrue);

      await tester.pumpWidget(_flow(recent: false));
      await tester.pump(const Duration(milliseconds: 300));
      expect(dots(tester).running, isFalse);
      expect(tester.binding.hasScheduledFrame, isFalse);

      await tester.pumpWidget(_flow());
      await tester.pump(const Duration(milliseconds: 300));
      expect(dots(tester).running, isTrue);

      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('and without power nothing runs', (tester) async {
      reduceMotion(tester);
      await tester.pumpWidget(_flow(pv: 0, ac: 0));
      await tester.pumpAndSettle();

      expect(tester.binding.hasScheduledFrame, isFalse);
    });
  });

  testWidgets('says "Sem leitura" when the inverter has not reported', (
    tester,
  ) async {
    await tester.pumpWidget(_flow(pv: null, ac: null, recent: false));
    await tester.pumpAndSettle();

    expect(find.text('Sem leitura'), findsNWidgets(2));
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
