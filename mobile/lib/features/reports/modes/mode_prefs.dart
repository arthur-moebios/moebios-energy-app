import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Per-inverter choices of the "Modos" section.
class ModesChoice {
  const ModesChoice({
    this.a,
    this.b,
    this.mode,
    this.solar = false,
    this.count,
    this.wp,
  });

  factory ModesChoice.fromJson(Object? json) {
    if (json is! Map) {
      return const ModesChoice();
    }
    int? asInt(Object? value) => value is num ? value.round() : null;
    return ModesChoice(
      a: json['a'] is String ? json['a'] as String : null,
      b: json['b'] is String ? json['b'] as String : null,
      mode: json['mode'] is String ? json['mode'] as String : null,
      solar: json['solar'] == true,
      count: asInt(json['count']),
      wp: asInt(json['wp']),
    );
  }

  final String? a;
  final String? b;

  /// Current inverter mode when the pair was chosen; a mode change resets it.
  final String? mode;
  final bool solar;
  final int? count;
  final int? wp;

  ModesChoice copyWith({
    String? a,
    String? b,
    String? mode,
    bool? solar,
    int? count,
    int? wp,
  }) => ModesChoice(
    a: a ?? this.a,
    b: b ?? this.b,
    mode: mode ?? this.mode,
    solar: solar ?? this.solar,
    count: count ?? this.count,
    wp: wp ?? this.wp,
  );

  Map<String, Object?> toJson() => {
    'a': a,
    'b': b,
    'mode': mode,
    'solar': solar,
    'count': count,
    'wp': wp,
  };
}

abstract class ModesPrefsStore {
  Future<ModesChoice> load(int plantId, int inverterId);
  Future<void> save(int plantId, int inverterId, ModesChoice choice);
}

/// Uses the secure storage the app already depends on; no new package.
class SecureModesPrefsStore implements ModesPrefsStore {
  const SecureModesPrefsStore([this._storage = const FlutterSecureStorage()]);

  final FlutterSecureStorage _storage;

  String _key(int plantId, int inverterId) =>
      'modes_choice_v1_${plantId}_$inverterId';

  @override
  Future<ModesChoice> load(int plantId, int inverterId) async {
    try {
      final raw = await _storage.read(key: _key(plantId, inverterId));
      if (raw == null) {
        return const ModesChoice();
      }
      return ModesChoice.fromJson(jsonDecode(raw));
    } catch (_) {
      return const ModesChoice();
    }
  }

  @override
  Future<void> save(int plantId, int inverterId, ModesChoice choice) async {
    try {
      await _storage.write(
        key: _key(plantId, inverterId),
        value: jsonEncode(choice.toJson()),
      );
    } catch (_) {
      // Preferences are a convenience; never block the screen on them.
    }
  }
}
