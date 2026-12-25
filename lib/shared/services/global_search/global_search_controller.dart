import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../utils/row_search.dart';
import '../../utils/browser_omnibox.dart';
import 'global_search_engine.dart';
import 'global_search_entry.dart';
import 'global_search_index.dart';
import 'global_search_interpretation.dart';
import 'global_search_query.dart';
import 'global_search_usage.dart';

/// Una fila que se recorre con el teclado: un resultado, «N más» de un grupo,
/// lo que propuso Claude o la página web escrita. Todas se abren con Enter.
@immutable
class GlobalSearchRow {
  const GlobalSearchRow.result(GlobalSearchResult this.result)
      : moreOf = null,
        moreCount = 0,
        suggestion = null,
        address = null;

  const GlobalSearchRow.more(GlobalSearchKind this.moreOf, this.moreCount)
      : result = null,
        suggestion = null,
        address = null;

  const GlobalSearchRow.suggestion(GlobalSearchSuggestion this.suggestion)
      : result = null,
        moreOf = null,
        moreCount = 0,
        address = null;

  const GlobalSearchRow.address(GlobalSearchEntry this.address)
      : result = null,
        moreOf = null,
        moreCount = 0,
        suggestion = null;

  final GlobalSearchResult? result;
  final GlobalSearchKind? moreOf;
  final int moreCount;
  final GlobalSearchSuggestion? suggestion;

  /// La página web que se escribió, para abrirla en el navegador del ERP.
  final GlobalSearchEntry? address;

  bool get isMore => moreOf != null;
  bool get isSuggestion => suggestion != null;
  bool get isAddress => address != null;

  /// Lo que identifica la fila aunque la lista se reordene.
  String get key =>
      result?.entry.id ??
      suggestion?.key ??
      address?.id ??
      'more:${moreOf!.name}';
}

/// Lo que dice la fila de una página web escrita, bajo la dirección.
const String kGlobalSearchAddressLabel = 'Abrir en el navegador';

/// La fila de una página web escrita en el buscador (`vinabike.cl`): se abre
/// en el navegador del ERP, como el sitio de un proveedor. `null` cuando lo
/// escrito no es una dirección (`typedWebAddress`).
GlobalSearchEntry? globalSearchAddressEntry(String text) {
  final uri = typedWebAddress(text);
  if (uri == null) return null;
  final url = uri.toString();
  final shown = url
      .replaceFirst(RegExp(r'^https?://', caseSensitive: false), '')
      .replaceFirst(RegExp(r'/$'), '');
  return GlobalSearchEntry(
    kind: GlobalSearchKind.website,
    id: 'address:$url',
    title: shown,
    subtitle: kGlobalSearchAddressLabel,
    route: url,
    browserUrl: url,
  );
}

/// El estado vivo del buscador: qué se escribió, qué contestó el servidor y
/// qué fila abre Enter.
///
/// Los destinos (menú, acciones, rail) son código y se ordenan al instante.
/// Los registros llegan del servidor (`GlobalSearchRecords`) para cada
/// consulta; mientras llega la de ahora, de la respuesta anterior sólo quedan
/// las filas que siguen calzando con lo escrito, y **Enter espera** a la
/// respuesta nueva salvo que lo de arriba ya sea un destino nombrado entero.
class GlobalSearchController extends ChangeNotifier {
  GlobalSearchController({List<GlobalSearchEntry> entries = const []})
      : _destinations = entries;

  List<GlobalSearchEntry> _destinations;
  GlobalSearchServerAnswer? _answer;
  bool _waiting = false;
  GlobalSearchOutcome _outcome = GlobalSearchOutcome.empty;
  GlobalSearchUsage _usage = GlobalSearchUsage.empty;
  String _text = '';
  GlobalSearchEntry? _address;
  String? _highlightKey;
  final Map<GlobalSearchKind, List<GlobalSearchEntry>> _moreRows =
      <GlobalSearchKind, List<GlobalSearchEntry>>{};
  final Set<GlobalSearchKind> _expandedGroups = <GlobalSearchKind>{};

