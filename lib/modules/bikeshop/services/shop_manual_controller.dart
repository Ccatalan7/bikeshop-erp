import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/shop_manual.dart';
import 'shop_manual_service.dart';

/// Qué se mira del manual: todo, lo que espera un «Así es» o las preguntas.
enum ShopManualShelf { all, pending, questions }

/// La pantalla del manual: lo que hay, lo que se busca y lo que se decide.
class ShopManualController extends ChangeNotifier {
  ShopManualController({ShopManualService? service})
      : _service = service ?? ShopManualService() {
    ShopManualService.changes.addListener(_changedElsewhere);
  }

  final ShopManualService _service;

  /// Cuánto se espera después de la última letra.
  static const Duration typingPause = Duration(milliseconds: 280);

  ShopManual? _whole;
  ShopManual? _found;
  String _query = '';
  Object? _error;
  bool _searching = false;
  int _reads = 0;
  Timer? _typing;
  bool _disposed = false;
  bool _deciding = false;
  final Set<String> _busy = {};

  ShopManualShelf _shelf = ShopManualShelf.all;
  ShopManualArea? _area;

  ShopManualShelf get shelf => _shelf;
  ShopManualArea? get area => _area;

  /// Lo que se busca, tal como se escribió.
  String get query => _query;
  bool get isSearching => _query.trim().isNotEmpty;

  /// La búsqueda va en camino: lo que se ve es lo anterior.
  bool get isLoading => _searching;

  /// El manual entero, para sus cuentas.
  ShopManual? get whole => _whole;

  /// Por qué no hay nada que mostrar.
  Object? get error => _whole == null ? _error : null;

  /// La última lectura falló, y lo que se ve es lo anterior.
  bool get isStale => _whole != null && _error != null;

  /// Lo que se está mirando: el manual entero o lo que responde la búsqueda.
  ShopManual? get shown => isSearching ? _found ?? _whole : _whole;

  bool isBusy(String id) => _busy.contains(id);

  /// Las reglas a la vista, con lo elegido a la izquierda.
  List<ShopManualEntry> get entries => [
        if (_shelf != ShopManualShelf.questions)
          for (final entry in shown?.entries ?? const <ShopManualEntry>[])
            if (_shelf != ShopManualShelf.pending || entry.pending)
              if (_area == null || entry.area == _area) entry,
      ];

  /// Las preguntas a la vista: en su parte, y sin una búsqueda de por medio
  /// junto a las reglas de su tema.
  List<ShopManualQuestion> get questions => [
        if (_shelf == ShopManualShelf.questions || !isSearching)
          if (_shelf != ShopManualShelf.pending)
            for (final question in _whole?.questions ?? const [])
              if (_area == null || question.area == _area) question,
      ];

  int countOf(ShopManualArea area) {
    final manual = shown;
    if (manual == null) return 0;
    return manual.entries.where((entry) => entry.area == area).length;
  }

  void show(
      {ShopManualShelf shelf = ShopManualShelf.all, ShopManualArea? area}) {
    if (shelf == _shelf && area == _area) return;
    _shelf = shelf;
    _area = area;
    _notify();
  }

  /// Lee el manual entero. La primera vez, o cuando algo pudo cambiar afuera.
  Future<void> load() => _read();

  Future<void> _read() async {
    final read = ++_reads;
    final asked = _query.trim();
    _searching = asked.isNotEmpty;
    if (_searching) _notify();
    ShopManual? whole;
    ShopManual? found;
    Object? failure;
    try {
      final (first, second) = await (
        _service.load(),
        asked.isEmpty
            ? Future<ShopManual?>.value()
            : _service.load(query: asked).then<ShopManual?>((it) => it),
      ).wait;
      whole = first;
      found = second;
    } catch (error) {
      failure = error is ParallelWaitError ? _first(error) : error;
      debugPrint('[ShopManual] load failed: $failure');
    }
    // Lo último que se pidió es lo que vale.
    if (read != _reads || _disposed) return;
    if (whole != null) {
      _whole = whole;
      _found = found;
    }
    _error = failure;
    _searching = false;
    _notify();
  }

  static Object _first(ParallelWaitError error) {
    final (Object? first, Object? second) =
        error.errors as (AsyncError?, AsyncError?);
    return first ?? second ?? error;
  }

