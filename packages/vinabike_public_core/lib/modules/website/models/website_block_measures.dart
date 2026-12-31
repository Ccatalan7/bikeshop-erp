import 'website_block_definition.dart';
import 'website_block_measure.dart';
import 'website_block_type.dart';
import 'website_responsive_authoring.dart';

/// The sizes of every block's design that a person changes
/// ([WebsiteBlockMeasure]): the column its content is in, its cards and
/// photos, and the space between them.
///
/// Owner, 2026-12-10: «toda implementación, recuadro o elemento del sitio
/// debe ser ajustable y se debe ajustar al recuadro de sus contenedores».
/// The sizes were numbers of a stylesheet nobody could change. One table
/// says them all, so a size of one kind has one name, one property and one
/// way of being dragged in every block: the block's definition takes its
/// fields from here, the panel's «Medidas» lists them, the server draws them
/// and the editor's page gives them their handles.
///
/// Each field's default is the design's value at a desktop's width: what
/// the page shows while the block has none. A share (`%`) goes with the
/// width of the block, a length in pixels does not.
List<WebsiteBlockFieldSchema> websiteBlockDesignMeasures(
  WebsiteBlockType type,
) => _measures[type] ?? const [];

final Map<WebsiteBlockType, List<WebsiteBlockFieldSchema>> _measures = {
  WebsiteBlockType.products: [
    _column(1200),
    _size('itemGap', 'Espacio entre productos', '--m-gap', 0, 80, 2, 20),
    _shape('photoHeight', 'Alto de la foto', 50, 160, 100),
  ],
  WebsiteBlockType.categoryGrid: [
    _size('itemGap', 'Espacio entre categorías', '--m-gap', 0, 60, 1, 4),
    _size('largeHeight', 'Alto de las grandes', '--m-large', 160, 800, 10, 380),
    _size('smallHeight', 'Alto de las chicas', '--m-small', 100, 600, 10, 220),
  ],
  WebsiteBlockType.brandLogos: [
    _size('itemGap', 'Espacio entre marcas', '--m-gap', 0, 200, 4, 80),
  ],
  WebsiteBlockType.googleReviews: [
    _size('itemWidth', 'Ancho de cada reseña', '--m-item', 220, 640, 10, 320),
    _size('itemHeight', 'Alto de cada reseña', '--m-tall', 180, 520, 10, 280),
    _size('itemGap', 'Espacio entre reseñas', '--m-gap', 0, 80, 2, 24),
  ],
  WebsiteBlockType.videoBanner: [_column(800, min: 320)],
  WebsiteBlockType.features: [
    _column(1100),
    _size(
      'itemWidth',
      'Ancho de cada tarjeta',
      '--m-item',
      180,
      640,
      10,
      320,
      appliesWhen: const (key: 'layout', values: {'', 'grid', 'cards'}),
    ),
    _size('itemGap', 'Espacio entre elementos', '--m-gap', 0, 80, 2, 24),
  ],
  WebsiteBlockType.about: [
    _column(1200),
    _share('photoWidth', 'Ancho de la foto', 20, 75, 48),
    _shape('photoHeight', 'Alto de la foto', 40, 160, 75),
    _size('columnGap', 'Espacio con el texto', '--m-apart', 0, 160, 4, 48),
  ],
  WebsiteBlockType.stats: [
    _column(1136),
    _size('itemGap', 'Espacio entre cifras', '--m-gap', 0, 120, 2, 28),
  ],
  WebsiteBlockType.services: [
    _column(1136),
    _share('photoWidth', 'Ancho de la foto', 20, 70, 37),
    _shape('photoHeight', 'Alto de la foto', 40, 180, 125),
    _size('columnGap', 'Espacio con la foto', '--m-apart', 0, 160, 4, 56),
  ],
  WebsiteBlockType.pricing: [_column(1136)],
  WebsiteBlockType.testimonials: [
    _column(1136),
    _share('sideWidth', 'Ancho de la nota', 18, 60, 30),
    _size('columnGap', 'Espacio entre columnas', '--m-apart', 0, 160, 4, 72),
  ],
  WebsiteBlockType.gallery: [
    ..._ribbon,
    _column(1136, appliesWhen: _mosaic),
    _size(
      'rowHeight',
      'Alto de cada fila',
      '--m-row',
      80,
      500,
      10,
      230,
      appliesWhen: const (key: 'layout', values: {'', 'masonry'}),
    ),
    _shape(
      'photoHeight',
      'Alto de cada foto',
      40,
      160,
      75,
      appliesWhen: const (key: 'layout', values: {'grid'}),
    ),
    _size(
      'itemGap',
      'Espacio entre fotos',
      '--m-gap',
      0,
      80,
      2,
      12,
      appliesWhen: _mosaic,
    ),
  ],
  WebsiteBlockType.team: [
    _column(1136),
    _size('photoSize', 'Tamaño del retrato', '--m-item', 40, 260, 4, 88),
    _size('itemGap', 'Espacio entre personas', '--m-gap', 0, 120, 2, 28),
  ],
  WebsiteBlockType.faq: [
    _column(1136),
    _share('sideWidth', 'Ancho del título', 18, 60, 32),
    _size('columnGap', 'Espacio entre columnas', '--m-apart', 0, 160, 4, 72),
  ],
  WebsiteBlockType.partnersBanner: [
    _column(1136),
    _size('itemGap', 'Espacio entre nombres', '--m-gap', 0, 160, 4, 48),
  ],
  WebsiteBlockType.cta: [
    _column(1136),
    _share('sideWidth', 'Ancho de los datos', 18, 60, 30),
    _size('columnGap', 'Espacio entre columnas', '--m-apart', 0, 160, 4, 48),
  ],
  WebsiteBlockType.contact: [
    _column(1100),
    _share('sideWidth', 'Ancho del formulario', 35, 75, 60),
    _size('columnGap', 'Espacio entre columnas', '--m-apart', 0, 160, 4, 48),
    _size('itemGap', 'Espacio entre tarjetas', '--m-gap', 0, 80, 2, 24),
  ],
  WebsiteBlockType.route: [
    _column(1136),
    _share('mapWidth', 'Ancho del mapa', 25, 75, 50),
    _size('mapHeight', 'Alto del mapa', '--m-row', 260, 1000, 10, 600),
  ],
  WebsiteBlockType.figure: [_column(1136)],
  WebsiteBlockType.table: [_column(1136)],
};

