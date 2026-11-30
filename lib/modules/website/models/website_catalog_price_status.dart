import 'package:vinabike_public_core/modules/website/models/website_catalog_price.dart';

/// What the editor says under «Precio del catálogo» of a text or a button
/// ([WebsiteCatalogPrice]): the price the site reads today, or why the site
/// does not show those words. `message` is empty when there is nothing to
/// say; `warns` when the words are not being shown.
///
/// [onSale] is what a visitor pays today for each of [productIds] the cart
/// takes (in stock, or sold with a dispatch time), by id, or `null` while
/// it is being read; [failed] when that read did not answer.
({String message, bool warns}) websiteCatalogPriceStatus({
  required List<String> productIds,
  required String mode,
  required bool asked,
  required Map<String, double>? onSale,
  Map<String, int> quantities = const {},
  bool failed = false,
}) {
  const placeholder = WebsiteCatalogPrice.placeholder;
  if (productIds.isEmpty) {
    return asked
        ? (
            message: 'El texto lleva $placeholder y no hay producto elegido: '
                'el sitio no lo muestra.',
            warns: true,
          )
        : (message: '', warns: false);
  }
  if (!asked) {
    return (
      message: 'Falta escribir $placeholder en el texto: ahí va el precio.',
      warns: true,
    );
  }
  if (failed) {
    return (message: 'No se pudo leer el precio ahora.', warns: true);
  }
  if (onSale == null) return (message: 'Leyendo el precio…', warns: false);
  final missing = productIds.where((id) => onSale[id] == null).length;
  final amount = WebsiteCatalogPrice.amount(
    <String, dynamic>{
      WebsiteCatalogPrice.productIdsKey: productIds,
      WebsiteCatalogPrice.modeKey: mode,
      WebsiteCatalogPrice.quantitiesKey: quantities,
    },
    (id) => onSale[id],
  );
  if (amount == null) {
    return (
      message: productIds.length == 1
          ? 'Hoy el sitio no lo muestra: el producto no se puede comprar '
              '(sin publicar, o agotado y sin despacho a pedido).'
          : 'Hoy el sitio no lo muestra: $missing de ${productIds.length} no '
              'se puede comprar (sin publicar, o agotado y sin despacho a '
              'pedido).',
      warns: true,
    );
  }
  final price = WebsiteCatalogPrice.format(amount);
  return (
    message: missing == 0
        ? 'Hoy se lee $price.'
        : 'Hoy se lee $price ($missing que hoy no se puede comprar no '
            'cuenta).',
    warns: false,
  );
}
