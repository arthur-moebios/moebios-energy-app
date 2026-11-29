import 'dart:io';

import 'package:flutter/services.dart';

/// The Roboto of the Flutter SDK, when it is on this machine; empty when not.
/// The font of the tests is as wide as it is tall, so widths only mean
/// something with real letters.
List<File> _robotoFiles() {
  final candidates = <String>[
    ?Platform.environment['FLUTTER_ROOT'],
    if (Platform.resolvedExecutable.contains('/bin/cache/'))
      Platform.resolvedExecutable.split('/bin/cache/').first,
  ];
  for (final root in candidates) {
    final files = [
      for (final weight in ['Regular', 'Medium', 'Bold', 'Black', 'Light'])
        File('$root/bin/cache/artifacts/material_fonts/Roboto-$weight.ttf'),
    ];
    if (files.every((file) => file.existsSync())) {
      return files;
    }
  }
  return const [];
}

final List<File> _roboto = _robotoFiles();

/// Non-null (the reason) when the SDK Roboto is not here: pass it to `skip:`.
final String? robotoMissing = _roboto.isEmpty
    ? 'the SDK Roboto font is not here'
    : null;

/// Loads Roboto as the font of the tests; does nothing when it is missing.
Future<void> loadRoboto() async {
  if (_roboto.isEmpty) {
    return;
  }
  final loader = FontLoader('Roboto');
  for (final file in _roboto) {
    loader.addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())));
  }
  await loader.load();
}