typedef _When = ({String key, Set<String> values});

const _When _ribbonOnly = (key: 'layout', values: {'ribbon'});
const _When _mosaic = (key: 'layout', values: {'', 'masonry', 'grid'});

/// The column the content is in, as wide as the block at most.
WebsiteBlockFieldSchema _column(
  num design, {
  num min = 480,
  _When? appliesWhen,
}) => _size(
  'contentWidth',
  'Ancho del contenido',
  '--m-col',
  min,
  1920,
  10,
  design,
  appliesWhen: appliesWhen,
);

/// A length in pixels, carried to the page by [variable].
WebsiteBlockFieldSchema _size(
  String key,
  String label,
  String variable,
  num min,
  num max,
  num step,
  num design, {
  String unit = 'px',
  String? helpText,
  _When? appliesWhen,
}) => WebsiteBlockFieldSchema(
  key: key,
  label: label,
  type: WebsiteBlockFieldType.number,
  min: min,
  max: max,
  step: step,
  defaultValue: design,
  helpText: helpText,
  responsivePolicy: WebsiteResponsivePropertyPolicy.responsiveOptional,
  propertyFamily: WebsiteResponsivePropertyFamily.geometry,
  authoringSurfaces: const {
    WebsiteAuthoringSurface.inline,
    WebsiteAuthoringSurface.inspector,
  },
  measure: WebsiteBlockMeasure(variable, unit: unit),
  appliesWhen: appliesWhen,
);

/// A share of the column, in hundredths of its width.
WebsiteBlockFieldSchema _share(
  String key,
  String label,
  num min,
  num max,
  num design,
) => _size(key, label, '--m-side', min, max, 1, design, unit: '%');

/// A shape: one side of a photo in hundredths of the other.
WebsiteBlockFieldSchema _shape(
  String key,
  String label,
  num min,
  num max,
  num design, {
  _When? appliesWhen,
}) => _size(
  key,
  label,
  '--m-shape',
  min,
  max,
  1,
  design,
  unit: '',
  appliesWhen: appliesWhen,
);

/// The gallery's «Cinta»: its text's side, its photos and its pace.
final List<WebsiteBlockFieldSchema> _ribbon = [
  _size(
    'ribbonTextWidth',
    'Ancho del texto',
    '--m-text',
    160,
    900,
    10,
    340,
    appliesWhen: _ribbonOnly,
  ),
  _size(
    'ribbonInset',
    'Margen del texto',
    '--m-inset',
    0,
    320,
    4,
    64,
    appliesWhen: _ribbonOnly,
  ),
  _shape(
    'ribbonPhotoShape',
    'Ancho de cada foto',
    30,
    180,
    56,
    appliesWhen: _ribbonOnly,
  ),
  _size(
    'ribbonGap',
    'Espacio entre fotos',
    '--m-gap',
    0,
    80,
    2,
    16,
    appliesWhen: _ribbonOnly,
  ),
  _size(
    'ribbonSpeed',
    'Segundos por foto',
    '--m-speed',
    2,
    40,
    1,
    13,
    unit: 's',
    appliesWhen: _ribbonOnly,
  ),
];
