import 'package:test/test.dart';
import 'package:vinabike_public_core/public_store/seo/public_guide.dart';

void main() {
  Map<String, dynamic> button(String to, {bool seen = true}) => {
    'block_type': 'button',
    'is_visible': seen,
    'block_data': {
      'label': 'Ver',
      'actions': [
        {'type': 'navigate', 'to': to},
      ],
    },
  };
  Map<String, dynamic> guide(
    String slug, [
    List<Map<String, dynamic>> blocks = const [],
  ]) => {'slug': slug, 'website_blocks': blocks};
  List<Object?> next(
    List<Map<String, dynamic>> guides, {
    List<Map<String, dynamic>> blocks = const [],
  }) => [
    for (final guide in websiteGuidesToReadNext(
      guides,
      slug: 'medidas',
      blocks: blocks,
    ))
      guide['slug'],
  ];

  test('«Sigue leyendo» parte por las guías enlazadas, en los dos sentidos, y '
      'sigue con las más nuevas', () {
    final guides = [
      guide('medidas'),
      guide('romeria'),
      guide('mantencion'),
      guide('pinchazos', [button('/guias/medidas')]),
      guide('frenos'),
    ];
    expect(next(guides), ['pinchazos', 'romeria', 'mantencion', 'frenos']);
    expect(
      next(guides, blocks: [button('https://tienda.cl/guias/frenos#uno')]),
      ['pinchazos', 'frenos', 'romeria', 'mantencion'],
    );
  });

  test('un botón escondido y una guía que se llama parecido no cuentan', () {
    expect(
      next([
        guide('romeria'),
        guide('pinchazos', [button('/guias/medidas', seen: false)]),
        guide('cuadros', [button('/guias/medidas-de-cuadro')]),
      ]),
      ['romeria', 'pinchazos', 'cuadros'],
    );
  });
}
