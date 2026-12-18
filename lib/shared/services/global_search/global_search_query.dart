import 'package:flutter/foundation.dart';

import '../../utils/bike_finder_search.dart';
import 'global_search_entry.dart';

/// Prefijos de documento **vivos en producción**, leídos de
/// `get_next_document_number` el 2026-09-17 — no del comentario de
/// `NumberGenerationService`, que todavía dice `AS` para asientos cuando la
/// función publica `AC`.
///
/// El prefijo es por tenant configurable (`p_prefix`), así que esta tabla es el
/// **default** y sirve para interpretar lo que el operador teclea, nunca para
/// generar un número. Un tenant con prefijo propio sigue encontrando su
/// documento por el número, que es lo que la gente recuerda.
const Map<String, String> kGlobalSearchDocumentPrefixes = <String, String>{
  'fv': 'sales_invoice',
  'fc': 'purchase_invoice',
  'pv': 'sales_payment',
  'pc': 'purchase_payment',
  'ac': 'journal_entry',
  'pg': 'mechanic_job',
  'aj': 'stock_adjustment',
  'gto': 'expense',
};

/// Verbos con los que en el taller se pide **hacer** algo, no buscarlo.
///
/// Están en el idioma de la tienda, no en el del ERP: el dueño escribe «hacer
/// una factura», no «crear documento de venta». `emitir` y `sacar` entran por
/// lo mismo.
///
/// **`abrir` no está** (2026-12-18): «abrir facturas» es ir a la lista, y
/// leerlo como «crear» ponía «Nueva factura» primero. Abrir es navegar.
const Set<String> _createVerbs = <String>{
  'nuevo',
  'nueva',
  'crear',
  'agregar',
  'anadir',
  'registrar',
  'hacer',
  'emitir',
  'sacar',
  'anotar',
  'ingresar',
};

/// Palabras que no nombran nada. Las mismas que descarta
/// `global_search_parse_v1` en el servidor: si una de las dos listas cambia,
/// cambian las dos (`test/unit/global_search_query_test.dart`).
const Set<String> kGlobalSearchStopWords = <String>{
  'de', 'del', 'la', 'las', 'el', 'los', 'lo', 'a', 'al', 'en', 'y', 'o', //
  'para', 'por', 'con', 'sin', 'un', 'una', 'unos', 'unas', 'que', 'mi',
  'mis', 'su', 'sus', 'le', 'les', 'me', 'se', 'nos', 'todo', 'todos',
  'todas', 'ver',
};

const List<String> _months = <String>[
  'enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', //
  'septiembre', 'octubre', 'noviembre', 'diciembre',
];

/// Las abreviaturas que no se confunden con otra palabra: «mar» y «may» no.
const Map<String, int> _shortMonths = <String, int>{
  'ene': 1, 'feb': 2, 'abr': 4, 'jun': 6, 'jul': 7, 'ago': 8, 'sept': 9, //
  'oct': 10, 'nov': 11, 'dic': 12,
};

