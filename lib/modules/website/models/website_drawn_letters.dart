import 'dart:convert';

import 'package:flutter/foundation.dart';

/// How a page draws the letters of one text: the design's, where the text
/// has none of its own; and what can be changed of them there. The page on
/// screen measures it (`vbDraftLetters`).
@immutable
class WebsiteDrawnLetters {
  const WebsiteDrawnLetters({
    required this.size,
    required this.line,
    required this.spacing,
    this.weight = 400,
    this.scale = 1,
    this.color,
    this.aligns = true,
    this.slants = true,
  });

  /// The size it is seen at, in pixels.
  final double size;

  /// The height of its lines, in its size.
  final double line;

  /// The space between its letters, in pixels.
  final double spacing;

  /// The weight the block's design gives it.
  final int weight;

  /// What its block enlarges it by (a gallery's ribbon, by its height).
  final double scale;

  /// The color of it, `#RRGGBB`.
  final String? color;

  /// Whether there is room for its words to go to one side or the other.
  final bool aligns;

  /// Whether the design leaves it upright: one it slants stays so.
  final bool slants;

  /// What the page answers of a text; `null` for one it does not draw.
  static WebsiteDrawnLetters? read(Object? raw) {
    Object? answer = raw;
    if (answer is String) {
      try {
        answer = jsonDecode(answer);
      } on FormatException {
        return null;
      }
    }
    if (answer is! Map) return null;
    final found = answer;
    double number(String key, double rest) => switch (found[key]) {
          final num value when value.isFinite => value.toDouble(),
          _ => rest,
        };
    final size = number('size', 0);
    if (size <= 0) return null;
    final scale = number('scale', 1);
    return WebsiteDrawnLetters(
      size: size,
      line: number('line', 0),
      spacing: number('gap', 0),
      weight: number('weight', 400).round(),
      scale: scale > 0 ? scale : 1,
      color: switch (found['color']) {
        final String color when color.isNotEmpty => color,
        _ => null,
      },
      aligns: found['align'] != false,
      slants: found['slant'] != false,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is WebsiteDrawnLetters &&
      other.size == size &&
      other.line == line &&
      other.spacing == spacing &&
      other.weight == weight &&
      other.scale == scale &&
      other.color == color &&
      other.aligns == aligns &&
      other.slants == slants;

  @override
  int get hashCode =>
      Object.hash(size, line, spacing, weight, scale, color, aligns, slants);
}