  /// Busca en la base, un momento después de dejar de escribir.
  void search(String text) {
    if (text == _query) return;
    final was = isSearching;
    _query = text;
    _typing?.cancel();
    if (!isSearching) {
      // Sin búsqueda vuelve el manual. Si ya está, no se lee otra vez.
      _found = null;
      _searching = false;
      if (_whole == null) {
        unawaited(_read());
      } else {
        _reads++;
        _error = null;
      }
      _notify();
      return;
    }
    if (!was) {
      // Se busca en todo, no en lo que estaba elegido.
      _shelf = ShopManualShelf.all;
      _area = null;
    }
    _searching = true;
    _notify();
    _typing = Timer(typingPause, () => unawaited(_search()));
  }

  Future<void> _search() async {
    // Con el manual todavía en camino, van los dos juntos.
    if (_whole == null) return _read();
    final read = ++_reads;
    final asked = _query.trim();
    try {
      final found = await _service.load(query: asked);
      if (read != _reads || _disposed) return;
      _found = found;
      _error = null;
    } catch (error) {
      if (read != _reads || _disposed) return;
      debugPrint('[ShopManual] search failed: $error');
      _error = error;
    }
    _searching = false;
    _notify();
  }

  /// «Así es».
  Future<Object?> confirm(ShopManualEntry entry) =>
      _decide(entry.id, () async => _put(await _service.confirm(entry.id)));

  /// Agrega una regla, o corrige [replaces]. Si otro equipo la cambió primero,
  /// devuelve ese error: lo escrito no se pierde callado.
  Future<Object?> save({
    required String operationKey,
    required ShopManualArea area,
    required String title,
    required String body,
    required String why,
    ShopManualEntry? replaces,
  }) =>
      _decide(
        replaces?.id ?? operationKey,
        () async => _put(
          await _service.save(
            operationKey: operationKey,
            replaces: replaces?.id,
            area: area,
            title: title,
            body: body,
            why: why,
          ),
          replaces: replaces?.id,
        ),
        goneIsDone: false,
      );

  Future<Object?> retire(ShopManualEntry entry) => _decide(entry.id, () async {
        await _service.retire(entry.id);
        _drop(entry.id);
      });

  Future<Object?> restore(ShopManualEntry entry) => _decide(entry.id, () async {
        await _service.restore(entry.id);
        unawaited(_read());
      });

  Future<Object?> answer(ShopManualQuestion question, String text) =>
      _decide(question.id, () async {
        await _service.answer(question.id, text);
        _drop(question.id);
        // La respuesta ya es una regla: se lee.
        unawaited(_read());
      });

  Future<Object?> drop(ShopManualQuestion question) =>
      _decide(question.id, () async {
        await _service.drop(question.id);
        _drop(question.id);
      });

  Future<Object?> reopen(ShopManualQuestion question) =>
      _decide(question.id, () async {
        await _service.reopen(question.id);
        unawaited(_read());
      });

  void _put(ShopManualEntry entry, {String? replaces}) {
    _whole = _whole?.put(entry, replaces: replaces);
    _found = _found?.put(entry, replaces: replaces);
  }

  void _drop(String id) {
    _whole = _whole?.without(id);
    _found = _found?.without(id);
  }

  /// Guarda una decisión, una a la vez por regla. Devuelve el error; si otro
  /// equipo ya la había decidido, se lee y no es una falla.
  Future<Object?> _decide(
    String id,
    Future<void> Function() action, {
    bool goneIsDone = true,
  }) async {
    if (!_busy.add(id)) return null;
    _notify();
    _deciding = true;
    try {
      await action();
      return null;
    } catch (error) {
      debugPrint('[ShopManual] failed: $error');
      if (!ShopManualService.isGone(error)) return error;
      unawaited(_read());
      return goneIsDone ? null : error;
    } finally {
      _deciding = false;
      _busy.remove(id);
      _notify();
    }
  }

  /// Alguien decidió algo en «Hoy»: la lista se pone al día.
  void _changedElsewhere() {
    if (!_deciding && _whole != null) unawaited(_read());
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _typing?.cancel();
    ShopManualService.changes.removeListener(_changedElsewhere);
    super.dispose();
  }
}