/// La palabra que nombra una clase de registro, en el idioma del taller.
///
/// **Sola es texto; con otra palabra filtra** («gastos paula» trae los
/// gastos de Paula; «gastos» lleva a Gastos y encuentra lo que dice
/// «gastos»). Y aun filtrando, la palabra **también se cumple con el texto**:
/// «bicicletas norte» sigue encontrando al proveedor que se llama así.
const Map<String, Set<GlobalSearchKind>> _kindWords =
    <String, Set<GlobalSearchKind>>{
  'gasto': {GlobalSearchKind.expense},
  'gastos': {GlobalSearchKind.expense},
  'pago': {GlobalSearchKind.payment, GlobalSearchKind.expense},
  'pagos': {GlobalSearchKind.payment, GlobalSearchKind.expense},
  'pague': {GlobalSearchKind.payment, GlobalSearchKind.expense},
  'pagado': {GlobalSearchKind.payment, GlobalSearchKind.expense},
  'pagados': {GlobalSearchKind.payment, GlobalSearchKind.expense},
  'pagada': {GlobalSearchKind.payment, GlobalSearchKind.expense},
  'pagadas': {GlobalSearchKind.payment, GlobalSearchKind.expense},
  'cobro': {GlobalSearchKind.payment, GlobalSearchKind.expense},
  'cobros': {GlobalSearchKind.payment, GlobalSearchKind.expense},
  'compra': {GlobalSearchKind.purchase},
  'compras': {GlobalSearchKind.purchase},
  'venta': {GlobalSearchKind.salesInvoice},
  'ventas': {GlobalSearchKind.salesInvoice},
  'boleta': {GlobalSearchKind.salesInvoice},
  'boletas': {GlobalSearchKind.salesInvoice},
  'factura': {GlobalSearchKind.salesInvoice, GlobalSearchKind.purchase},
  'facturas': {GlobalSearchKind.salesInvoice, GlobalSearchKind.purchase},
  'cliente': {GlobalSearchKind.customer},
  'clientes': {GlobalSearchKind.customer},
  'proveedor': {GlobalSearchKind.supplier},
  'proveedores': {GlobalSearchKind.supplier},
  'proveedora': {GlobalSearchKind.supplier},
  'proveedoras': {GlobalSearchKind.supplier},
  'trabajo': {GlobalSearchKind.job},
  'trabajos': {GlobalSearchKind.job},
  'pega': {GlobalSearchKind.job},
  'pegas': {GlobalSearchKind.job},
  'ot': {GlobalSearchKind.job},
  'bici': {GlobalSearchKind.bike},
  'bicis': {GlobalSearchKind.bike},
  'bicicleta': {GlobalSearchKind.bike},
  'bicicletas': {GlobalSearchKind.bike},
  'producto': {GlobalSearchKind.product},
  'productos': {GlobalSearchKind.product},
  'stock': {GlobalSearchKind.product},
  'marca': {GlobalSearchKind.brand},
  'marcas': {GlobalSearchKind.brand},
  'categoria': {GlobalSearchKind.category},
  'categorias': {GlobalSearchKind.category},
  'banco': {GlobalSearchKind.bank},
  'cartola': {GlobalSearchKind.bank},
  'cartolas': {GlobalSearchKind.bank},
  'transferencia': {GlobalSearchKind.bank},
  'transferencias': {GlobalSearchKind.bank},
  'traspaso': {GlobalSearchKind.bank},
  'traspasos': {GlobalSearchKind.bank},
  'deposito': {GlobalSearchKind.bank},
  'depositos': {GlobalSearchKind.bank},
  'movimiento': {GlobalSearchKind.bank},
  'movimientos': {GlobalSearchKind.bank},
  'chat': {GlobalSearchKind.conversation},
  'chats': {GlobalSearchKind.conversation},
  'conversacion': {GlobalSearchKind.conversation},
  'conversaciones': {GlobalSearchKind.conversation},
  'whatsapp': {GlobalSearchKind.conversation},
  'mensaje': {GlobalSearchKind.conversation},
  'mensajes': {GlobalSearchKind.conversation},
  'archivo': {GlobalSearchKind.attachment},
  'archivos': {GlobalSearchKind.attachment},
  'adjunto': {GlobalSearchKind.attachment},
  'adjuntos': {GlobalSearchKind.attachment},
  'pdf': {GlobalSearchKind.attachment},
  'trabajador': {GlobalSearchKind.employee},
  'trabajadores': {GlobalSearchKind.employee},
  'empleado': {GlobalSearchKind.employee},
  'empleados': {GlobalSearchKind.employee},
};

