import 'package:flutter/foundation.dart';

import '../../utils/bike_finder_search.dart';
import 'global_search_entry.dart';
import 'global_search_query.dart';
import 'global_search_usage.dart';

/// Qué tan cierto es que una fila es lo que se pidió.
///
/// **El nivel manda; el puntaje sólo ordena dentro del nivel** (2026-12-18).
/// Antes cada evidencia sumaba un bono (+600 identificador, +400 número, +260
/// palabra del título, +180 puerta del módulo…) y muchas evidencias débiles
/// le ganaban a una fuerte: «taller» abría el Manual del taller (415) antes que
/// Trabajos (290), porque «taller» es una palabra de su título y eso valía más
/// que ser la puerta del módulo Taller. Con niveles, nombrar el módulo entero
/// le gana siempre a que una palabra calce, y ninguna cantidad de aperturas
/// salta un nivel: el aprendizaje desempata dentro del suyo, salvo el atajo
/// que la persona confirmó dos veces (ver [GlobalSearchUsage.isShortcut]).
///
/// El orden de este `enum` es el orden de la lista.
enum GlobalSearchTier {
  /// Lo escrito es, completo, la identidad de la fila: su SKU, su RUT, su
  /// código de barras, `FV-01035`.
  identity,

  /// La persona eligió esta fila con esta misma consulta dos veces o más.
  shortcut,

  /// Nombra entera una pantalla, su módulo o uno de sus otros nombres, o pide
  /// crear lo que una acción crea.
  destination,

  /// Un registro determinado: una clase con su contraparte («gastos
  /// paula»), un correlativo suelto (`1035`), un monto exacto, o el nombre
  /// entero de una ficha.
  determined,

  /// Cada palabra es una palabra entera de un mismo nombre: «paula» →
  /// Paula Ejemplo.
  nameWords,

  /// Cada palabra calza entera o como principio, aunque en campos distintos.
  complete,

  /// Calza, pero con un pedazo de palabra o un error de tipeo.
  tolerant,
}

/// Una fila que sobrevivió al filtro, con lo que la ordena.
@immutable
class GlobalSearchResult {
  const GlobalSearchResult({
    required this.entry,
    required this.score,
    this.tier = GlobalSearchTier.complete,
    this.subtier = 0,
  });

  final GlobalSearchEntry entry;
  final GlobalSearchTier tier;

  /// El orden dentro del nivel (0 primero).
  final int subtier;

  /// El parecido de texto más lo aprendido. Desempata dentro del subnivel.
  final int score;
}

/// Las filas de una misma clase, ya recortadas a lo que se muestra.
@immutable
class GlobalSearchGroup {
  const GlobalSearchGroup({
    required this.kind,
    required this.results,
    required this.totalCount,
    this.all = const <GlobalSearchResult>[],
  });

  final GlobalSearchKind kind;
  final List<GlobalSearchResult> results;

  /// Todas las que se conocen de esta clase, ordenadas: lo que muestra el
  /// grupo abierto sin otra consulta mientras alcance.
  final List<GlobalSearchResult> all;

  /// Cuántas hay de verdad: la cuenta del servidor, no las filas que llegaron.
  final int totalCount;

  bool get hasMore => totalCount > results.length;
}

/// El resultado completo de una consulta.
@immutable
class GlobalSearchOutcome {
  const GlobalSearchOutcome({
    required this.query,
    required this.groups,
    required this.flattened,
    required this.usedFuzzyPass,
  });

  static const GlobalSearchOutcome empty = GlobalSearchOutcome(
    query: null,
    groups: <GlobalSearchGroup>[],
    flattened: <GlobalSearchResult>[],
    usedFuzzyPass: false,
  );

  final GlobalSearchQuery? query;
  final List<GlobalSearchGroup> groups;

  /// La misma lista en orden de pantalla: es la que recorre el teclado.
  final List<GlobalSearchResult> flattened;

  /// Hubo que tolerar errores de tipeo para encontrar algo.
  final bool usedFuzzyPass;

  bool get isEmpty => flattened.isEmpty;

  /// Cuántos resultados hay de verdad, sumando la cuenta de cada grupo.
  int get totalCount =>
      groups.fold<int>(0, (sum, group) => sum + group.totalCount);
}

/// Techo por grupo en la lista.
const int kGlobalSearchGroupLimit = 5;

/// Techo de los grupos que acompañan a una respuesta clara: con «paula», la
/// ficha va primero y de sus gastos bastan tres para reconocerlos.
const int kGlobalSearchRelatedLimit = 3;

