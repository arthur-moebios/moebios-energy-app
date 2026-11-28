import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/features/reports/planning/planning_models.dart'
    show wholePanelCount;
import 'package:moebios_mobile/shared/formatters.dart';

void main() {
  group('energy display', () {
    test('does not turn missing measurements into zero', () {
      expect(formatEnergy(null), '—');
      expect(formatPower(double.nan), '—');
      expect(parseNumber(double.infinity), isNull);
    });

    test('keeps energy units distinct from power', () {
      expect(formatEnergy(5.12), '5,12 kWh');
      expect(formatPower(715), '715 W');
    });
  });

  group('solar module sizing', () {
    // One rule for the whole app (the website's): the power asked for over the
    // power of one panel, rounded up to a whole panel, except when the
    // division is whole already.
    test('rounds module count upward to a whole module', () {
      expect(wholePanelCount(1.30 * 1000 / 715), 2);
      expect(wholePanelCount(1.30 * 1000 / 460), 3);
      expect(wholePanelCount(2.30 * 1000 / 460), 5);
    });

    test('does not add a module for a division that is whole already', () {
      expect(wholePanelCount(1.38 * 1000 / 460), 3);
      expect(wholePanelCount(2.0000000001), 2);
      expect(wholePanelCount(3.0000000000000004), 3);
    });

    test('does not propose a module count without a positive scenario', () {
      expect(wholePanelCount(0), 0);
      expect(wholePanelCount(-1), 0);
      expect(wholePanelCount(double.nan), 0);
    });
  });
}
