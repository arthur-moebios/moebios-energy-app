import 'package:flutter_test/flutter_test.dart';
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
    test('rounds module count upward to a whole module', () {
      expect(requiredModuleCount(1.30, 715), 2);
      expect(requiredModuleCount(1.30, 460), 3);
      expect(requiredModuleCount(2.30, 460), 5);
    });

    test('does not propose a module count without a positive scenario', () {
      expect(requiredModuleCount(null, 460), isNull);
      expect(requiredModuleCount(0, 460), isNull);
      expect(requiredModuleCount(1, 0), isNull);
    });
  });
}
