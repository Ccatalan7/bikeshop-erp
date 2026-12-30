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

/// La versión del lector que hace las lecturas, la misma de
/// `assets/browser/supplier_store_reader.js`. Viaja con cada una: un «no
/// tiene» vale según quién lo leyó, y en una tienda puede haber computadores
/// con versiones distintas del ERP (2026-12-14).
const String supplierStoreReaderVersion = '1.4.0';

/// Cómo terminó una lectura. Los nombres de cable son los de
/// `supplier_store_readings.status` (20261214170000).
enum SupplierStoreBrowserStatus {
  /// Leyó y hay ofertas.
  ok,

  /// Leyó, y la tienda no tiene nada con esas palabras.
  noMatches,

  /// El portal pide iniciar sesión y no se pudo entrar solo.
  loginRequired,

  /// Una protección que el navegador no pudo pasar.
  blocked,

  /// No cargó desde este equipo. Puede abrir desde otro.
  unreachable,

  /// El sitio contestó con un error suyo, o está en mantención: está caído
  /// para todos.
  siteDown,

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
        SupplierStoreBrowserStatus.siteDown => 'site_down',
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

  SupplierStoreBrowserOffer copyWith({
    bool? partial,
    String? priceNote,
    String? sku,
  }) =>
      SupplierStoreBrowserOffer(
        name: name,
        sku: sku ?? this.sku,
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

/// El mismo código escrito por dos personas: «ABC 12» y «abc12». La regla es la
/// de la base (`supplier_store_same_code_internal`).
bool supplierStoreSameCode(String? theirs, String ours) {
  String plain(String? code) =>
      (code ?? '').toLowerCase().replaceAll(RegExp(r'\s+'), '');
  return plain(theirs).isNotEmpty && plain(theirs) == plain(ours);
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

/// Las velocidades de un nombre: «11 VEL», «11S», «5/6/7 Velocidades».
final RegExp _speedsWritten = RegExp(
  r'(?:^|[^0-9.,/x])((?:[0-9]{1,2}[/-])*[0-9]{1,2})[ -]?'
  r'(?:v|vel|vels|velocidad|velocidades|s|sp|speed|speeds)(?![a-z])',
);

/// Un texto listo para buscarle medidas: «29 x 2,10» y «29X2.1» quedan
/// iguales, con el decimal en punto, sin ceros de más y sin espacios entre
/// las cifras de una misma medida.
String _measureText(String normalized) => normalized
    .replaceAll('×', 'x')
    .replaceAllMapped(
      RegExp(r'([0-9]),([0-9]{1,2})(?![0-9])'),
      (match) => '${match[1]}.${match[2]}',
    )
    .replaceAllMapped(
      RegExp(r'([0-9]) ?x ?(?=[0-9])'),
      (match) => '${match[1]}x',
    )
    .replaceAllMapped(
      RegExp(r'([0-9]\.[0-9])0(?![0-9])'),
      (match) => match[1]!,
    )
    .replaceAllMapped(
      RegExp(r'([0-9])\.0(?![0-9])'),
      (match) => match[1]!,
    );

/// Si el nombre trae la medida pedida.
///
/// **Los números se comparan enteros:** «29» no está en el código «25329» ni
/// en «129», y «27» no es «27.5». Encontrado el 2026-12-14 con un proveedor
/// de códigos de cinco cifras: buscando el 29 dentro de cualquier número, una
/// cámara aro 26 de código 22934 salía como cámara 29.
///
/// Las velocidades se preguntan «11v» y un catálogo las escribe a su manera:
/// RBX pone «CADENA … 11 VEL» y «PINON 8 VEL.», otros «11S» o «11 speed», y
/// una cadena que sirve para varias dice «5/6/7 Velocidades».
/// Medido el 2026-12-13: «cadena 11v» leyó las 33 cadenas del portal y
/// contestó «no tiene» porque ninguna decía «11v» tal cual.
bool _hasMeasure(String measureText, String measure) {
  // «700c» es la rueda 700, que un neumático escribe «700x25c».
  final wanted = measure == '700c' ? '700' : _measureText(measure);
  // Una cifra sola puede ser parte de una fracción: «1 1/8» también se
  // escribe «1.1/8». De ahí en adelante, un punto la hace otro número.
  final single = wanted.length == 1;
  final before = !RegExp(r'^[0-9]').hasMatch(wanted)
      ? ''
      : single
          ? r'(?:^|[^0-9])'
          : r'(?:^\.?|[^0-9.]\.?)';
  final after = !RegExp(r'[0-9]$').hasMatch(wanted)
      ? ''
      : single
          ? r'(?![0-9])'
          : r'(?![0-9])(?!\.[0-9])';
  if (RegExp('$before${RegExp.escape(wanted)}$after').hasMatch(measureText)) {
    return true;
  }
  final speeds = int.tryParse(_speedsAsked.firstMatch(measure)?.group(1) ?? '');
  if (speeds == null) return false;
  for (final written in _speedsWritten.allMatches(measureText)) {
    final text = written.group(1)!;
    final listed = text.split(RegExp(r'[/-]')).map(int.parse).toList();
    if (listed.contains(speeds)) return true;
    // «6-8 velocidades» va de la 6 a la 8; «7/8» son esas dos.
    if (listed.length == 2 &&
        text.contains('-') &&
        listed.first < speeds &&
        speeds < listed.last) {
      return true;
    }
  }
  return false;
}

/// Una cámara se vende para un rango de anchos: «700X25/38C» le sirve a un
/// neumático de 32, y «700X18 25» a uno de 25. Medido el 2026-12-14: a «camara
/// 700x25» un proveedor «no tenía» la 700x18/25.
///
/// Null si no se pregunta por una cámara con su rueda y su ancho.
({String wheel, double width})? _tubeAsked(String query) {
  final normalized = supplierStockNormalized(query);
  if (!RegExp(r'(?:^| )camaras?(?: |$)').hasMatch(normalized)) return null;
  final match = RegExp(r'([0-9]{2,3}(?:\.5)?)x([0-9]{1,2}(?:\.[0-9]{1,3})?)')
      .firstMatch(_measureText(normalized));
  final width = double.tryParse(match?.group(2) ?? '');
  return match == null || width == null
      ? null
      : (wheel: match.group(1)!, width: width);
}

bool _tubeFits(String measureText, ({String wheel, double width}) asked) {
  // «48mm» después del ancho es el largo de la válvula, no otro ancho.
  final ranges = RegExp(
    '(?:^|[^0-9.])${RegExp.escape(asked.wheel)}x'
    r'([0-9]{1,2}(?:\.[0-9]{1,3})?)c?\s*[-/ ]\s*'
    r'([0-9]{1,2}(?:\.[0-9]{1,3})?)(?![0-9.])(?!\s*mm)',
  );
  for (final range in ranges.allMatches(measureText)) {
    final from = double.parse(range.group(1)!);
    final to = double.parse(range.group(2)!);
    if (from < to && from <= asked.width && asked.width <= to) return true;
  }
  return false;
}

/// Las válvulas como las escriben los catálogos: «A/V», «V/AUTO», «F/V».
final Map<String, RegExp> _valves = <String, RegExp>{
  for (final word in const <String>['auto', 'schrader', 'americana', 'av'])
    word: RegExp(r'(?:^|[^a-z])(?:a/?v|v/?a(?:uto)?|auto|schrader|americana)'
        r'(?![a-z])'),
  for (final word in const <String>['presta', 'francesa', 'fv'])
    word: RegExp(r'(?:^|[^a-z])(?:f/?v|v/?f(?:rancesa)?|presta|francesa)'
        r'(?![a-z])'),
};

/// Si el nombre dice [word]. De una válvula, en cualquiera de sus formas; y
/// «válvula» está dicha en un nombre que ya dice cuál es.
bool _says(String haystack, String word) {
  final valve = _valves[word];
  if (valve != null) return valve.hasMatch(haystack);
  if (haystack.contains(word)) return true;
  return word == 'valvula' &&
      _valves.values.any((pattern) => pattern.hasMatch(haystack));
}

/// Un envase o una cantidad delante del nombre: «JUEGO DE DIRECCIÓN» es la
/// dirección.
const Set<String> _containers = <String>{
  'juego', 'juegos', 'set', 'kit', 'par', 'pares', 'pack', 'conjunto', //
  'caja', 'unidad', 'unidades', 'combo', 'repuesto', 'repuestos',
};

/// Lo que, justo delante de una pieza, nombra otra cosa: una herramienta, un
/// accesorio o un repuesto de esa pieza.
const Set<String> _otherThing = <String>{
  'para', 'p', 'con', 'c', 'cubre', 'corta', 'guia', 'limpia', 'limpiar', //
  'limpiador', 'porta', 'tapa', 'saca', 'tensa', 'tensor', 'protector',
  'soporte', 'parche', 'parches', 'herramienta', 'llave', 'extractor',
  'medidor', 'candado', 'cable', 'piola', 'funda', 'manilla', 'maneta',
  'mando', 'pata', 'tornillo', 'perno', 'tuerca', 'polea', 'roldana',
  'rodamiento', 'resorte', 'adaptador', 'conector', 'union', 'eslabon',
  'aceite', 'lubricante',
};

/// Si el nombre es el de la pieza pedida y no el de algo que la acompaña.
///
/// Todas las palabras están en «LIMPIADOR DE CADENA», «CUBRE CÁMARA ARO
/// 24-26» y en un grupo completo que la trae («PIÑÓN/CAMBIO/CADENA»), y
/// ninguno es una cadena ni una cámara. Medido el 2026-12-14: con «cadena»,
/// tres de los primeros siete resultados de un mayorista eran para limpiarla,
/// y entre los ocho que viajan ocupaban el lugar de las cadenas.
///
/// En español la pieza va primero, salvo la marca o un envase. Lo que no es la
/// pieza no se bota: queda como lo más cercano.
bool _namesThePart(String name, String part) {
  // Una lista de piezas es un grupo; dos nombres con una barra, la misma.
  for (final run in RegExp(r'[a-z]+(?:/[a-z]+){2,}').allMatches(name)) {
    if (run.group(0)!.split('/').any((word) => word.startsWith(part))) {
      return false;
    }
  }
  final words = name
      .split(RegExp(r'[^a-z0-9]+'))
      .where((word) => word.isNotEmpty)
      .toList(growable: false);
  var at = words.indexWhere((word) => word.startsWith(part));
  // «CORTACADENA» la lleva adentro; si no está, la nombra la marca o el
  // código y no hay qué juzgar.
  if (at < 0) return !name.contains(part);
  at -= 1;
  var joined = false;
  while (at >= 0 &&
      const <String>{'de', 'del', 'la', 'el', 'los', 'las'}
          .contains(words[at])) {
    joined = true;
    at -= 1;
  }
  if (at < 0) return true;
  if (joined) return _containers.contains(words[at]);
  return !_otherThing.contains(words[at]);
}

/// Ordena y filtra lo leído de una PÁGINA contra lo buscado.
///
/// El buscador de una página trae de más —«cámara 29» devuelve llantas 29— y
/// un portal con el buscador corto se consulta por una sola palabra. Por eso
/// lo que vuelve se compara con todas las palabras:
///
///  * trae todas, y la pieza pedida es lo que nombra → es una oferta;
///  * trae las medidas y al menos la mitad de las palabras, o nombra la pieza
///    sin serla ([_namesThePart]) → es la más cercana, y viaja marcada
///    `partial`;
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
  final tube = _tubeAsked(query);
  final asksMotorcycle = _motorcycle.hasMatch(supplierStockNormalized(query));
  final full = <SupplierStoreBrowserOffer>[];
  final near = <SupplierStoreBrowserOffer>[];
  final motorcycle = <SupplierStoreBrowserOffer>[];
  final seen = <String>{};
  for (final offer in offers) {
    final haystack = supplierStockNormalized(
      <String?>[offer.name, offer.brand, offer.sku]
          .whereType<String>()
          .join(' '),
    );
    final key = '$haystack|${offer.price}';
    if (!seen.add(key)) continue;
    final measureText = _measureText(haystack);
    final fits = tube != null && _tubeFits(measureText, tube);
    final hasMeasures = measures.every((measure) =>
        _hasMeasure(measureText, measure) ||
        (fits && _isTubeMeasure(measure, tube)));
    if (!hasMeasures) continue;
    final wordHits = words.where((word) => _says(haystack, word)).length;
    if (wordHits == words.length &&
        (words.isEmpty ||
            _namesThePart(supplierStockNormalized(offer.name), words.first))) {
      if (!asksMotorcycle && _motorcycle.hasMatch(haystack)) {
        motorcycle.add(offer.copyWith(partial: true));
      } else {
        full.add(offer.copyWith(partial: false));
      }
    } else if (wordHits * 2 >= words.length &&
        (wordHits > 0 || words.isEmpty)) {
      near.add(offer.copyWith(partial: true));
    }
  }
  final ranked = <SupplierStoreBrowserOffer>[...full, ...near, ...motorcycle];
  return ranked.length > limit ? ranked.sublist(0, limit) : ranked;
}

/// Un repuesto de moto, por lo que su nombre dice. Un mayorista vende los dos,
/// y «pastilla de freno» traía la de una Yamaha entre las de bicicleta
/// (2026-12-14). No se esconde: queda al final, como parecido.
///
/// Sólo marcas y modelos que ninguna pieza de bicicleta lleva en el nombre,
/// comprobado contra el catálogo del taller y el archivo de un mayorista: un
/// código suelto como «NS 180», «CB-531», «HJ-612» o «SX-12» es un candado, un
/// neumático, una herradura o una bicicleta; y «100 cc» es líquido de frenos.
final RegExp _motorcycle = RegExp(
  r'(?:^|[^a-z])(?:yamaha|honda|suzuki|kawasaki|bajaj|zongshen|keeway|lifan|'
  r'loncin|euromot[a-z]*|haojue|takasaki|motocicletas?|motos?|ybr|xtz|'
  r'ktm (?:sx|exc|duke|adventure))(?![a-z])',
);

/// Si una medida de la pregunta es la rueda o el ancho de la cámara pedida:
/// «700x25», o el «2.10» de «29 x 2.10».
bool _isTubeMeasure(String measure, ({String wheel, double width}) tube) {
  final text = _measureText(measure).replaceFirst(RegExp(r'c$'), '');
  final sides = text.split('x');
  return sides.length == 2
      ? sides[0] == tube.wheel && double.tryParse(sides[1]) == tube.width
      : text == tube.wheel || double.tryParse(text) == tube.width;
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
/// frase tal cual no trajo nada, de la más angosta a la más ancha: como la
/// escriben los catálogos chilenos («cámara aro 29»), con la rueda sola
/// («camara 700x25» → «camara 700»), la pieza con sus medidas y la pieza sola.
///
/// Medido el 2026-12-13 en el portal mayorista de un proveedor (WooCommerce):
/// «camara 29» no trae nada y «camara aro 29» trae las ocho cámaras 29 que
/// tiene. Al día siguiente, «camara 29 schrader» tampoco traía nada: en sus
/// nombres es «A/V». Esas búsquedas piden todas las palabras, y una que el
/// catálogo escribe de otra forma las deja en cero.
///
/// Lo que vuelve se filtra con [rankSupplierStoreOffers] contra la frase
/// pedida: antes «camara» sola entregaba las primeras veinte cámaras de
/// cualquier aro como respuesta.
List<String> supplierStoreQueryVariants(String query) {
  final asked = query.trim().replaceAll(RegExp(r'\s+'), ' ');
  final words = asked.split(' ');
  final part = _partWord(asked);
  final wheelAlone = _withWheelAlone(asked);
  final narrowed = part == null
      ? null
      : <String>[part, ...(wheelAlone ?? asked).split(' ').where(_hasDigit)]
          .join(' ');
  final variants = <String>{
    if (_withWheelWord(asked) case final phrase?) phrase,
    <String>[
      for (final word in words) _hasDigit(word) ? word : _singular(word),
    ].join(' '),
    if (wheelAlone != null) ...<String>{
      if (_withWheelWord(wheelAlone) case final phrase?) phrase,
      wheelAlone,
    },
    if (narrowed != null) ...<String>{
      if (_withWheelWord(narrowed) case final phrase?) phrase,
      narrowed,
    },
    if (supplierStoreRelaxedQuery(asked) case final phrase?) phrase,
    if (part != null) part,
  }..removeWhere((phrase) =>
      phrase.length < 2 || phrase.toLowerCase() == asked.toLowerCase());
  return variants.toList(growable: false);
}

/// La palabra que nombra la pieza, en singular: en español va primero, salvo
/// un envase («juego de dirección»). Null si la frase no nombra ninguna.
String? _partWord(String query) {
  for (final word in query.split(RegExp(r'\s+'))) {
    final normalized = supplierStockNormalized(word);
    if (normalized.length < 2 ||
        _hasDigit(word) ||
        _stopWords.contains(normalized) ||
        _containers.contains(normalized)) {
      continue;
    }
    return _singular(word);
  }
  return null;
}

/// «camara 700x25» como «camara 700»: la búsqueda de una tienda no calza
/// «700x25» con «700 X 25/38C» ni con «700X18 25», y la rueda sola trae todas.
/// Null si no trae la rueda pegada a su ancho.
String? _withWheelAlone(String query) {
  final alone = query.replaceFirstMapped(
    RegExp(r'\b([0-9]{2,3}(?:[.,]5)?)\s*[xX×]\s*[0-9]{1,2}(?:[.,][0-9]+)?[cC]?'
        r'(?![0-9])'),
    (match) => match[1]!,
  );
  return alone == query ? null : alone;
}

/// «camara 29» como la escriben los catálogos chilenos, «camara aro 29». Null
/// si ya dice «aro» o no trae la medida de una rueda después del nombre.
String? _withWheelWord(String query) {
  final words = query
      .trim()
      .split(RegExp(r'\s+'))
      .where((word) => word.isNotEmpty)
      .toList(growable: false);
  final normalized = words.map(supplierStockNormalized).toList(growable: false);
  if (normalized.contains('aro')) return null;
  final index = normalized.indexWhere(_wheelSizes.contains);
  if (index <= 0) return null;
  return <String>[
    ...words.sublist(0, index),
    'aro',
    ...words.sublist(index),
  ].join(' ');
}

/// Qué más escribir en el buscador de una PÁGINA cuando la frase no trajo nada.
///
/// Muchas tiendas buscan la frase tal cual dentro del nombre. Medido el
/// 2026-12-14 en la del proveedor al que más cámaras le compra el taller:
/// «camara 29», «camara aro 29» y «cadena 11» no traen nada, y «camara» trae
/// sus 88 cámaras. «No hay» ahí significa «ningún nombre dice eso seguido», no
/// que el producto falte.
///
/// [word] es la primera palabra sola, que en español es la que nombra la
/// pieza: todo lo pedido está en esa lista. En singular («pastillas» no está en
/// «PASTILLA») y sin tildes, y además sin su eñe y con su tilde, porque hay
/// catálogos donde «cámara» y «camara» son palabras distintas. «Juego» o «par»
/// no nombran nada: hay quien vende la misma dirección sin decir «juego».
///
/// [narrower] son formas más angostas, para cuando esa lista es tan larga que
/// no se alcanza a leer entera: con el «aro» que escriben los catálogos y el
/// comienzo de dos palabras. [other] es otra palabra de la frase, por si partía
/// con la marca («shimano cadena 11v»).
///
/// Lo que vuelve se filtra con [rankSupplierStoreOffers] contra la frase
/// pedida.
({List<String> word, List<String> narrower, String? other})
    supplierStorePageVariants(String query) {
  final asked = query.trim().toLowerCase();
  final meaningful = <String>[
    for (final word in asked.split(RegExp(r'\s+')))
      if (word.isNotEmpty &&
          !_hasDigit(word) &&
          !_stopWords.contains(supplierStockNormalized(word)))
        word,
  ];
  final parts = <String>[
    for (final word in meaningful)
      if (!_containers.contains(supplierStockNormalized(word))) word,
  ];
  final typed = parts.isEmpty ? meaningful : parts;
  if (typed.isEmpty) {
    return (word: const <String>[], narrower: const <String>[], other: null);
  }
  final words = <String>[
    for (final word in typed) _singular(_normalizedKeepingEnye(word)),
  ];
  final word = <String>{
    words.first,
    supplierStockNormalized(words.first),
    _singular(typed.first),
  }..removeWhere((term) => term.length < 2 || term == asked);
  final plain = supplierStorePlainQuery(asked) ?? asked;
  final withWheel = _withWheelWord(plain);
  final wheelAlone = _withWheelAlone(plain);
  final narrower = <String>{
    if (withWheel != null) withWheel,
    if (wheelAlone != null) wheelAlone,
    if (words.length > 1) '${words[0]} ${words[1]}',
  }..removeWhere((phrase) => phrase == asked);
  final others = words.skip(1).where((other) => other.length >= 4).toList()
    ..sort((left, right) => right.length.compareTo(left.length));
  return (
    word: word.toList(),
    narrower: narrower.toList(),
    other: others.isEmpty || word.contains(others.first) ? null : others.first,
  );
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
  final words = query.trim().split(RegExp(r'\s+')).where((word) =>
      word.isNotEmpty && !_hasDigit(word) && word.toLowerCase() != 'x');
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