const Set<String> _payableWords = <String>{'debo', 'debemos', 'adeudo'};
const Set<String> _receivableWords = <String>{
  'deben', 'debe', 'fiado', 'fiados', 'fiada', 'fiadas', //
};
const Set<String> _pendingWords = <String>{
  'pendiente', 'pendientes', 'impaga', 'impagas', 'impago', 'impagos', //
  'deuda', 'deudas', 'saldo', 'saldos',
};
const Set<String> _outOfStockWords = <String>{
  'agotado', 'agotados', 'agotada', 'agotadas', //
};

final RegExp _documentWithPrefix = RegExp(r'^([a-z]{2,3})[\s-]?0*(\d{1,7})$');
final RegExp _bareNumber = RegExp(r'^0*(\d{1,7})$');
final RegExp _rut = RegExp(r'^(\d{7,8})-?([0-9k])$');
final RegExp _phone = RegExp(r'^(?:\+?56)?(9\d{8})$');
final RegExp _separators = RegExp(r'[^a-z0-9]+');
final RegExp _amountShape = RegExp(r'^\$?\s*\d{1,3}(\.\d{3})+$');
final RegExp _dollarAmount = RegExp(r'^\$\s*\d+$');
final RegExp _thousands = RegExp(r'(\d)\.(\d{3})');

/// Una palabra de la consulta, con lo que significa además de su texto.
///
/// Un término se cumple con el texto de la fila **o** con su significado: una
/// clase la cumple la clase de la fila, un mes su fecha, un número su monto.
@immutable
class GlobalSearchTerm {
  const GlobalSearchTerm(
    this.text, {
    this.kinds = const <GlobalSearchKind>{},
    this.month,
    this.year,
    this.amount,
  });

  final String text;

  /// Las clases que nombra («facturas»: venta y compra). Vacío si no nombra
  /// ninguna o si la consulta tiene una sola palabra.
  final Set<GlobalSearchKind> kinds;

  final int? month;
  final int? year;

  /// El número como monto, cuando tiene cuatro cifras o más.
  final int? amount;

  /// Se cumple sólo con texto: es lo que conduce la búsqueda.
  bool get isFree => kinds.isEmpty && month == null && year == null;
}

/// Lo que el operador escribió, ya interpretado.
///
/// El buscador no adivina *qué* quiso decir: mide la **forma** de lo tecleado
/// y la usa para ordenar. `16448` tiene forma de SKU, de número de documento y
/// de monto a la vez, así que las tres lecturas salen y el nivel decide; nunca
/// se descarta una en silencio.
///
/// Las reglas son las de `global_search_parse_v1` en el servidor, que es quien
/// decide qué registros salen: si cambian acá, cambian allá.
@immutable
class GlobalSearchQuery {
  const GlobalSearchQuery({
    required this.raw,
    required this.normalized,
    required this.tokens,
    this.terms = const <GlobalSearchTerm>[],
    this.documentPrefix,
    this.documentNumber,
    this.rut,
    this.phone,
    this.createNoun,
    this.hasCreateVerb = false,
    this.amount,
    this.payable = false,
    this.receivable = false,
    this.stock,
  });