  /// Lo que se escribió y se vio contestado en esta apertura, para aprender
  /// de una reformulación.
  final List<({String query, DateTime at})> _seen =
      <({String query, DateTime at})>[];

  String get text => _text;
  GlobalSearchOutcome get outcome => _outcome;
  GlobalSearchUsage get usage => _usage;

  /// Los destinos del menú, del rail y las acciones.
  List<GlobalSearchEntry> get entries => _destinations;

  bool get hasQuery => _text.trim().isNotEmpty;

  /// Lo escrito es una página web: va arriba de todo y Enter la abre.
  GlobalSearchEntry? get address => _address;

  /// Hay texto suficiente para afirmar algo sobre el resultado.
  bool get hasActionableQuery => GlobalSearchQuery.parse(_text).isActionable;

  /// Se espera la respuesta del servidor para lo escrito ahora.
  bool get isWaiting => _waiting;

  /// Lo que el servidor buscó en vez de lo escrito, porque lo escrito tenía
  /// una letra mal puesta y no encontraba nada. `null` si buscó lo escrito.
  String? get corrected {
    final answer = _answer;
    if (answer == null || answer.text != _text.trim()) return null;
    return _namesAScreen ? null : answer.corrected;
  }

  /// Lo escrito es el nombre de una pantalla, o una palabra entera de su
  /// nombre: no tiene ninguna letra mal puesta. El servidor no conoce el menú
  /// y con «horario» mostraba a los clientes que se llaman Horacio, en vez de
  /// «Horario de atención» (2026-12-25).
  bool get _namesAScreen => rankGlobalSearch(
        query: GlobalSearchQuery.parse(_text),
        entries: _destinations,
      ).flattened.any(
            (row) => row.tier.index <= GlobalSearchTier.nameWords.index,
          );

  /// La respuesta publicada es de lo escrito ahora.
  bool get isSettled => !_waiting;

  /// Las filas en el orden en que se ven: la página web escrita y lo que
  /// propuso Claude arriba, y cada grupo con su «N más» donde corresponde.
  List<GlobalSearchRow> get visibleRows {
    final address = _address;
    final rows = <GlobalSearchRow>[
      if (address != null) GlobalSearchRow.address(address),
      for (final suggestion in interpretedSuggestions)
        GlobalSearchRow.suggestion(suggestion),
    ];
    for (final group in _outcome.groups) {
      final shown = resultsOf(group);
      for (final result in shown) {
        rows.add(GlobalSearchRow.result(result));
      }
      final remaining = group.totalCount - shown.length;
      if (remaining > 0 && !_expandedGroups.contains(group.kind)) {
        rows.add(GlobalSearchRow.more(group.kind, remaining));
      }
    }
    return rows;
  }

  /// Sólo los resultados, en orden de pantalla.
  List<GlobalSearchResult> get visibleResults => <GlobalSearchResult>[
        for (final row in visibleRows)
          if (row.result case final GlobalSearchResult result) result,
      ];

  bool isExpanded(GlobalSearchKind kind) => _expandedGroups.contains(kind);

  /// Las filas que muestra un grupo: las primeras, o todas las conocidas si
  /// se abrió.
  List<GlobalSearchResult> resultsOf(GlobalSearchGroup group) =>
      _expandedGroups.contains(group.kind) ? group.all : group.results;

  /// Índice de la fila resaltada en [visibleRows]. Con resultados nunca es
  /// `null`: la primera fila es la que abre Enter y se ve marcada.
  int? get highlight {
    final rows = visibleRows;
    if (rows.isEmpty) return null;
    final key = _highlightKey;
    if (key != null) {
      final index = rows.indexWhere((row) => row.key == key);
      if (index >= 0) return index;
    }
    return 0;
  }

  GlobalSearchRow? get highlightedRow {
    final index = highlight;
    if (index == null) return null;
    return visibleRows[index];
  }

