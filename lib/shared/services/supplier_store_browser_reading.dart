/// Lo que el navegador del ERP leyó de la tienda o el portal de un proveedor.
///
/// Vive aparte del navegador a propósito: son reglas de negocio y se prueban
/// sin una pantalla. El navegador entrega hechos (filas de una tabla, tarjetas
/// de una página, la respuesta de la conexión de la tienda) y aquí se decide
/// qué de eso responde la pregunta.
///
/// La regla que gobierna todo: **lo que no se pudo leer nunca es «sin
/// stock»**. Un ingreso pedido, una protección, una tienda en mantención y una
/// página ilegible son estados propios, y el asistente los dice como son.
library;

/// Cómo terminó una lectura. Los nombres de cable son los de
/// `supplier_store_readings.status` (20261213060000).
enum SupplierStoreBrowserStatus {
  /// Leyó y hay ofertas.
  ok,

  /// Leyó, y la tienda no tiene nada con esas palabras.
  noMatches,

  /// El portal pide iniciar sesión y no se pudo entrar solo.
  loginRequired,

  /// Una protección que el navegador no pudo pasar.
  blocked,

  /// No cargó, o está en mantención.
  unreachable,

  /// Cargó, pero no se pudo leer.
  unreadable,
}

extension SupplierStoreBrowserStatusWire on SupplierStoreBrowserStatus {
  String get wireName => switch (this) {
        SupplierStoreBrowserStatus.ok => 'ok',
        SupplierStoreBrowserStatus.noMatches => 'no_matches',
        SupplierStoreBrowserStatus.loginRequired => 'login_required',
        SupplierStoreBrowserStatus.blocked => 'blocked',
        SupplierStoreBrowserStatus.unreachable => 'unreachable',
        SupplierStoreBrowserStatus.unreadable => 'unreadable',
      };

  /// La tienda contestó: con ofertas o sin ellas.
  bool get isGood =>
      this == SupplierStoreBrowserStatus.ok ||
      this == SupplierStoreBrowserStatus.noMatches;
}

/// Cómo leyó el navegador. Son los valores de
/// `supplier_store_readings.browser_method`.
abstract final class SupplierStoreBrowserMethod {
  /// La conexión oficial de la plataforma, pedida desde la página.
  static const String wooCommerce = 'woocommerce_store_api';
  static const String shopify = 'shopify_storefront';
  static const String vtex = 'vtex_catalog';
  static const String prestaShop = 'prestashop_search';

  /// La tabla de resultados de un portal configurado (RBX).
  static const String portalTable = 'portal_table';

  /// La ficha que la tienda publica para Google.
  static const String pageData = 'page_data';

  /// Una tabla de resultados reconocida por sus encabezados.
  static const String pageTable = 'page_table';

  /// Las tarjetas de producto de la página de resultados.
  static const String pageCards = 'page_cards';

  static const List<String> platformApis = <String>[
    wooCommerce,
    shopify,
    vtex,
    prestaShop,
  ];

  static const Set<String> all = <String>{
    wooCommerce,
    shopify,
    vtex,
    prestaShop,
    portalTable,
    pageData,
    pageTable,
    pageCards,
  };
}

/// Una oferta leída. Lo que no se leyó va nulo: nulo no es cero.
class SupplierStoreBrowserOffer {
  const SupplierStoreBrowserOffer({
    required this.name,
    this.sku,
    this.price,
    this.currency,
    this.inStock,
    this.quantity,
    this.url,
    this.brand,
    this.priceNote,
    this.stockText,
    this.partial = false,
  });

  final String name;
  final String? sku;
  final double? price;
  final String? currency;
  final bool? inStock;
  final int? quantity;
  final String? url;
  final String? brand;

  /// Cómo dice la página su precio: «neto», «+ IVA», «IVA incluido».
  final String? priceNote;

  /// Lo que la página dice del stock cuando no se pudo clasificar.
  final String? stockText;

  /// Le falta alguna palabra de la búsqueda: es la más cercana, no
  /// necesariamente el producto.
  final bool partial;

  SupplierStoreBrowserOffer copyWith({bool? partial, String? priceNote}) =>
      SupplierStoreBrowserOffer(
        name: name,
        sku: sku,
        price: price,
        currency: currency,
        inStock: inStock,
        quantity: quantity,
        url: url,
        brand: brand,
        priceNote: priceNote ?? this.priceNote,
        stockText: stockText,
        partial: partial ?? this.partial,
      );

