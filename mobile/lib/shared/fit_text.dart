import 'package:flutter/material.dart';

/// The biggest letters a drawing takes from the system's text size: its
/// corners have a fixed room, and the same numbers are in the cards around it
/// at full size.
const double drawingMaxTextScale = 1.3;

/// A caption of the drawing, whole: on as many lines as it is given when it
/// has to, and smaller (never below half) when even that is not enough, a long
/// word or a big system font. A word is never broken in the middle and it
/// ends in "…" only when it is hopeless.
class FitText extends StatelessWidget {
  const FitText(
    this.text, {
    required this.style,
    this.maxLines = 1,
    this.textAlign = TextAlign.center,
    super.key,
  });

  final String text;
  final TextStyle? style;
  final int maxLines;
  final TextAlign textAlign;

  /// The sizes tried, from the normal one down.
  static const _steps = [1.0, 0.92, 0.84, 0.76, 0.68, 0.6, 0.52];

  @override
  Widget build(BuildContext context) {
    final base = (style ?? const TextStyle(fontSize: 11));
    final scaler = MediaQuery.textScalerOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final size = base.fontSize ?? 11;

        bool fits(double factor) {
          final sized = base.copyWith(fontSize: size * factor);
          final wrapped = TextPainter(
            text: TextSpan(text: text, style: sized),
            maxLines: maxLines,
            textDirection: TextDirection.ltr,
            textAlign: textAlign,
            textScaler: scaler,
          )..layout(maxWidth: width);
          final tooLong = wrapped.didExceedMaxLines;
          wrapped.dispose();
          if (tooLong) {
            return false;
          }
          // A word wider than the line would be broken in the middle.
          for (final word in text.split(RegExp(r'\s+'))) {
            final single = TextPainter(
              text: TextSpan(text: word, style: sized),
              textDirection: TextDirection.ltr,
              textScaler: scaler,
            )..layout();
            final wide = single.width > width;
            single.dispose();
            if (wide) {
              return false;
            }
          }
          return true;
        }

        var factor = _steps.last;
        for (final step in _steps) {
          if (fits(step)) {
            factor = step;
            break;
          }
        }
        return Text(
          text,
          maxLines: maxLines,
          overflow: TextOverflow.ellipsis,
          textAlign: textAlign,
          style: base.copyWith(fontSize: size * factor),
        );
      },
    );
  }
}
