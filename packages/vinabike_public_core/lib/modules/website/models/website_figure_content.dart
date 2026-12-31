import 'dart:math' as math;

/// The «Imagen» block (2026-12-31, for the guide «Medidas de neumáticos»): a
/// photo or a drawing across the page or in its column, with names over it
/// that point at its parts and, under it, what each one is.
///
/// A name's place is written on the picture as it is on a desktop, in
/// percent of its width and height. A phone shows a wide picture closer,
/// its sides left out around the focal point, and every name keeps its
/// place on the picture. The Flutter canvas and the HTML storefront both
/// place them from here.

/// A name on the picture.
class WebsiteFigureMark {
  const WebsiteFigureMark({
    required this.index,
    required this.label,
    required this.x,
    required this.y,
    this.text = '',
  });

  /// Where it is stored in the block's list of marks.
  final int index;

  /// Short: «Aro», «Ancho en mm».
  final String label;

  /// The part it points at, in percent of the picture.
  final double x;
  final double y;

  /// What it is, under the picture.
  final String text;
}

/// A name placed on the frame a screen shows: its centre and the room it
/// has before its neighbours, in fractions of that frame's width.
class WebsiteFigurePlace {
  const WebsiteFigurePlace({
    required this.mark,
    required this.x,
    required this.room,
  });

  final WebsiteFigureMark mark;
  final double x;
  final double room;
}

/// What an «Imagen» block holds, ready to draw.
class WebsiteFigureContent {
  const WebsiteFigureContent({
    required this.image,
    required this.imageAlt,
    required this.aspect,
    required this.edgeToEdge,
    required this.focalX,
    required this.focalY,
    required this.marks,
    required this.namesBelow,
    required this.caption,
  });

  factory WebsiteFigureContent.fromData(Map<String, dynamic> data) {
    String text(Map<String, dynamic> map, String key) =>
        (map[key] ?? '').toString().trim();
    double percent(Object? raw, double fallback) =>
        (_number(raw) ?? fallback).clamp(0, 100).toDouble();
    return WebsiteFigureContent(
      image: text(data, 'image'),
      imageAlt: text(data, 'image_alt'),
      aspect: aspects[text(data, 'aspect')] ?? aspects[defaultAspect]!,
      edgeToEdge: text(data, 'placement') != 'column',
      focalX: (_number(data['focalPointX']) ?? 0.5).clamp(0, 1).toDouble(),
      focalY: (_number(data['focalPointY']) ?? 0.5).clamp(0, 1).toDouble(),
      marks: [
        if (data['marks'] case final List<Object?> raw)
          for (final (index, item) in raw.indexed)
            if (item is Map &&
                text(Map<String, dynamic>.from(item), 'label').isNotEmpty)
              WebsiteFigureMark(
                index: index,
                label: text(Map<String, dynamic>.from(item), 'label'),
                x: percent(item['x'], 50),
                y: percent(item['y'], 50),
                text: text(Map<String, dynamic>.from(item), 'text'),
              ),
      ],
      namesBelow: text(data, 'names_at') == 'bottom',
      caption: text(data, 'caption'),
    );
  }

  /// The shapes a picture can take, width over height.
  static const Map<String, double> aspects = {
    'panorama': 3,
    'wide': 2,
    'screen': 16 / 9,
    'photo': 3 / 2,
    'square': 1,
  };
  static const String defaultAspect = 'screen';

  /// The widest a picture is on a phone: a wider one is shown closer.
  static const double phoneAspect = 1.4;

  /// How far the names' line is from the picture's edge, in percent of its
  /// height: the names sit outside it and the lines start on it.
  static const double namesInset = 15;

  final String image;
  final String imageAlt;
  final double aspect;
  final bool edgeToEdge;
  final double focalX;
  final double focalY;
  final List<WebsiteFigureMark> marks;

  /// Whether the names go under the picture's parts instead of over them.
  final bool namesBelow;
  final String caption;

  bool get isEmpty => image.isEmpty;

  /// The marks that say something under the picture.
  List<WebsiteFigureMark> get explained => [
    for (final mark in marks)
      if (mark.text.isNotEmpty) mark,
  ];

  /// How many times its frame a phone draws the picture.
  double get phoneZoom => math.max(1, aspect / phoneAspect);

  /// The part of the picture a phone shows: its left edge and its width, in
  /// fractions of the picture.
  ({double start, double width}) get phoneWindow {
    final width = 1 / phoneZoom;
    return (
      start: (focalX - width / 2).clamp(0, 1 - width).toDouble(),
      width: width,
    );
  }

  /// The names a screen shows, from left to right, each with the room it has:
  /// up to half way to its neighbours and to the frame's edges, the same on
  /// both sides so it stays centred on its part. One outside the part of the
  /// picture a phone shows is left out; what it says is still under it.
  List<WebsiteFigurePlace> places({required bool phone}) {
    final window = phone ? phoneWindow : (start: 0.0, width: 1.0);
    final seen =
        <({WebsiteFigureMark mark, double x})>[
            for (final mark in marks)
              (mark: mark, x: (mark.x / 100 - window.start) / window.width),
          ].where((place) => place.x >= 0.02 && place.x <= 0.98).toList()
          ..sort((a, b) => a.x.compareTo(b.x));
    return [
      for (final (i, place) in seen.indexed)
        WebsiteFigurePlace(
          mark: place.mark,
          x: place.x,
          room:
              2 *
              math.min(
                i == 0 ? place.x : (place.x - seen[i - 1].x) / 2,
                i == seen.length - 1
                    ? 1 - place.x
                    : (seen[i + 1].x - place.x) / 2,
              ),
        ),
    ];
  }

  static double? _number(Object? raw) {
    final value = switch (raw) {
      final num number => number.toDouble(),
      final String text => double.tryParse(text.trim().replaceAll(',', '.')),
      _ => null,
    };
    return value != null && value.isFinite ? value : null;
  }
}