  /// Lo que el lector de la página devolvió para una oferta. Devuelve null si
  /// no trae un nombre: una fila sin nombre no es un producto.
  static SupplierStoreBrowserOffer? fromReader(Object? raw) {
    if (raw is! Map) return null;
    final name = _text(raw['name'], 140);
    if (name == null) return null;
    final price = raw['price'];
    final quantity = raw['quantity'];
    final url = _text(raw['url'], 300);
    final currency = _text(raw['currency'], 3);
    return SupplierStoreBrowserOffer(
      name: name,
      sku: _text(raw['sku'], 64),
      price: price is num && price.isFinite && price >= 0 && price < 1e9
          ? price.toDouble()
          : null,
      currency: currency != null && RegExp(r'^[A-Z]{3}$').hasMatch(currency)
          ? currency
          : null,
      inStock: raw['inStock'] is bool ? raw['inStock'] as bool : null,
      quantity: quantity is num &&
              quantity.isFinite &&
              quantity >= 0 &&
              quantity < 1e6 &&
              quantity == quantity.roundToDouble()
          ? quantity.round()
          : null,
      // Sólo enlaces seguros: es lo que la respuesta puede terminar mostrando.
      url: url != null && url.startsWith('https://') ? url : null,
      brand: _text(raw['brand'], 60),
      priceNote: _text(raw['priceNote'], 40),
      stockText: _text(raw['stockText'], 80),
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'name': name,
        'sku': sku,
        'price': price,
        'currency': currency,
        'inStock': inStock,
        'quantity': quantity,
        'url': url,
        if (brand != null) 'brand': brand,
        if (priceNote != null) 'priceNote': priceNote,
        if (stockText != null) 'stockText': stockText,
        if (partial) 'partial': true,
      };
}

/// El resultado de leer UN proveedor.
/// Con qué sesión se leyó la tienda de un proveedor donde el taller compra
/// con cuenta. Los nombres de cable son los de
/// `supplier_store_readings.account_session` (20261213070000).
///
/// El dueño lo pidió el 2026-12-13: el asistente le mostró los precios
/// públicos de un proveedor donde el taller tiene cuenta mayorista, leídos
/// sin la sesión, y no lo dijo. Un precio viaja siempre con de quién es.
abstract final class SupplierAccountSession {
  /// Se leyó con la sesión de la cuenta: son los precios del taller.
  static const String signedIn = 'signed_in';

  /// Se leyó sin la sesión: son los precios públicos de la tienda.
  static const String signedOut = 'signed_out';

  /// Se intentó entrar con la clave guardada y la sesión no quedó iniciada.
  static const String signInFailed = 'sign_in_failed';

  static const Set<String> all = <String>{signedIn, signedOut, signInFailed};
}

class SupplierStoreBrowserReading {
  const SupplierStoreBrowserReading._({
    required this.status,
    this.method,
    this.offers = const <SupplierStoreBrowserOffer>[],
    this.accountSession,
    this.pageSample,
  });

  /// La tienda contestó. [method] dice cómo se leyó, también cuando no hubo
  /// ofertas: «no tiene» sólo vale si se sabe quién lo dijo.
  factory SupplierStoreBrowserReading.read({
    required String method,
    required List<SupplierStoreBrowserOffer> offers,
  }) {
    assert(SupplierStoreBrowserMethod.all.contains(method));
    final kept = offers.length > maxOffers
        ? offers.sublist(0, maxOffers)
        : List<SupplierStoreBrowserOffer>.of(offers);
    return SupplierStoreBrowserReading._(
      status: kept.isEmpty
          ? SupplierStoreBrowserStatus.noMatches
          : SupplierStoreBrowserStatus.ok,
      method: method,
      offers: List<SupplierStoreBrowserOffer>.unmodifiable(kept),
    );
  }

  /// No se pudo leer, y por qué. Con [pageSample], el armazón de la página
  /// que el lector no entendió.
  const SupplierStoreBrowserReading.failed(
    SupplierStoreBrowserStatus status, {
    Map<String, Object?>? pageSample,
  }) : this._(status: status, pageSample: pageSample);