/// Las fichas: escribir su nombre entero es pedirlas a ellas.
const Set<GlobalSearchKind> _primaryKinds = <GlobalSearchKind>{
  GlobalSearchKind.customer,
  GlobalSearchKind.supplier,
  GlobalSearchKind.product,
  GlobalSearchKind.brand,
  GlobalSearchKind.category,
  GlobalSearchKind.employee,
  GlobalSearchKind.bike,
};

/// Ordena lo que hay contra lo que se acaba de teclear.
///
/// [entries] trae los destinos del menú y del rail (código, se filtran acá) y
/// los registros que el servidor ya admitió para esta misma consulta
/// ([GlobalSearchEntry.fromServer]: no se vuelven a filtrar, el servidor sabe
/// por qué calzan aunque su texto no lo diga, como un gasto de diciembre).
/// [totals] es la cuenta real de cada clase que contestó el servidor.
///
/// Es una función pura: mismas filas y misma consulta dan siempre el mismo
/// orden.
GlobalSearchOutcome rankGlobalSearch({
  required GlobalSearchQuery query,
  required List<GlobalSearchEntry> entries,
  GlobalSearchUsage usage = GlobalSearchUsage.empty,
  Map<GlobalSearchKind, int> totals = const <GlobalSearchKind, int>{},
  DateTime? now,
  int groupLimit = kGlobalSearchGroupLimit,
}) {
  if (!query.isActionable) return GlobalSearchOutcome.empty;
  final resolvedNow = now ?? DateTime.now();

  final learned = usage.learnedIdsFor(query.normalized, now: resolvedNow);
  final scored = <GlobalSearchResult>[];
  var usedFuzzyPass = false;
  for (final entry in entries) {
    final result = _rank(
      query: query,
      entry: entry,
      usage: usage,
      learned: learned.contains(entry.id),
      now: resolvedNow,
    );
    if (result == null) continue;
    if (result.tier == GlobalSearchTier.tolerant) usedFuzzyPass = true;
    scored.add(result);
  }

  scored.sort(compareGlobalSearchResults);

  final byKind = <GlobalSearchKind, List<GlobalSearchResult>>{};
  for (final result in scored) {
    byKind
        .putIfAbsent(result.entry.kind, () => <GlobalSearchResult>[])
        .add(result);
  }

  // Un grupo vale lo que vale su mejor fila: si el mejor cliente le gana al
  // mejor menú, «Clientes» va arriba.
  final ordered = byKind.entries.toList()
    ..sort((left, right) =>
        compareGlobalSearchResults(left.value.first, right.value.first));

  // Cuando la primera fila es una respuesta clara, los demás grupos la
  // acompañan con pocas filas: la lista se lee de un vistazo.
  final clear = scored.isNotEmpty &&
      scored.first.tier.index <= GlobalSearchTier.nameWords.index;

  final groups = <GlobalSearchGroup>[];
  for (var i = 0; i < ordered.length; i++) {
    final bucket = ordered[i];
    final limit = clear && i > 0 && groupLimit > kGlobalSearchRelatedLimit
        ? kGlobalSearchRelatedLimit
        : groupLimit;
    final known = bucket.value.length;
    final total = totals[bucket.key];
    groups.add(
      GlobalSearchGroup(
        kind: bucket.key,
        results: bucket.value.take(limit).toList(growable: false),
        all: List<GlobalSearchResult>.unmodifiable(bucket.value),
        totalCount: total != null && total > known ? total : known,
      ),
    );
  }

  final flattened = <GlobalSearchResult>[
    for (final group in groups) ...group.results,
  ];

  return GlobalSearchOutcome(
    query: query,
    groups: List<GlobalSearchGroup>.unmodifiable(groups),
    flattened: List<GlobalSearchResult>.unmodifiable(flattened),
    usedFuzzyPass: usedFuzzyPass,
  );
}

