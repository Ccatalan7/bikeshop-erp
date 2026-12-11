import 'website_block_definition.dart';
import 'website_block_measure.dart';
import 'website_responsive_authoring.dart';

/// The two parts of the site every page has.
enum WebsiteSitePart {
  header,
  footer;

  /// What the editor's page and its panel call it.
  String get id => name;

  static WebsiteSitePart? of(String? id) => switch (id) {
    'header' => header,
    'footer' => footer,
    _ => null,
  };
}

/// The sizes of the site's header and footer that a person changes, as
/// those of any block (`websiteBlockDesignMeasures`; owner, 2026-12-10:
/// «¿por qué hay tantas cosas fijas?»). Each is a setting of the site
/// (`website_settings`) with its design's value as its default.
///
/// The header is drawn another way under 1.080 px and the footer under 800
/// (a button opens the menu, the columns fold), so each has sizes of its own
/// there: with the editor on a tablet or a phone those are the ones in hand.
List<WebsiteBlockFieldSchema> websiteSiteMeasures(
  WebsiteSitePart part, {
  required bool narrow,
}) => switch (part) {
  WebsiteSitePart.header => narrow ? _narrowHeader : _header,
  WebsiteSitePart.footer => narrow ? _narrowFooter : _footer,
};

/// Every size of [part], on wide and narrow screens.
List<WebsiteBlockFieldSchema> websiteSitePartFields(WebsiteSitePart part) => [
  ...websiteSiteMeasures(part, narrow: false),
  ...websiteSiteMeasures(part, narrow: true),
];

/// The size of [part] called [key] with what [setting] holds of it: the
/// site's own or the design's.
double websiteSiteMeasure(
  WebsiteSitePart part,
  String key,
  String Function(String key) setting,
) {
  final field = websiteSitePartFields(part).firstWhere((f) => f.key == key);
  return websiteBlockMeasureValue(field, {key: setting(key)}) ??
      (field.defaultValue as num).toDouble();
}

/// What the site's [setting] values hold of the header's and the footer's
/// sizes, as the properties their stylesheet reads.
String websiteSiteMeasuresCss(String Function(String key) setting) => [
  for (final part in WebsiteSitePart.values)
    ...websiteBlockMeasureVars(websiteSitePartFields(part), {
      for (final field in websiteSitePartFields(part))
        field.key: setting(field.key),
    }),
].join(';');

final List<WebsiteBlockFieldSchema> _header = [
  _size('header_height', 'Alto', '--hd-h', 40, 160, 2, 56),
  _size('header_logo_height', 'Logo', '--hd-logo', 16, 140, 1, 38),
  _size('header_letter', 'Letra del menú', '--hd-tx', 10, 28, 1, 14),
  _size('header_gap', 'Espacio entre enlaces', '--hd-gap', 4, 80, 1, 24),
  _size('header_side', 'Margen a los lados', '--hd-x', 0, 240, 4, 24),
];

final List<WebsiteBlockFieldSchema> _narrowHeader = [
  _size('header_height_narrow', 'Alto', '--hdn-h', 48, 140, 2, 68),
  _size('header_logo_height_narrow', 'Logo', '--hdn-logo', 16, 110, 1, 40),
  _size('header_side_narrow', 'Margen a los lados', '--hdn-x', 4, 80, 2, 16),
];

final List<WebsiteBlockFieldSchema> _footer = [
  _size('footer_width', 'Ancho del contenido', '--ft-w', 640, 1920, 10, 1200),
  _size('footer_space', 'Margen arriba y abajo', '--ft-y', 0, 240, 4, 24),
  _size('footer_logo_height', 'Logo', '--ft-logo', 16, 200, 2, 60),
  _size('footer_letter', 'Letra', '--ft-tx', 10, 28, 1, 14),
  _size('footer_brand', 'Columna del logo', '--ft-brand', 120, 600, 10, 250),
  _size('footer_column', 'Las otras columnas', '--ft-col', 100, 420, 10, 200),
  _size('footer_gap', 'Espacio entre columnas', '--ft-gap', 0, 160, 2, 32),
];

final List<WebsiteBlockFieldSchema> _narrowFooter = [
  _size('footer_space_narrow', 'Margen arriba', '--ftn-y', 0, 160, 4, 32),
  _size('footer_logo_height_narrow', 'Logo', '--ftn-logo', 16, 160, 2, 50),
  _size('footer_letter_narrow', 'Letra', '--ftn-tx', 12, 28, 1, 16),
];

WebsiteBlockFieldSchema _size(
  String key,
  String label,
  String variable,
  num min,
  num max,
  num step,
  num design,
) => WebsiteBlockFieldSchema(
  key: key,
  label: label,
  type: WebsiteBlockFieldType.number,
  min: min,
  max: max,
  step: step,
  defaultValue: design,
  propertyFamily: WebsiteResponsivePropertyFamily.geometry,
  authoringSurfaces: const {
    WebsiteAuthoringSurface.inline,
    WebsiteAuthoringSurface.inspector,
  },
  measure: WebsiteBlockMeasure(variable),
);
