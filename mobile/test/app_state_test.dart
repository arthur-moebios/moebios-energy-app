import 'package:flutter_test/flutter_test.dart';
import 'package:moebios_mobile/core/app_state.dart';

Map<String, dynamic> _plants(List<int> ids) => {
  'plants': [
    for (final id in ids) {'id': id, 'name': 'Planta $id'},
  ],
};

AppBootstrap _bootstrap({
  required String role,
  required List<int> plants,
  int? ownPlant,
  bool? requiresSelection,
}) => AppBootstrap.fromResponses({
  'user': {'id': 1, 'name': 'Pessoa', 'role': role},
  'selected_plant': ownPlant == null
      ? null
      : {'id': ownPlant, 'name': 'Planta $ownPlant'},
  'requires_plant_selection':
      requiresSelection ?? (role == 'super_admin' && ownPlant == null),
}, _plants(plants));

void main() {
  group('which plant opens first', () {
    test('a super admin opens on the plant linked to their own account', () {
      final bootstrap = _bootstrap(
        role: 'super_admin',
        plants: [1, 2, 3],
        ownPlant: 2,
      );

      expect(bootstrap.defaultPlantId, 2);
      expect(bootstrap.requiresPlantSelection, isFalse);
      expect(bootstrap.plantToOpen(null), 2);
    });

    test('the picker keeps every plant of the super admin', () {
      final bootstrap = _bootstrap(
        role: 'super_admin',
        plants: [1, 2, 3],
        ownPlant: 2,
      );
      expect(bootstrap.plants.map((plant) => plant.id), [1, 2, 3]);
    });

    test('an explicit choice is never overridden', () {
      final bootstrap = _bootstrap(
        role: 'super_admin',
        plants: [1, 2],
        ownPlant: 2,
      );
      expect(bootstrap.plantToOpen(1), isNull);
      expect(bootstrap.plantToOpen(2), isNull);
    });

    test('a super admin without own plant still has to choose', () {
      final bootstrap = _bootstrap(role: 'super_admin', plants: [1, 2]);

      expect(bootstrap.defaultPlantId, isNull);
      expect(bootstrap.requiresPlantSelection, isTrue);
      expect(bootstrap.plantToOpen(null), isNull);
    });

    test('never opens a plant the server did not list for the account', () {
      final bootstrap = _bootstrap(
        role: 'super_admin',
        plants: [1, 3],
        ownPlant: 2,
      );
      expect(bootstrap.plantToOpen(null), isNull);
    });

    test('a regular user with one plant opens it', () {
      final bootstrap = _bootstrap(role: 'admin', plants: [5], ownPlant: 5);
      expect(bootstrap.plantToOpen(null), 5);

      final fallback = _bootstrap(role: 'admin', plants: [5]);
      expect(fallback.plantToOpen(null), 5, reason: 'older server response');
    });

    test('several plants without a default show the picker', () {
      final bootstrap = _bootstrap(role: 'admin', plants: [5, 6]);
      expect(bootstrap.plantToOpen(null), isNull);
    });

    test('an older server (no selected_plant) behaves as before', () {
      final bootstrap = AppBootstrap.fromResponses({
        'user': {'id': 1},
        'requires_plant_selection': true,
      }, _plants([1, 2]));
      expect(bootstrap.defaultPlantId, isNull);
      expect(bootstrap.plantToOpen(null), isNull);
    });
  });
}