  factory GlobalSearchQuery.parse(String input) {
    final raw = input.trim();
    final normalized =
        normalizeBikeFinderSearch(raw).replaceAll(RegExp(r'\s+'), ' ');
    if (normalized.isEmpty) {
      return GlobalSearchQuery(
        raw: raw,
        normalized: '',
        tokens: const <String>[],
      );
    }

    final tokens = normalized
        .split(_separators)
        .where((token) => token.isNotEmpty)
        .toList(growable: false);

    String? documentPrefix;
    int? documentNumber;
    String? rut;
    String? phone;
    String? createNoun;

    // Un documento se teclea de las tres formas en que se lee en pantalla y en
    // voz: `FV-01035`, `fv 1035` y `1035`. Las tres tienen que llegar al mismo
    // lugar, porque el operador no sabe cuál de ellas es «la correcta».
    final prefixed = _documentWithPrefix.firstMatch(normalized);
    if (prefixed != null &&
        kGlobalSearchDocumentPrefixes.containsKey(prefixed.group(1))) {
      documentPrefix = prefixed.group(1);
      documentNumber = int.tryParse(prefixed.group(2)!);
    } else {
      final bare = _bareNumber.firstMatch(normalized);
      if (bare != null) {
        documentNumber = int.tryParse(bare.group(1)!);
      }
    }

    final compactDigits = normalized.replaceAll(RegExp(r'[.\s]'), '');
    final rutMatch = _rut.firstMatch(compactDigits);
    if (rutMatch != null) {
      rut = '${rutMatch.group(1)}${rutMatch.group(2)}';
    }
    final phoneMatch = _phone.firstMatch(compactDigits);
    if (phoneMatch != null) {
      phone = phoneMatch.group(1);
    }

    final hasCreateVerb =
        tokens.isNotEmpty && _createVerbs.contains(tokens.first);
    if (hasCreateVerb && tokens.length >= 2) {
      final noun = tokens
          .skip(1)
          .where((token) => !kGlobalSearchStopWords.contains(token))
          .join(' ');
      if (noun.isNotEmpty) createNoun = noun;
    }

    int? amount;
    if (_amountShape.hasMatch(normalized) ||
        _dollarAmount.hasMatch(normalized)) {
      amount = int.tryParse(normalized.replaceAll(RegExp(r'[^0-9]'), ''));
    }

    // Las palabras, como las lee el servidor: «123.450» es un número.
    final words = normalized
        .replaceAllMapped(_thousands, (m) => '${m.group(1)}${m.group(2)}')
        .split(_separators)
        .where((word) => word.isNotEmpty)
        .toList(growable: false);

    var payable = false;
    var receivable = false;
    String? stock;
    final kept = <String>[];
    String? previous;
    for (final word in words) {
      // Frases que son un estado: «por pagar», «sin pagar», «por cobrar»,
      // «sin stock», «con stock».
      if (word == 'pagar' && (previous == 'sin' || previous == 'por')) {
        payable = true;
        if (previous == 'sin') receivable = true;
        previous = word;
        continue;
      }
      if (word == 'cobrar' && (previous == 'sin' || previous == 'por')) {
        receivable = true;
        previous = word;
        continue;
      }
      if (word == 'stock' && (previous == 'sin' || previous == 'con')) {
        stock = previous == 'sin' ? 'out' : 'in';
        previous = word;
        continue;
      }
      previous = word;
      if (kGlobalSearchStopWords.contains(word)) continue;
      if (_payableWords.contains(word)) {
        payable = true;
        continue;
      }
      if (_receivableWords.contains(word)) {
        receivable = true;
        continue;
      }
      if (_pendingWords.contains(word)) {
        payable = true;
        receivable = true;
        continue;
      }
      if (_outOfStockWords.contains(word)) {
        stock = 'out';
        continue;
      }
      kept.add(word);
    }

    final many = kept.length >= 2 || payable || receivable || stock != null;
    final terms = <GlobalSearchTerm>[
      for (final word in kept) _termOf(word, many: many),
    ];

    return GlobalSearchQuery(
      raw: raw,
      normalized: normalized,
      tokens: tokens,
      terms: List<GlobalSearchTerm>.unmodifiable(terms),
      documentPrefix: documentPrefix,
      documentNumber: documentNumber,
      rut: rut,
      phone: phone,
      createNoun: createNoun,
      hasCreateVerb: hasCreateVerb,
      amount: amount,
      payable: payable,
      receivable: receivable,
      stock: stock,
    );
  }

  static GlobalSearchTerm _termOf(String word, {required bool many}) {
    final number = RegExp(r'^\d{4,}$').hasMatch(word) ? int.tryParse(word) : null;
    if (many) {
      final index = _months.indexOf(word);
      final month = index >= 0 ? index + 1 : _shortMonths[word];
      if (month != null) return GlobalSearchTerm(word, month: month);
      if (RegExp(r'^20\d{2}$').hasMatch(word)) {
        return GlobalSearchTerm(word, year: int.parse(word));
      }
      final kinds = _kindWords[word];
      if (kinds != null) return GlobalSearchTerm(word, kinds: kinds);
    }
    return GlobalSearchTerm(word, amount: number);
  }