  /// El tope de la base: `supplier_store_readings.offers` guarda hasta 10.
  static const int maxOffers = 8;

  final SupplierStoreBrowserStatus status;
  final String? method;
  final List<SupplierStoreBrowserOffer> offers;

  /// Con qué sesión se leyó, cuando el taller tiene cuenta con ese proveedor;
  /// null cuando no la tiene. Ver [SupplierAccountSession].
  final String? accountSession;

  /// El armazón de una página de resultados que no se entendió (`samplePage`
  /// del lector): con él se arregla el lector de un portal que sólo se ve
  /// desde el equipo que tiene la sesión. No viaja al asistente.
  final Map<String, Object?>? pageSample;

  /// La misma lectura, con la base del precio que se midió para ese portal
  /// en las ofertas que no la dicen. Lo que la página dice manda.
  SupplierStoreBrowserReading withDefaultPriceNote(String note) =>
      SupplierStoreBrowserReading._(
        status: status,
        method: method,
        offers: List<
            SupplierStoreBrowserOffer>.unmodifiable(<SupplierStoreBrowserOffer>[
          for (final offer in offers)
            offer.priceNote == null && offer.price != null
                ? offer.copyWith(priceNote: note)
                : offer,
        ]),
        accountSession: accountSession,
        pageSample: pageSample,
      );