  GlobalSearchResult? get highlighted => highlightedRow?.result;

  /// La fila que abre Enter. Una propuesta de Claude o una página web no son
  /// resultados: las abre el panel.
  GlobalSearchResult? get primaryTarget {
    final row = highlightedRow;
    if (row == null || row.isSuggestion || row.isAddress) return null;
    if (row.result != null) return row.result;
    final results = visibleResults;
    return results.isEmpty ? null : results.first;
  }

  /// Enter puede abrir ya: la respuesta es de lo escrito, o lo de arriba es
  /// una identidad exacta o un destino nombrado entero, que ningún registro
  /// por llegar puede desplazar razonablemente.
  bool get canOpenNow {
    if (!_waiting) return true;
    final target = primaryTarget;
    if (target == null) return false;
    if (_highlightKey != null) return true; // la persona eligió la fila
    return target.tier.index <= GlobalSearchTier.destination.index &&
        !target.entry.fromServer;
  }

  // ------------------------------------------------------------ lo de Claude

  GlobalSearchInterpretation? _interpretation;
  String? _interpretAsked;
  bool _interpreting = false;

  /// Claude está leyendo lo escrito.
  bool get isInterpreting => _interpreting;

  /// Lo escrito merece la lectura de Claude: la respuesta del servidor ya
  /// llegó, es una frase y no encontró nada mejor que un parecido
  /// (`globalSearchDeservesInterpretation`). Se pregunta una vez por texto.
  bool get wantsInterpretation {
    final text = _text.trim();
    if (text.isEmpty || _waiting || _interpreting) return false;
    if (_interpretAsked == text) return false;
    final answer = _answer;
    if (answer == null || answer.text != text) return false;
    return globalSearchDeservesInterpretation(
      GlobalSearchQuery.parse(_text),
      _outcome,
    );
  }

  /// Se le preguntó a Claude por [text].
  void markInterpreting(String text) {
    if (text.trim() != _text.trim()) return;
    _interpretAsked = text.trim();
    _interpreting = true;
    notifyListeners();
  }

  /// Llegó la lectura de Claude. Sólo se usa si es de lo escrito ahora.
  void applyInterpretation(
    String text,
    GlobalSearchInterpretation? interpretation,
  ) {
    if (text.trim() != _text.trim()) return;
    _interpreting = false;
    _interpretation = interpretation;
    notifyListeners();
  }

  /// Lo que propuso Claude para lo escrito ahora: a lo más una pantalla y una
  /// búsqueda, la lectura segura primero. Una pantalla que esta persona ya no
  /// ve no se ofrece.
  List<GlobalSearchSuggestion> get interpretedSuggestions {
    final interpretation = _interpretation;
    if (interpretation == null || interpretation.text != _text.trim()) {
      return const <GlobalSearchSuggestion>[];
    }
    GlobalSearchSuggestion? destination;
    final key = interpretation.destinationKey;
    if (key != null) {
      for (final entry in _destinations) {
        if (entry.id == key) {
          destination = GlobalSearchSuggestion.destination(
            entry,
            confident: interpretation.destinationConfident,
          );
          break;
        }
      }
    }
    final text = interpretation.searchText;
    final search = text == null
        ? null
        : GlobalSearchSuggestion.search(
            text,
            confident: interpretation.searchConfident,
          );
    if (destination != null &&
        search != null &&
        search.confident &&
        !destination.confident) {
      return <GlobalSearchSuggestion>[search, destination];
    }
    return <GlobalSearchSuggestion>[
      if (destination != null) destination,
      if (search != null) search,
    ];
  }

  void replaceEntries(List<GlobalSearchEntry> entries) {
    if (identical(_destinations, entries)) return;
    _destinations = entries;
    _recompute();
  }

  void updateText(String value) {
    if (_text == value) return;
    _text = value;
    _address = globalSearchAddressEntry(value);
    // Al escribir, el resaltado deja de describir lo que hay en pantalla.
    _highlightKey = null;
    _expandedGroups.clear();
    _moreRows.clear();
    _interpretation = null;
    _interpretAsked = null;
    _interpreting = false;
    _waiting = GlobalSearchQuery.parse(value).isActionable;
    _recompute();
  }

