import 'package:test/test.dart';
import 'package:vinabike_public_core/modules/website/models/website_figure_content.dart';

/// The «Imagen» block (2026-12-31): a name is placed once, on the picture,
/// and a phone that shows it closer keeps it on the same part.
void main() {
  Map<String, dynamic> block(
    List<Object?> marks, {
    String aspect = 'panorama',
    Object? focalX,
  }) => {
    'image': 'https://cdn.example/neumatico.webp',
    'image_alt': 'El costado de un neumático',
    'aspect': aspect,
    'focalPointX': ?focalX,
    'marks': marks,
  };

  Map<String, Object?> mark(String label, Object? x, {String text = ''}) => {
    'label': label,
    'x': x,
    'y': 40,
    'text': text,
  };

  test('what is written is read, and what is not has a sane rest', () {
    final content = WebsiteFigureContent.fromData({
      ...block([
        mark('Aro', '12,5', text: 'El diámetro.'),
        {'label': '  ', 'x': 10},
        mark('Ancho', 140),
        'nada',
      ]),
      'names_at': 'bottom',
      'placement': 'column',
      'caption': ' Dibujo a escala. ',
    });
    expect(content.isEmpty, isFalse);
    expect(content.aspect, 3);
    expect(content.edgeToEdge, isFalse);
    expect(content.namesBelow, isTrue);
    expect(content.caption, 'Dibujo a escala.');
    // The second has no name; each keeps its place in the stored list.
    expect([for (final mark in content.marks) mark.index], [0, 2]);
    expect(content.marks.first.x, 12.5);
    expect(content.marks.last.x, 100);
    expect([for (final mark in content.explained) mark.label], ['Aro']);

    final empty = WebsiteFigureContent.fromData(const {});
    expect(empty.isEmpty, isTrue);
    expect(empty.edgeToEdge, isTrue);
    expect(empty.aspect, closeTo(16 / 9, 0.001));
    expect((empty.focalX, empty.focalY), (0.5, 0.5));
  });

  test('the names are centred on their part, with room up to half way to '
      'the next', () {
    final content = WebsiteFigureContent.fromData(
      block([mark('C', 80), mark('A', 20), mark('B', 50)]),
    );
    final places = content.places(phone: false);
    expect([for (final place in places) place.mark.label], ['A', 'B', 'C']);
    expect(places[0].x, closeTo(.2, 1e-9));
    // A: 20 to the edge, 15 to half way to B; B: 15 on both sides.
    expect(places[0].room, closeTo(.3, 1e-9));
    expect(places[1].room, closeTo(.3, 1e-9));
    expect(places[2].room, closeTo(.3, 1e-9));
  });

  test('a phone shows a wide picture closer, around its focal point', () {
    final content = WebsiteFigureContent.fromData(
      block([mark('Orilla', 5), mark('Medio', 50), mark('Lado', 65)]),
    );
    // 3:1 on a 1.4:1 frame.
    expect(content.phoneZoom, closeTo(3 / 1.4, 1e-9));
    final window = content.phoneWindow;
    expect(window.width, closeTo(1.4 / 3, 1e-9));
    expect(window.start, closeTo(.5 - 1.4 / 6, 1e-9));
    // The one outside what a phone shows is left out of the picture; the
    // others stay on their part.
    final places = content.places(phone: true);
    expect([for (final place in places) place.mark.label], ['Medio', 'Lado']);
    expect(places.first.x, closeTo(.5, 1e-9));
    expect(places.last.x, closeTo((.65 - window.start) / window.width, 1e-9));

    // Around a focal point at the edge the window stops at it.
    final right = WebsiteFigureContent.fromData(
      block([mark('Medio', 50)], focalX: 1),
    ).phoneWindow;
    expect(right.start + right.width, closeTo(1, 1e-9));
  });

  test('a picture a phone can show whole is not cropped', () {
    final content = WebsiteFigureContent.fromData(
      block([mark('Orilla', 5)], aspect: 'square'),
    );
    expect(content.phoneZoom, 1);
    expect(content.phoneWindow, (start: 0.0, width: 1.0));
    expect(content.places(phone: true), hasLength(1));
  });
}