  /// La misma lectura, diciendo con qué sesión se hizo.
  SupplierStoreBrowserReading withAccountSession(String? session) {
    assert(session == null || SupplierAccountSession.all.contains(session));
    return SupplierStoreBrowserReading._(
      status: status,
      method: method,
      offers: offers,
      accountSession: session,
      pageSample: pageSample,
    );
  }
}

const Set<String> _stopWords = <String>{
  'de', 'del', 'la', 'el', 'los', 'las', 'un', 'una', 'unos', 'para', 'con',
  'sin', 'y', 'o', 'en', 'mm', 'cm', 'v', 'x', 'pulgadas', //
};

const Map<String, String> _accents = <String, String>{
  'á': 'a', 'à': 'a', 'ä': 'a', 'â': 'a', 'ã': 'a', 'é': 'e', 'è': 'e',
  'ë': 'e', 'ê': 'e', 'í': 'i', 'ì': 'i', 'ï': 'i', 'î': 'i', 'ó': 'o',
  'ò': 'o', 'ö': 'o', 'ô': 'o', 'õ': 'o', 'ú': 'u', 'ù': 'u', 'ü': 'u',
  'û': 'u', 'ñ': 'n', 'ç': 'c', //
};

/// Sin tildes, en minúsculas y con un espacio entre palabras: la misma forma
/// con que la base reconoce una búsqueda
/// (`supplier_stock_query_key_internal_v1`).
String supplierStockNormalized(String text) {
  final buffer = StringBuffer();
  for (final rune in text.toLowerCase().runes) {
    final char = String.fromCharCode(rune);
    buffer.write(_accents[char] ?? char);
  }
  return buffer.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// Las palabras que identifican lo buscado, igual que en la base
/// (`supplier_stock_query_tokens_internal_v1`): una unidad suelta («mm», «v»)
/// o un artículo no identifican nada.
List<String> supplierStockQueryTokens(String query) {
  final normalized = supplierStockNormalized(query).replaceAllMapped(
    RegExp(r'([0-9]),([0-9])'),
    (match) => '${match[1]}.${match[2]}',
  );
  final tokens = <String>[];
  for (final token in normalized.split(RegExp(r'[^a-z0-9.]+'))) {
    if (token.isEmpty || _stopWords.contains(token)) continue;
    if (token.length == 1 && !RegExp(r'^[0-9]$').hasMatch(token)) continue;
    tokens.add(token);
    if (tokens.length == 8) break;
  }
  return tokens;
}

bool _hasDigit(String token) => RegExp(r'[0-9]').hasMatch(token);

/// «cadenas» y «cadena», «motores» y «motor»: la misma palabra.
String _singular(String word) {
  if (word.length < 5 || !word.endsWith('s')) return word;
  if (word.endsWith('es') &&
      !RegExp(r'[aeiou]').hasMatch(word[word.length - 3])) {
    return word.substring(0, word.length - 2);
  }
  return word.substring(0, word.length - 1);
}

final RegExp _speedsAsked = RegExp(r'^([0-9]{1,2})v$');

/// Si el nombre trae la medida pedida.
///
/// Las velocidades se preguntan «11v» y un catálogo las escribe a su manera:
/// RBX pone «CADENA … 11 VEL» y «PINON 8 VEL.», otros «11S» o «11 speed».
/// Medido el 2026-12-13: «cadena 11v» leyó las 33 cadenas del portal y
/// contestó «no tiene» porque ninguna decía «11v» tal cual.
bool _hasMeasure(String haystack, String measure) {
  if (haystack.contains(measure)) return true;
  final speeds = _speedsAsked.firstMatch(measure)?.group(1);
  if (speeds == null) return false;
  return RegExp(
    '(^|[^0-9.,/x])$speeds[ -]?'
    '(v|vel|vels|velocidad|velocidades|s|sp|speed|speeds)([^a-z]|\$)',
  ).hasMatch(haystack);
}

/// Ordena y filtra lo leído de una PÁGINA contra lo buscado.
///
/// El buscador de una página trae de más —«cámara 29» devuelve llantas 29— y
/// un portal con el buscador corto se consulta por una sola palabra. Por eso
/// lo que vuelve se compara con todas las palabras:
///
///  * trae todas → es una oferta;
///  * trae las medidas y al menos la mitad de las palabras → es la más
///    cercana, y viaja marcada `partial`;
///  * lo demás no responde la pregunta y se descarta.
///
/// Lo que contesta la conexión de la tienda no pasa por acá: esa búsqueda la
/// hizo la tienda, y la identidad la juzga el asistente.
List<SupplierStoreBrowserOffer> rankSupplierStoreOffers(
  List<SupplierStoreBrowserOffer> offers,
  String query, {
  int limit = SupplierStoreBrowserReading.maxOffers,
}) {
  final tokens = supplierStockQueryTokens(query);
  if (tokens.isEmpty) return const <SupplierStoreBrowserOffer>[];
  final measures = tokens.where(_hasDigit).toList(growable: false);
  final words = tokens
      .where((token) => !_hasDigit(token))
      .map(_singular)
      .toList(growable: false);
  final full = <SupplierStoreBrowserOffer>[];
  final near = <SupplierStoreBrowserOffer>[];
  final seen = <String>{};
  for (final offer in offers) {
    final haystack = supplierStockNormalized(
      <String?>[offer.name, offer.brand, offer.sku]
          .whereType<String>()
          .join(' '),
    );
    final key = '$haystack|${offer.price}';
    if (!seen.add(key)) continue;
    final hasMeasures =
        measures.every((measure) => _hasMeasure(haystack, measure));
    if (!hasMeasures) continue;
    final wordHits = words.where(haystack.contains).length;
    if (wordHits == words.length) {
      full.add(offer.copyWith(partial: false));
    } else if (wordHits * 2 >= words.length &&
        (wordHits > 0 || words.isEmpty)) {
      near.add(offer.copyWith(partial: true));
    }
  }
  final ranked = <SupplierStoreBrowserOffer>[...full, ...near];
  return ranked.length > limit ? ranked.sublist(0, limit) : ranked;
}

/// Qué escribir en el buscador de un portal que acepta pocas letras.
///
/// El de RBX corta en 15 y busca la frase tal cual: «motor sellado 118» no
/// cabe. Se prueba la frase entera si cabe, después su comienzo más largo que
/// quepa, y al final sus palabras de la más larga a la más corta. Lo que
/// vuelve de una búsqueda más ancha se filtra con [rankSupplierStoreOffers].
List<String> supplierPortalSearchTerms(
  String query, {
  required int termLimit,
  int maxTerms = 3,
}) {
  final limit = termLimit < 2 ? 2 : termLimit;
  final cleaned = query.trim().replaceAll(RegExp(r'\s+'), ' ');
  final words = cleaned.split(' ').where((word) => word.isNotEmpty).toList();
  final terms = <String>[];
  void add(String term) {
    final value = term.trim();
    if (value.length < 2 || value.length > limit) return;
    if (terms.any((known) => known.toLowerCase() == value.toLowerCase())) {
      return;
    }
    terms.add(value);
  }

  add(cleaned);
  for (var count = words.length - 1; count >= 2; count -= 1) {
    add(words.sublist(0, count).join(' '));
  }
  final single = words
      .where((word) => !_stopWords.contains(supplierStockNormalized(word)))
      .where((word) => !_hasDigit(word))
      .toList()
    ..sort((left, right) => right.length.compareTo(left.length));
  single.forEach(add);
  // Una medida sola («118») trae el catálogo entero de esa medida; sólo sirve
  // cuando no hay ninguna palabra con que buscar.
  if (terms.isEmpty) {
    words.where(_hasDigit).forEach(add);
  }
  return terms.length > maxTerms ? terms.sublist(0, maxTerms) : terms;
}

/// Qué escribir en un buscador que sólo encuentra los nombres que EMPIEZAN
/// con lo escrito (medido en RBX el 2026-12-13).
///
/// Va el comienzo de la frase, del más largo al más corto: «camara 29
/// presta», «camara 29», «camara». Cada uno en singular primero —el portal
/// nombra «PASTILLA», y «pastillas» no trae nada— y sin tildes ni eñes, que
/// ese buscador tampoco encuentra («piñon» no, «pinon» sí). Al final, otras
/// palabras como comienzo, por si la frase partía con la marca («shimano
/// cadena 11v» → «cadena»). Lo que vuelve se filtra con
/// [rankSupplierStoreOffers].
///
/// Con [enyeFirst] cada comienzo va primero con su eñe y después sin ella:
/// el mismo catálogo tiene «PIÑON 8 VEL.» y «PINON 6 VEL.», escritos por
/// personas distintas. Sólo sirve donde la dirección lleva la eñe en la
/// codificación del portal.
List<String> supplierPortalPrefixTerms(
  String query, {
  required int termLimit,
  int maxTerms = 8,
  bool enyeFirst = false,
}) {
  final limit = termLimit < 2 ? 2 : termLimit;
  List<String> words(String normalized) => normalized
      .split(' ')
      .where((word) =>
          word.isNotEmpty &&
          !_stopWords.contains(supplierStockNormalized(word)))
      .toList(growable: false);
  List<String> singulars(List<String> typed) => <String>[
        for (final word in typed) _hasDigit(word) ? word : _singular(word),
      ];
  final plain = words(supplierStockNormalized(query));
  if (plain.isEmpty) return const <String>[];
  final spelled = enyeFirst ? words(_normalizedKeepingEnye(query)) : plain;
  final terms = <String>[];
  void add(String term) {
    if (term.length < 2 || term.length > limit || terms.contains(term)) return;
    terms.add(term);
  }

  // Un nombre de catálogo rara vez empieza con más de cuatro palabras de la
  // pregunta en el mismo orden: probar más largo sólo gasta cargas.
  final longest = plain.length < 4 ? plain.length : 4;
  for (var count = longest; count >= 1; count -= 1) {
    for (final typed in <List<String>>[spelled, plain]) {
      if (typed.length < count) continue;
      add(singulars(typed).sublist(0, count).join(' '));
      add(typed.sublist(0, count).join(' '));
    }
  }
  final singular = singulars(spelled);
  final heads = <String>[
    for (var index = 1; index < singular.length; index += 1)
      if (!_hasDigit(singular[index]) && singular[index].length >= 4)
        singular[index],
  ]..sort((left, right) => right.length.compareTo(left.length));
  heads.take(2).forEach(add);
  return terms.length > maxTerms ? terms.sublist(0, maxTerms) : terms;
}

/// Como [supplierStockNormalized], pero la eñe se queda.
String _normalizedKeepingEnye(String text) {
  final buffer = StringBuffer();
  for (final rune in text.toLowerCase().runes) {
    final char = String.fromCharCode(rune);
    buffer.write(char == 'ñ' ? char : _accents[char] ?? char);
  }
  return buffer.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// Cómo nombra el portal lo que la pregunta nombra de otra forma, según las
/// familias configuradas en su sonda: en RBX un «motor» o «movimiento
/// central» se llama «eje sellado».
///
/// Devuelve qué buscar y contra qué comparar lo que vuelva: la misma
/// pregunta con el nombre del portal en vez del propio, para que una fila
/// «EJE SELLADO 68MM … 118MM» cuente como lo pedido y no como «la más
/// cercana».
List<({String term, String rankQuery})> supplierPortalConfiguredNames(
  String query,
  Iterable<({List<String> identityTerms, List<String> searchTerms})> families,
) {
  final asked = supplierStockNormalized(query);
  final names = <({String term, String rankQuery})>[];
  for (final family in families) {
    final known = family.identityTerms
        .map(supplierStockNormalized)
        .where((term) => term.isNotEmpty)
        .toList()
      ..sort((left, right) => right.length.compareTo(left.length));
    for (final own in known) {
      final whole = RegExp('(^| )${RegExp.escape(own)}( |\$)');
      final match = whole.firstMatch(asked);
      if (match == null) continue;
      for (final named in family.searchTerms.map(supplierStockNormalized)) {
        if (named.isEmpty) continue;
        final rankQuery = asked
            .replaceRange(match.start, match.end, ' $named ')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
        if (names.every((known) => known.term != named)) {
          names.add((term: named, rankQuery: rankQuery));
        }
      }
      break;
    }
  }
  return names;
}

/// Las medidas de aro que los catálogos chilenos escriben con la palabra
/// «aro» delante: «CAMARA ARO 29X2.10», «NEUMATICO ARO 27.5».
const Set<String> _wheelSizes = <String>{
  '12', '14', '16', '18', '20', '24', '26', '27.5', '27,5', '28', '29', //
};

/// Otras formas de pedirle lo mismo a la búsqueda de una tienda, cuando la
/// frase tal cual no trajo nada, en orden: como la escriben los catálogos
/// chilenos («cámara aro 29») y sin las palabras con números.
///
/// Medido el 2026-12-13 en el portal mayorista de un proveedor (WooCommerce):
/// «camara 29» no trae nada y «camara aro 29» trae las ocho cámaras 29 que
/// tiene. Antes se probaba sólo «camara», que trae las primeras veinte cámaras
/// de cualquier aro, y esas viajaban como respuesta. Lo que vuelve de una de
/// estas búsquedas se filtra con [rankSupplierStoreOffers] contra la frase
/// pedida.
List<String> supplierStoreQueryVariants(String query) {
  final words = query
      .trim()
      .split(RegExp(r'\s+'))
      .where((word) => word.isNotEmpty)
      .toList(growable: false);
  final normalized = words.map(supplierStockNormalized).toList(growable: false);
  final variants = <String>[];
  if (!normalized.contains('aro')) {
    final index = normalized.indexWhere(_wheelSizes.contains);
    if (index > 0) {
      variants.add(<String>[
        ...words.sublist(0, index),
        'aro',
        ...words.sublist(index),
      ].join(' '));
    }
  }
  final relaxed = supplierStoreRelaxedQuery(query);
  if (relaxed != null && !variants.contains(relaxed)) variants.add(relaxed);
  return variants;
}

/// La misma frase sin tildes ni eñes, como la escribe quien teclea sin
/// ellas, o null si no tenía ninguna. Medido el 2026-12-13: el buscador de
/// Andes Industrial (por ruta) contesta una página vacía a «cámara 29» y trae
/// ocho cámaras a «camara 29», aunque sus nombres digan «CÁMARA».
String? supplierStorePlainQuery(String query) {
  final buffer = StringBuffer();
  for (final rune in query.trim().runes) {
    final char = String.fromCharCode(rune);
    final lower = char.toLowerCase();
    final plain = _accents[lower];
    if (plain == null) {
      buffer.write(char);
    } else {
      buffer.write(char == lower ? plain : plain.toUpperCase());
    }
  }
  final plain = buffer.toString();
  return plain == query.trim() ? null : plain;
}

/// La búsqueda de una tienda suele no calzar «68/118mm» con «118»: si la
/// frase entera no trae nada, se prueba una vez sin las palabras con números.
String? supplierStoreRelaxedQuery(String query) {
  final words = query
      .trim()
      .split(RegExp(r'\s+'))
      .where((word) => word.isNotEmpty && !_hasDigit(word));
  final relaxed = words.join(' ').trim();
  return relaxed.length >= 2 && relaxed != query.trim() ? relaxed : null;
}

String? _text(Object? raw, int max) {
  if (raw is! String) return null;
  final value = raw
      .replaceAll(RegExp(r'[\u0000-\u001f\u007f]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (value.isEmpty) return null;
  return value.length > max ? value.substring(0, max) : value;
}
