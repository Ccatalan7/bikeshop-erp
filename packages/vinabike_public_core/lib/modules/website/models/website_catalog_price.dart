import 'dart:math' as math;

import '../../../public_store/models/public_commerce_product_projection.dart';
import 'website_canvas_responsive_document.dart';

/// A price the words of the site take from the catalog instead of carrying
/// it written: the words say where it goes with [placeholder], and their
/// owner (a canvas or slide layer) names the products it is read from.
///
/// Whoever changes the price of a product or a service in the catalog
/// changes it wherever the site says it: nobody rewrites a slide. One rule
/// for the Flutter canvas and the HTML storefront, so both say the same
/// number.
abstract final class WebsiteCatalogPrice {
  /// Where the price goes in the words («Desde {precio}.»).
  static const String placeholder = '{precio}';

  /// The products the price is read from: a list of product ids.
  static const String productIdsKey = 'priceProductIds';

  /// How several products make one price: [sum] or [lowest].
  static const String modeKey = 'priceMode';

  /// How many of a product the price counts, by product id (1 when it does
  /// not say): a pack regulates two brakes, each charged on its own.
  static const String quantitiesKey = 'priceQuantities';

  /// The most of one product a price counts.
  static const int maxQuantity = 99;

  /// What all the products cost together: a pack.
  static const String sum = 'sum';

  /// What the cheapest of the products on sale costs: a «desde».
  static const String lowest = 'lowest';

  /// The products [data] names, in order, without blanks or repeats.
  static List<String> productIds(Map<String, dynamic> data) {
    final raw = data[productIdsKey];
    if (raw is! List) return const [];
    final seen = <String>{};
    return [
      for (final entry in raw)
        if (entry != null)
          if (entry.toString().trim() case final id
              when id.isNotEmpty && seen.add(id))
            id,
    ];
  }

  /// How many of each product [data] counts, by id: only the ones it says,
  /// each from 2 to [maxQuantity] (1 is the default and is left out).
  static Map<String, int> quantities(Map<String, dynamic> data) =>
      decodeQuantities(data[quantitiesKey]) ?? const {};

  /// [raw] as quantities by product id, or `null` when it holds none: the
  /// stored form, and what the editor's binding reads.
  static Map<String, int>? decodeQuantities(Object? raw) {
    if (raw is! Map) return null;
    final quantities = <String, int>{};
    for (final MapEntry(:key, :value) in raw.entries) {
      final id = key?.toString().trim() ?? '';
      final count = switch (value) {
        final num number => number.round(),
        final String text => int.tryParse(text.trim()),
        _ => null,
      };
      if (id.isEmpty || count == null || count < 2) continue;
      quantities[id] = count.clamp(2, maxQuantity);
    }
    return quantities.isEmpty ? null : quantities;
  }

  /// [sum] unless [data] asks for the [lowest]: a price read as a sum by
  /// mistake is plainly too high, one read as the cheapest by mistake
  /// promises less than the store charges.
  static String mode(Map<String, dynamic> data) =>
      data[modeKey]?.toString() == lowest ? lowest : sum;

  /// Whether [words] ask for a price.
  static bool asksFor(String words) => words.contains(placeholder);

  /// What a visitor pays today for the product of [row] (a row of the
  /// public catalog read), as its page says it: the price for the site when
  /// it has one, the catalog's otherwise. `null` when the cart does not take
  /// it today — sold out and not sold with a dispatch time — or when it has
  /// no price («Consultar»): the site never says a price nobody can pay.
  ///
  /// [offer] is what `get_public_sold_out_offers_v1` answers for the
  /// product (`{mode, leadDaysMin, leadDaysMax, maxQuantity}`), for a row
  /// that does not carry it yet; a row the page reads already merged it
  /// (`on_order`, `sold_out_offer`) needs none.
  static double? priceOfRow(Map<String, dynamic> row, {Object? offer}) {
    final mode = offer is Map ? offer['mode'] : null;
    final product = PublicCommerceProductProjection.fromJson(
      offer is Map && (mode == 'on_order' || mode == 'quote')
          ? {
              ...row,
              'sold_out_offer': mode,
              if (mode == 'on_order')
                'on_order': {
                  'leadDaysMin': offer['leadDaysMin'],
                  'leadDaysMax': offer['leadDaysMax'],
                  'maxQuantity': offer['maxQuantity'],
                },
            }
          : row,
    );
    return product.purchasable && product.price.round() > 0
        ? product.price
        : null;
  }

  /// The price [data] asks for with what the site sells today ([priceOf]
  /// gives a product's price by its id, `null` when it cannot be bought):
  /// the sum when every one of its products is there, or the cheapest of
  /// those that are, each times its [quantities]. `null` when it cannot be
  /// said.
  static double? amount(
    Map<String, dynamic> data,
    double? Function(String id) priceOf,
  ) {
    final ids = productIds(data);
    if (ids.isEmpty) return null;
    final counts = quantities(data);
    final prices = <double>[];
    for (final id in ids) {
      final price = priceOf(id);
      if (price != null && price.round() > 0) {
        prices.add(price * (counts[id] ?? 1));
      }
    }
    if (prices.isEmpty) return null;
    if (mode(data) == lowest) return prices.reduce(math.min);
    return prices.length == ids.length
        ? prices.fold<double>(0, (total, price) => total + price)
        : null;
  }

  /// A price as a designed text writes it: `$139.990`, the sign against
  /// the number, where a product card leaves a space between them. Every
  /// slide and piece the owner approved writes it this way, so a typed
  /// price replaced by [placeholder] looks the same.
  static String format(double amount) {
    final digits = amount.round().abs().toString();
    final grouped = StringBuffer();
    for (var index = 0; index < digits.length; index++) {
      if (index > 0 && (digits.length - index) % 3 == 0) grouped.write('.');
      grouped.write(digits[index]);
    }
    return '\$$grouped';
  }

  /// [words] with today's price in its place. Words that ask for none come
  /// back as they are; words that ask for one that cannot be said come back
  /// `null`, and their owner is not shown: the site never prints the
  /// placeholder, nor a price it cannot honor.
  static String? words(
    String words,
    Map<String, dynamic> data,
    double? Function(String id) priceOf,
  ) {
    if (!asksFor(words)) return words;
    final value = amount(data, priceOf);
    return value == null ? null : words.replaceAll(placeholder, format(value));
  }

  /// The key of a canvas layer's words that may carry a price: a text's
  /// `text`, a button's `label`; `null` for the other kinds.
  static String? layerWordsKey(Map<String, dynamic> layer) =>
      switch (WebsiteCanvasLayerKind.fromRaw(layer['type'])) {
        WebsiteCanvasLayerKind.text => 'text',
        WebsiteCanvasLayerKind.button => 'label',
        _ => null,
      };

  /// The products a canvas layer reads its price from: a text's or a
  /// button's, none for the other kinds. The page reads them with the rest
  /// of what its blocks show of the catalog.
  static List<String> layerProductIds(Map<String, dynamic> layer) =>
      layerWordsKey(layer) == null ? const [] : productIds(layer);
}