  /// Tal cual se tecleó, para repetirlo en un módulo o en el asistente.
  final String raw;

  /// Plegado: minúsculas, sin tildes y sin `ñ`, con un solo espacio.
  final String normalized;

  /// Todas las palabras, con las vacías. Lo que se compara letra a letra.
  final List<String> tokens;

  /// Las palabras que piden algo, con su significado.
  final List<GlobalSearchTerm> terms;

  /// `fv`, `pg`… cuando la forma lo nombra. `null` cuando el operador escribió
  /// sólo el número, que es lo habitual.
  final String? documentPrefix;

  /// El correlativo sin ceros a la izquierda: `FV-01035` y `1035` dan `1035`.
  final int? documentNumber;

  /// RUT sin puntos ni guion, con dígito verificador.
  final String? rut;

  /// Nueve dígitos del celular chileno, sin `+56`.
  final String? phone;

  /// Lo que se pidió **hacer**: `nueva factura` deja `factura`.
  final String? createNoun;

  /// La consulta empieza con un verbo de crear, aunque todavía no nombre qué.
  ///
  /// Escribir `nuevo` es ya una intención: mientras se teclea la segunda
  /// palabra, la lista no puede pasar de ofrecer acciones a ofrecer navegación
  /// y volver.
  final bool hasCreateVerb;

  /// Un monto escrito como monto: «$123.450», «123.450».
  final int? amount;

  /// «debo», «por pagar»: sólo lo que tiene saldo por pagar.
  final bool payable;

  /// «me deben», «por cobrar»: sólo lo que tiene saldo por cobrar.
  final bool receivable;

  /// `out` («sin stock», «agotado») o `in` («con stock»).
  final String? stock;

  bool get isEmpty => normalized.isEmpty;

  /// Una sola letra no alcanza para afirmar nada: la lista saltaría con cada
  /// tecla.
  bool get isActionable => normalized.length >= 2 || documentNumber != null;

  bool get looksLikeDocument => documentNumber != null;
  bool get looksLikeCreate => hasCreateVerb;
  bool get looksLikeIdentity => rut != null || phone != null;

  /// Pide un estado que sólo cumplen algunos documentos o productos.
  bool get hasState => payable || receivable || stock != null;

  /// Lo escrito sin espacios ni signos: `FV-01035` → `fv01035`.
  String get compact => normalized.replaceAll(RegExp(r'[^a-z0-9]'), '');

  /// Las palabras que sólo se cumplen con texto.
  List<String> get freeWords => <String>[
        for (final term in terms)
          if (term.isFree) term.text,
      ];

  /// Las palabras que piden algo, sin sus significados: la frase con que se
  /// compara un nombre completo. «manual del taller» y «manual taller» dan lo
  /// mismo.
  String get phrase => terms.map((term) => term.text).join(' ');

  /// Las clases que la consulta nombra, cuando filtran.
  Set<GlobalSearchKind> get namedKinds => <GlobalSearchKind>{
        for (final term in terms) ...term.kinds,
      };

  /// Sólo nombra clases («facturas de compra»): la contesta su pantalla.
  bool get onlyNamesKinds =>
      terms.isNotEmpty && terms.every((term) => term.kinds.isNotEmpty);
}

/// La frase de un nombre sin sus palabras vacías: «Manual del taller» →
/// «manual taller». Es la forma en que se compara un nombre entero con lo que
/// se escribió.
String globalSearchPhraseOf(String? value) =>
    normalizeBikeFinderSearch(value)
        .split(_separators)
        .where((word) =>
            word.isNotEmpty && !kGlobalSearchStopWords.contains(word))
        .join(' ');