GlobalSearchResult? _rank({
  required GlobalSearchQuery query,
  required GlobalSearchEntry entry,
  required GlobalSearchUsage usage,
  required bool learned,
  required DateTime now,
}) {
  final words = _wordsFor(query, entry);
  final text = words.join(' ');
  var textScore = text.isEmpty
      ? 0
      : bikeFinderRelationalSearchScore(query: text, fields: entry.fields);

  // Pedir «hacer una factura» no se parece literalmente a «Nueva factura»: el
  // verbo sobra y el sustantivo es lo único que nombra el destino.
  final createNoun = query.createNoun;
  if (entry.kind == GlobalSearchKind.action && createNoun != null) {
    final nounScore = bikeFinderRelationalSearchScore(
        query: createNoun, fields: entry.fields);
    if (nounScore > textScore) textScore = nounScore;
  }

  final admitted = entry.fromServer ||
      textScore > 0 ||
      (text.isEmpty && entry.fromServer) ||
      learned;
  if (!admitted) return null;

  // Nadie pidió crear nada: «clientes» abre la lista, no «Nuevo cliente».
  // Abrir es recuperable en un clic; crear un registro en blanco ensucia.
  if (entry.kind == GlobalSearchKind.action &&
      !query.looksLikeCreate &&
      !learned &&
      textScore > 0) {
    textScore = textScore ~/ 2;
  }

  final placed = _tierOf(query: query, entry: entry, words: words);
  var tier = placed.$1;
  var subtier = placed.$2;

  if (usage.isShortcut(query.normalized, entry.id, now: now) &&
      tier.index > GlobalSearchTier.shortcut.index) {
    tier = GlobalSearchTier.shortcut;
    subtier = 0;
  } else if (learned && textScore == 0 && !entry.fromServer) {
    // Lo aprendido de una reformulación («plata para comprar» y después
    // «disponible») trae la fila aunque su texto no calce, detrás de lo que
    // sí calza.
    tier = GlobalSearchTier.tolerant;
    subtier = 1;
  }

  // Una lista de una clase pedida («gastos paula») va por fecha: abrir un
  // gasto viejo no lo vuelve el más nuevo.
  final bonus = tier == GlobalSearchTier.determined && subtier == 0
      ? 0
      : usage.bonusWithinTier(entry.id, query: query.normalized, now: now);

  return GlobalSearchResult(
    entry: entry,
    tier: tier,
    subtier: subtier,
    score:
        (tier == GlobalSearchTier.determined && subtier == 0 ? 0 : textScore) +
            bonus,
  );
}

/// Las palabras que esta fila tiene que cumplir con su texto.
///
/// Un destino se nombra con letras: «facturas compra» se compara entero con
/// «Facturas de compra». Un registro del servidor ya cumplió las clases, los
/// meses y los montos con sus datos; con su texto sólo se mide lo libre.
List<String> _wordsFor(GlobalSearchQuery query, GlobalSearchEntry entry) {
  if (!entry.fromServer) {
    final words = <String>[for (final term in query.terms) term.text];
    if (words.isNotEmpty) return words;
    // «por cobrar» solo: un destino se compara con lo escrito tal cual.
    return query.tokens;
  }
  return <String>[
    for (final term in query.terms)
      if (term.isFree && !_satisfiedByData(term, entry)) term.text,
  ];
}

/// Un número que es el monto de la fila no tiene por qué estar en su texto.
bool _satisfiedByData(GlobalSearchTerm term, GlobalSearchEntry entry) {
  final amount = term.amount;
  return amount != null && entry.amount != null && entry.amount == amount;
}