  /// Llegó la respuesta del servidor. Sólo se usa si es de lo escrito ahora.
  void applyAnswer(GlobalSearchServerAnswer? answer) {
    if (answer == null) return;
    if (answer.text != _text.trim()) return;
    _answer = answer;
    _waiting = false;
    final normalized = GlobalSearchQuery.parse(_text).normalized;
    if (normalized.length >= 3) {
      _seen.removeWhere((item) => item.query == normalized);
      _seen.add((query: normalized, at: DateTime.now()));
      if (_seen.length > 12) _seen.removeAt(0);
    }
    _recompute();
  }

  /// El servidor no contestó: se muestra lo que hay y Enter deja de esperar.
  void answerFailed() {
    if (!_waiting) return;
    _waiting = false;
    notifyListeners();
  }

  void clear() {
    if (_text.isEmpty && _outcome.isEmpty) return;
    _text = '';
    _address = null;
    _interpretation = null;
    _interpretAsked = null;
    _interpreting = false;
    _highlightKey = null;
    _expandedGroups.clear();
    _moreRows.clear();
    _waiting = false;
    _recompute();
  }

  /// Abre un grupo. [more] son las filas que trajo el servidor para él.
  ///
  /// Si «N más» estaba marcado, la marca pasa a la primera fila que aparece
  /// en su lugar: con el teclado se sigue bajando desde ahí.
  void expandGroup(GlobalSearchKind kind, {List<GlobalSearchEntry>? more}) {
    final moreIndex = visibleRows.indexWhere(
      (row) => row.moreOf == kind && row.key == _highlightKey,
    );
    if (more != null) _moreRows[kind] = more;
    _expandedGroups.add(kind);
    _rank();
    if (moreIndex >= 0) {
      final rows = visibleRows;
      if (moreIndex < rows.length) _highlightKey = rows[moreIndex].key;
    }
    notifyListeners();
  }

  void moveHighlight(int delta) {
    final rows = visibleRows;
    if (rows.isEmpty || delta == 0) return;
    final current = highlight ?? 0;
    final next = (current + delta).clamp(0, rows.length - 1);
    final key = rows[next].key;
    if (key == _highlightKey && next == current) return;
    _highlightKey = key;
    notifyListeners();
  }

  void highlightRow(GlobalSearchRow row) {
    if (_highlightKey == row.key) return;
    _highlightKey = row.key;
    notifyListeners();
  }

  /// Los registros que se pueden mostrar para lo escrito ahora.
  ///
  /// La respuesta de esta misma consulta, entera. Mientras llega, de la
  /// anterior sólo las filas que siguen calzando —«paula» sigue sirviendo
  /// mientras se escribe «paula e»—; nunca una que ya no calza.
  List<GlobalSearchEntry> _records(GlobalSearchQuery query) {
    final answer = _answer;
    if (answer == null) return const <GlobalSearchEntry>[];
    final now = _text.trim();
    final List<GlobalSearchEntry> base;
    if (answer.text == now) {
      base = answer.entries;
    } else if (now.startsWith(answer.text) && answer.text.isNotEmpty) {
      final search = RowSearch(query.freeWords.join(' '));
      base = <GlobalSearchEntry>[
        for (final entry in answer.entries)
          if (search.matches([entry.haystack])) entry,
      ];
    } else {
      return const <GlobalSearchEntry>[];
    }
    if (_moreRows.isEmpty) return base;
    final ids = <String>{for (final entry in base) entry.id};
    return <GlobalSearchEntry>[
      ...base,
      for (final extra in _moreRows.values)
        for (final entry in extra)
          if (ids.add(entry.id)) entry,
    ];
  }

  void _recompute() {
    _rank();
    notifyListeners();
  }

