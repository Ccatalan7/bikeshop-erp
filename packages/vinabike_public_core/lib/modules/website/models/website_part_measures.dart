import 'dart:collection';

import 'website_block_definition.dart';
import 'website_block_measure.dart';
import 'website_responsive_authoring.dart';

/// The parts of the site's pages that are not made of blocks and have sizes
/// a person changes, as those of any block (owner, 2026-12-10: «todo
/// recuadro o elemento del sitio debe ser ajustable»).
enum WebsitePagePart {
  /// The workshop's services: their portada and their closing.
  servicesHero,
  servicesClosing,

  /// A category: its portada and its guide.
  categoryHero,
  categoryGuide,

  /// What a page of the catalog lists, beside its filters.
  catalogList,

  /// The product page: its photos and its technical sheet.
  productBuy,
  productSheet,

  /// The heading of an information page, beside its blocks, of a guide and
  /// the list of them, and of the contact page (`WebsitePageHeading`).
  infoHeading,
  guideHeading,
  contactHeading,
}

/// The sizes of some parts a person changed, each by its field's key.
typedef WebsitePartSizes = Map<String, double>;

/// What [raw] holds of them, in one order whatever order it was stored in.
WebsitePartSizes websitePartSizes(Object? raw) => Map.unmodifiable(
  SplayTreeMap<String, double>.of({
    if (raw is Map)
      for (final MapEntry(:key, :value) in raw.entries)
        if (value is num && value.isFinite) key.toString(): value.toDouble(),
  }),
);

/// [sizes] with the one called [key] as [value] (`null`: the design's).
WebsitePartSizes websitePartSizesWith(
  WebsitePartSizes sizes,
  String key,
  double? value,
) => websitePartSizes({...sizes, key: value});

/// The sizes of [part], each with its design's value as its default.
List<WebsiteBlockFieldSchema> websitePartMeasures(WebsitePagePart part) =>
    _measures[part]!;

/// The style [part] carries for the ones [sizes] has of it.
List<String> websitePartMeasureVars(
  WebsitePagePart part,
  WebsitePartSizes sizes,
) => websiteBlockMeasureVars(websitePartMeasures(part), sizes);

/// How tall a category's portada is, which the page sets too where no one
/// has changed it.
const websiteCategoryHeroHeight = 'heroHeight';

final Map<WebsitePagePart, List<WebsiteBlockFieldSchema>> _measures = {
  WebsitePagePart.servicesHero: [
    _size('heroSpace', 'Margen arriba y abajo', '--pl-hy', 0, 240, 2, 30),
  ],
  WebsitePagePart.servicesClosing: [
    _size('closingSpace', 'Margen arriba y abajo', '--pl-cy', 0, 240, 4, 88),
  ],
  WebsitePagePart.categoryHero: [
    _size(websiteCategoryHeroHeight, 'Alto', '--hero', 80, 700, 2, 180),
  ],
  WebsitePagePart.categoryGuide: [
    _size('guideSpace', 'Margen arriba y abajo', '--gd-y', 0, 240, 4, 60),
  ],
  WebsitePagePart.catalogList: [
    _size('filtersWidth', 'Ancho de los filtros', '--fl-w', 180, 420, 4, 236),
    _size('cardGap', 'Espacio entre tarjetas', '--cd-x', 0, 60, 1, 16),
  ],
  WebsitePagePart.productBuy: [
    _size('photoWidth', 'Ancho de las fotos', '--pd-ph', 40, 75, 1, 62, ''),
  ],
  WebsitePagePart.productSheet: [
    _size('helpWidth', 'Ancho de la tarjeta', '--hp-w', 240, 560, 4, 340),
  ],
  WebsitePagePart.infoHeading: [
    _size('pageWidth', 'Ancho de la página', '--po-w', 720, 1680, 10, 1120),
    _size('sideWidth', 'Ancho de la columna', '--po-s', 160, 480, 4, 240),
    _size('sideGap', 'Espacio entre columnas', '--po-g', 0, 160, 4, 64),
    _size('pageSpace', 'Margen arriba y abajo', '--po-y', 0, 240, 4, 64),
  ],
  WebsitePagePart.guideHeading: [
    _size('columnWidth', 'Ancho de la columna', '--gd-w', 480, 1440, 10, 800),
    _size('spaceAbove', 'Margen arriba', '--gd-t', 0, 240, 4, 32),
    _size('spaceBelow', 'Margen abajo', '--gd-b', 0, 240, 4, 48),
  ],
  WebsitePagePart.contactHeading: [
    _size('headWidth', 'Ancho del texto', '--ph-w', 320, 1440, 10, 1120),
    _size('headAbove', 'Margen arriba', '--ph-t', 0, 240, 4, 40),
    _size('headBelow', 'Margen abajo', '--ph-b', 0, 240, 4, 32),
  ],
};

WebsiteBlockFieldSchema _size(
  String key,
  String label,
  String variable,
  num min,
  num max,
  num step,
  num design, [
  String unit = 'px',
]) => WebsiteBlockFieldSchema(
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
  measure: WebsiteBlockMeasure(variable, unit: unit),
);