(GlobalSearchTier, int) _tierOf({
  required GlobalSearchQuery query,
  required GlobalSearchEntry entry,
  required List<String> words,
}) {
  final compact = query.compact;

  // 0. Identidad.
  if (compact.length >= 3 && entry.exactKeys.contains(compact)) {
    return (GlobalSearchTier.identity, 0);
  }
  final prefix = query.documentPrefix;
  if (prefix != null &&
      entry.isDocument &&
      entry.documentNumber == query.documentNumber &&
      entry.normalizedIdentifier != null &&
      entry.normalizedIdentifier!.startsWith(prefix)) {
    return (GlobalSearchTier.identity, 1);
  }

  final phrase = query.phrase;

  // 2. Destinos.
  if (entry.isDestination) {
    final noun = query.createNoun;
    if (entry.kind == GlobalSearchKind.action &&
        noun != null &&
        entry.names.any((name) => name.endsWith(globalSearchPhraseOf(noun)))) {
      return (GlobalSearchTier.destination, 0);
    }
    if (phrase.isNotEmpty) {
      final module = entry.modulePhrase;
      if (entry.isModuleFrontDoor &&
          module != null &&
          samePhrase(module, phrase)) {
        return (GlobalSearchTier.destination, 1);
      }
      // Una página de Configuración que se llama como algo de todos los días
      // («WhatsApp», «Notificaciones») va después de eso.
      final after = entry.route.startsWith('/settings/') ? 2 : 0;
      if (samePhrase(entry.names.first, phrase)) {
        return (GlobalSearchTier.destination, 2 + after);
      }
      if (entry.names.skip(1).any((name) => samePhrase(name, phrase))) {
        return (GlobalSearchTier.destination, 3 + after);
      }
    }
  } else {
    // 3. Registros determinados.
    final named = query.namedKinds;
    if (named.isNotEmpty && named.contains(entry.kind)) {
      return (GlobalSearchTier.determined, 0);
    }
    final number = query.documentNumber;
    if (prefix == null &&
        number != null &&
        entry.isDocument &&
        entry.documentNumber == number) {
      return (GlobalSearchTier.determined, 1);
    }
    final amount = query.amount ??
        (query.terms.length == 1 ? query.terms.single.amount : null);
    if (amount != null && entry.amount == amount) {
      return (GlobalSearchTier.determined, 2);
    }
    if (phrase.isNotEmpty &&
        entry.names.any((name) => samePhrase(name, phrase))) {
      return (
        GlobalSearchTier.determined,
        _primaryKinds.contains(entry.kind) ? 3 : 4,
      );
    }
  }

  if (words.isEmpty) {
    // Un registro que el servidor trajo sólo por su clase, su fecha o su
    // estado («facturas por cobrar»).
    return (GlobalSearchTier.complete, 0);
  }

  // 4. Cada palabra, entera, en un mismo nombre. El título de un documento
  // (las notas de un gasto) describe, no nombra: «ciclex» no puede subir
  // un despacho por sobre las compras a Ciclex.
  for (final name in entry.isDocument ? const <String>[] : entry.names) {
    final nameWords = name.split(' ');
    if (words.every((word) => nameWords.any((w) => _sameWord(word, w)))) {
      return (GlobalSearchTier.nameWords, entry.isDestination ? 0 : 1);
    }
  }

  // 5. Cada palabra entera o como principio, en cualquier campo.
  final haystackWords = entry.haystack
      .split(RegExp(r'[^a-z0-9]+'))
      .where((word) => word.isNotEmpty)
      .toSet();
  if (words.every(haystackWords.contains)) {
    return (GlobalSearchTier.complete, 0);
  }
  if (words.every((word) => haystackWords.any((w) => w.startsWith(word)))) {
    if (entry.isDestination) return (GlobalSearchTier.complete, 1);
    final nameWords = <String>{
      for (final name in entry.names) ...name.split(' '),
    };
    final namesOnly =
        words.every((word) => nameWords.any((w) => w.startsWith(word)));
    return (GlobalSearchTier.complete, namesOnly ? 2 : 3);
  }

  // 6. Un pedazo o un error de tipeo.
  return (GlobalSearchTier.tolerant, 0);
}

/// Dos frases nombran lo mismo si tienen las mismas palabras, en orden, con
/// o sin plural: «factura de compra» y «facturas de compra»; «proveedor» y
/// «proveedores».
@visibleForTesting
bool samePhrase(String left, String right) {
  if (left == right) return true;
  final a = left.split(' ');
  final b = right.split(' ');
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (!_sameWord(a[i], b[i])) return false;
  }
  return true;
}

bool _sameWord(String left, String right) {
  if (left == right) return true;
  Set<String> forms(String word) => <String>{
        word,
        if (word.length > 3 && word.endsWith('s'))
          word.substring(0, word.length - 1),
        if (word.length > 4 && word.endsWith('es'))
          word.substring(0, word.length - 2),
      };
  return forms(left).intersection(forms(right)).isNotEmpty;
}

/// El orden de la lista: nivel, subnivel, parecido, clase, fecha e id.
int compareGlobalSearchResults(
  GlobalSearchResult left,
  GlobalSearchResult right,
) {
  final byTier = left.tier.index.compareTo(right.tier.index);
  if (byTier != 0) return byTier;

  final bySubtier = left.subtier.compareTo(right.subtier);
  if (bySubtier != 0) return bySubtier;

  final byScore = right.score.compareTo(left.score);
  if (byScore != 0) return byScore;

  final byKind = left.entry.kind.index.compareTo(right.entry.kind.index);
  if (byKind != 0) return byKind;

  final leftWhen = left.entry.occurredAt ?? left.entry.updatedAt;
  final rightWhen = right.entry.occurredAt ?? right.entry.updatedAt;
  if (leftWhen != null && rightWhen != null) {
    final byRecency = rightWhen.compareTo(leftWhen);
    if (byRecency != 0) return byRecency;
  } else if (leftWhen != null) {
    return -1;
  } else if (rightWhen != null) {
    return 1;
  }

  return left.entry.id.compareTo(right.entry.id);
}