  void _rank() {
    final query = GlobalSearchQuery.parse(_text);
    if (!query.isActionable) {
      _outcome = GlobalSearchOutcome.empty;
    } else {
      final answer = _answer;
      final current = answer != null && answer.text == _text.trim();
      // Si el servidor corrigió lo escrito, las filas se ordenan por lo que
      // buscó: «darnika» ordena como «darinka», con la ficha arriba.
      final corrected = this.corrected;
      // Una corrección que no vale tampoco trae sus filas.
      final discarded =
          current && answer.corrected != null && corrected == null;
      _outcome = rankGlobalSearch(
        query: corrected == null ? query : GlobalSearchQuery.parse(corrected),
        entries: <GlobalSearchEntry>[
          ..._destinations,
          if (!discarded) ..._records(query),
        ],
        usage: _usage,
        totals: current && !discarded
            ? answer.totals
            : const <GlobalSearchKind, int>{},
      );
    }
  }

  // ---------------------------------------------------------------- costumbre

  static const String _usagePrefix = 'global_search_usage';
  String? _usageKey;

  /// Carga lo aprendido por **este** usuario en **este** taller. Dos cuentas
  /// en el mismo equipo no comparten costumbres.
  Future<void> loadUsage({
    required String? userId,
    required String? tenantId,
  }) async {
    if (userId == null || tenantId == null) {
      _usageKey = null;
      _usage = GlobalSearchUsage.empty;
      return;
    }
    final key = '${_usagePrefix}_${userId}_$tenantId';
    _usageKey = key;
    try {
      final prefs = await SharedPreferences.getInstance();
      _usage = GlobalSearchUsage.decode(prefs.getString(key))
          .pruned(now: DateTime.now());
    } catch (_) {
      _usage = GlobalSearchUsage.empty;
    }
    if (_text.isNotEmpty) _recompute();
  }

  /// Registra la apertura, **la palabra con que se pidió** y, si antes se
  /// escribió otra cosa sin abrir nada, también esa: la persona la reformuló
  /// para llegar acá.
  ///
  /// Se llama cuando lo elegido ya se abrió: un clic que no llegó a ninguna
  /// parte no enseña nada.
  Future<void> recordOpened(GlobalSearchEntry entry) async {
    final now = DateTime.now();
    // Se aprende con lo que se buscó: si el servidor corrigió lo escrito, con
    // la corrección, que es también lo que ordena la lista.
    final query = GlobalSearchQuery.parse(corrected ?? _text).normalized;
    String? earlier;
    for (final seen in _seen.reversed) {
      if (now.difference(seen.at) > const Duration(seconds: 90)) break;
      if (seen.query == query) continue;
      // Seguir escribiendo o borrar letras no es reformular.
      if (seen.query.startsWith(query) || query.startsWith(seen.query)) {
        continue;
      }
      earlier = seen.query;
      break;
    }
    _usage = _usage.recording(
      entry.id,
      now: now,
      query: query,
      previousQuery: earlier,
    );
    final key = _usageKey;
    if (key == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(key, _usage.encode());
    } catch (_) {
      // Perder la costumbre de una apertura no vale una alerta.
    }
  }

  /// Lo que se ofrece antes de escribir: primero lo que este usuario abre, y
  /// si todavía no abrió nada, el principio de su propio menú.
  List<GlobalSearchEntry> suggestions({int limit = 6}) {
    final now = DateTime.now();
    final byId = <String, GlobalSearchEntry>{
      for (final entry in _destinations) entry.id: entry,
    };
    final used = <GlobalSearchEntry>[
      for (final id in _usage.topIds(now: now, limit: limit))
        if (byId[id] case final entry?) entry,
    ];
    if (used.length >= limit) return used;

    final seen = used.map((entry) => entry.id).toSet();
    for (final entry in _destinations) {
      if (used.length >= limit) break;
      if (entry.kind != GlobalSearchKind.menu) continue;
      if (!seen.add(entry.id)) continue;
      used.add(entry);
    }
    return used;
  }
}
