import 'package:flutter/material.dart';

import 'live_models.dart';

/// Colors of the live card and of its "Última hora" chart. They follow the
/// site (grid green, battery red, sun amber, house gray-green, no power dark
/// red) and are lightened on the dark theme so they keep their contrast.
class LivePalette {
  const LivePalette({
    required this.grid,
    required this.battery,
    required this.noGrid,
    required this.sun,
    required this.home,
    required this.hatch,
  });

  static const light = LivePalette(
    grid: Color(0xFF609341),
    battery: Color(0xFFE53935),
    noGrid: Color(0xFFA33529),
    sun: Color(0xFFC9962B),
    home: Color(0xFF5E7165),
    hatch: Color(0xFFFFFFFF),
  );

  static const dark = LivePalette(
    grid: Color(0xFF86BC63),
    battery: Color(0xFFFF6B66),
    noGrid: Color(0xFFD9584A),
    sun: Color(0xFFE5B445),
    home: Color(0xFF9DB3A4),
    hatch: Color(0xFF1B241D),
  );

  /// Mains and healthy things.
  final Color grid;

  /// Energy coming from the battery.
  final Color battery;

  /// No grid: dark red, always drawn with diagonal stripes as well.
  final Color noGrid;

  /// Panels.
  final Color sun;

  /// What the house consumes.
  final Color home;

  /// Color of the stripes drawn over [noGrid].
  final Color hatch;

  static LivePalette of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? dark : light;

  Color colorOf(PowerSource source) => switch (source) {
    PowerSource.grid => grid,
    PowerSource.battery => battery,
    PowerSource.noGrid => noGrid,
  };
}

/// Draws a rectangle with diagonal stripes, the "sem rede" texture.
void paintHatchedRect(Canvas canvas, Rect rect, LivePalette palette) {
  canvas.save();
  canvas.clipRect(rect);
  canvas.drawRect(rect, Paint()..color = palette.noGrid);
  final stripe = Paint()
    ..color = palette.hatch.withValues(alpha: 0.5)
    ..strokeWidth = 1.4;
  const step = 4.5;
  for (
    var x = rect.left - rect.height;
    x < rect.right + rect.height;
    x += step
  ) {
    canvas.drawLine(
      Offset(x, rect.bottom),
      Offset(x + rect.height, rect.top),
      stripe,
    );
  }
  canvas.restore();
}
