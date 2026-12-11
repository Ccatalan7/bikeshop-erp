/// What one button changes of its family's drawing: how many times its size
/// it is drawn, how wide, and its colors. `null`: the design's.
///
/// Owner, 2026-12-10: «¿por qué hay tantas cosas fijas?» and «toda
/// implementación, recuadro o elemento del sitio debe ser ajustable». A
/// button of a slide could be sized and colored and any other one only
/// chosen between three sizes; they are the same kind of thing.
///
/// Kept whole under one key of the button's owner
/// (`WebsiteButtonFields.lookKey`), so a change of it is one write.
class WebsiteButtonLook {
  const WebsiteButtonLook({this.scale, this.width, this.fill, this.ink});

  /// As [raw] keeps it: what is not one of its values, in its range, is
  /// the design's.
  factory WebsiteButtonLook.fromStorage(Object? raw) {
    if (raw is! Map) return none;
    double? number(Object? value, double min, double max) => switch (value) {
      final num number when number.isFinite && number > 0 =>
        number.toDouble().clamp(min, max).toDouble(),
      _ => null,
    };
    final scale = number(raw['scale'], scaleMin, scaleMax);
    return WebsiteButtonLook(
      scale: scale == 1 ? null : scale,
      width: number(raw['width'], widthMin, widthMax),
      fill: colorOf(raw['fill']),
      ink: colorOf(raw['ink']),
    );
  }

  static const none = WebsiteButtonLook();

  static const scaleMin = 0.5;
  static const scaleMax = 3.0;
  static const widthMin = 40.0;
  static const widthMax = 1200.0;

  /// How many times the design's size it is drawn.
  final double? scale;

  /// How wide it is, in the design's pixels.
  final double? width;

  /// What it is filled with, and the color of its letters (and of its edge,
  /// for one that is outlined), as `#RRGGBB`.
  final String? fill;
  final String? ink;

  bool get isDesign =>
      scale == null && width == null && fill == null && ink == null;

  /// What is stored; `null` for the design's.
  Map<String, Object?>? toStorage() => isDesign
      ? null
      : {
          'scale': ?scale,
          'width': ?width,
          'fill': ?fill,
          'ink': ?ink,
        };

  /// [raw] as `#RRGGBB`, or `null` for anything else.
  static String? colorOf(Object? raw) {
    final text = raw is String ? raw.trim().toUpperCase() : '';
    return RegExp(r'^#[0-9A-F]{6}$').hasMatch(text) ? text : null;
  }

  /// The inline style that draws it, over its family's stylesheet: the
  /// colors as `--bk` (its ground) and `--bt` (its letters), which each
  /// family reads where it paints them; '' for the design's.
  String get css {
    String n(double value) {
      final text = value.toStringAsFixed(2);
      return text.contains('.')
          ? text.replaceFirst(RegExp(r'\.?0+$'), '')
          : text;
    }

    final scale = this.scale ?? 1;
    return [
      if (scale != 1) 'zoom:${n(scale)}',
      if (width case final width?) ...[
        'width:${n(width / scale)}px',
        'max-width:100%',
        'box-sizing:border-box',
      ],
      if (fill case final fill?) '--bk:$fill',
      if (ink case final ink?) '--bt:$ink',
    ].join(';');
  }

  @override
  bool operator ==(Object other) =>
      other is WebsiteButtonLook &&
      other.scale == scale &&
      other.width == width &&
      other.fill == fill &&
      other.ink == ink;

  @override
  int get hashCode => Object.hash(scale, width, fill, ink);
}
