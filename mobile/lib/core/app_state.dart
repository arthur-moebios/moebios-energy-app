import 'network/api_client.dart';

class Plant {
  const Plant({
    required this.id,
    required this.name,
    this.latitude,
    this.longitude,
  });

  final int id;
  final String name;
  final double? latitude;
  final double? longitude;

  factory Plant.fromJson(JsonMap json) => Plant(
    id: int.tryParse('${json['id']}') ?? 0,
    name: json['name']?.toString() ?? 'Planta',
    latitude: _number(json['latitude']),
    longitude: _number(json['longitude']),
  );

  static double? _number(Object? value) =>
      value is num ? value.toDouble() : double.tryParse('$value');
}

class AppBootstrap {
  const AppBootstrap({
    required this.user,
    required this.plants,
    required this.requiresPlantSelection,
    this.defaultPlantId,
  });

  final JsonMap user;
  final List<Plant> plants;
  final bool requiresPlantSelection;

  /// The plant linked to the account itself (`selected_plant`). A super admin
  /// opens on it and can still pick any other plant from the menu.
  final int? defaultPlantId;

  /// Which plant to open when none is chosen yet, or null to show the picker.
  ///
  /// Only a plant the server listed for this account is ever returned, so the
  /// app never opens a plant the account cannot read.
  int? plantToOpen(int? currentSelection) {
    if (currentSelection != null) {
      return null;
    }
    if (defaultPlantId != null &&
        plants.any((plant) => plant.id == defaultPlantId)) {
      return defaultPlantId;
    }
    if (!requiresPlantSelection && plants.length == 1) {
      return plants.first.id;
    }
    return null;
  }

  factory AppBootstrap.fromResponses(JsonMap profile, JsonMap plantResponse) {
    final rawUser = profile['user'];
    final rawPlants = plantResponse['plants'];
    return AppBootstrap(
      user: rawUser is Map
          ? rawUser.map((key, value) => MapEntry(key.toString(), value))
          : {},
      plants: rawPlants is List
          ? rawPlants
                .whereType<Map>()
                .map(
                  (plant) => Plant.fromJson(
                    plant.map((key, value) => MapEntry(key.toString(), value)),
                  ),
                )
                .where((plant) => plant.id > 0)
                .toList(growable: false)
          : const [],
      requiresPlantSelection: profile['requires_plant_selection'] == true,
      defaultPlantId: _defaultPlantId(profile['selected_plant']),
    );
  }

  static int? _defaultPlantId(Object? selected) {
    if (selected is! Map) {
      return null;
    }
    final id = int.tryParse('${selected['id']}');
    return id != null && id > 0 ? id : null;
  }
}
