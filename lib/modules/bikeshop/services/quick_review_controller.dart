import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../../shared/services/unsaved_work.dart';
import '../models/quick_review_sheet.dart';
import 'job_line_save.dart';
import 'quick_review_service.dart';

/// Los toques son locales e inmediatos. Hay a lo sumo un guardado en curso
/// y el siguiente sale con el valor visto en el recibo del anterior.
class QuickReviewController extends ChangeNotifier {
  QuickReviewController(this.id, this.store) {
    // Va en camino: el cambio de persona lo espera.
    UnsavedWork.watch(this, () => saving || quoting, lostAs: () => '');
  }

  final String id;
  final QuickReviewStore store;
  final _history = <(QuickReviewSheet, String?)>[];
  QuickReviewData? _data;
  QuickReviewData? get data => _data;
  List<String> get keys => _data?.keys ?? const [];
  QuickReviewSheet _sheet = QuickReviewSheet({});
  QuickReviewSheet get sheet => _sheet;
  String? active;
  int get missing => keys.where((k) => !sheet.done(k)).length;
  String get progress => missing == 0
      ? 'Revisión lista'
      : '${missing == 1 ? 'Falta' : 'Faltan'} $missing de ${keys.length}';
  String? error;
  bool conflict = false;
  bool _disposed = false;
  bool quoting = false;
  bool _stale = false;
  bool _dirty = false;
  bool _queued = false;
  bool get saving => _dirty || _sending != null || _flight != null;
  bool get unconfirmed => _sending != null;

  bool get canUndo => _history.isNotEmpty && !quoting;
  bool get quoteBusy => saving || quoting || _stale || error != null;
  Timer? _timer;
  Future<void>? _flight;
  (String, QuickReviewSheet, DateTime)? _sending;

  void _show() {
    if (!_disposed) notifyListeners();
  }

  Future<void> load() async {
    if (quoting || _flight != null) return;
    quoting = true;
    error = null;
    _show();
    try {
      final result = await store.read(id);
      _adopt(result);
      _history.clear();
      _dirty = false;
      conflict = false;
      _sending = null;
      active = keys.where((k) => !sheet.done(k)).firstOrNull;
    } catch (_) {
      error = 'Revisión sin actualizar';
    } finally {
      quoting = false;
      _show();
    }
  }

  void _adopt(QuickReviewData value) {
    _data = value;
    _sheet = value.sheet;
    _stale = false;
    if (!keys.contains(active)) active = null;
  }

  void select(String? key) {
    active = key;
    _show();
  }

  void mark(String key, String code, String side, {required bool desktop}) {
    if (quoting || !keys.contains(key)) return;
    final next = sheet.toggle(key, code, side);
    if (identical(sheet, next)) return;
    _history.add((sheet, active));
    final part = quickReviewParts[key]!;
    // El teléfono mantiene los síntomas individuales bajo el dedo. En el
    // mesón, completar el segundo lado lleva a la siguiente parte pendiente,
    // salvo con una falla de freno o de neumático: puede venir otra del mismo
    // lado.
    final completed = !sheet.done(key) &&
        next.done(key) &&
        (!const {'brake', 'tire'}.contains(key) || code == part.good);
    _sheet = next;
    active = key;
    if (sheet.done(key) &&
        (!part.paired || side == 'both' || (desktop && completed))) {
      final i = keys.indexOf(key);
      active = [...keys.skip(i + 1), ...keys.take(i)]
          .where((k) => !sheet.done(k))
          .firstOrNull;
    }
    _schedule();
  }

  void undo() {
    if (!canUndo) return;
    final prior = _history.removeLast();
    _sheet = prior.$1;
    active = prior.$2;
    _schedule();
  }

  void _schedule() {
    _dirty = true;
    _timer?.cancel();
    if (error == null && _flight == null) {
      _timer = Timer(const Duration(milliseconds: 280), flush);
    }
    _show();
  }

  Future<void> flush() {
    _timer?.cancel();
    if (_flight != null) return _flight!;
    if (conflict || quoting || data == null) return Future.value();
    error = null;
    return _flight = _drain().whenComplete(() {
      _flight = null;
      _show();
    });
  }

  Future<void> _drain() async {
    try {
      while (!_disposed) {
        if (_sending != null || _dirty) {
          if (_sending == null) {
            _sending = (
              'quick-review:${const Uuid().v4()}',
              sheet,
              DateTime.now().toUtc()
            );
            _dirty = false;
          }
          final (key, value, time) = _sending!;
          _queued = false;
          final row = await store.save(key, data!, value, time);
          QuickReviewService.changes.value++;
          _data = QuickReviewData({...data!.row, ...row});
          _sending = null;
          _stale = true;
          continue;
        }
        if (!_stale) return;
        final fresh = await store.read(id);
        // Un toque durante la lectura conserva el recibo como versión vista.
        if (_dirty) continue;
        if (!_same(fresh.sheet.json, sheet.json)) _history.clear();
        _adopt(fresh);
        return;
      }
    } on JobBikesChangedException {
      conflict = true;
      error = 'La hoja cambió en otro equipo';
    } on JobLineSavePendingException {
      _queued = true;
      error = 'Guardado pendiente';
    } catch (_) {
      error = _sending == null ? 'Propuesta sin actualizar' : 'Sin guardar';
    }
  }

  // Tras un conflicto, aplicar sólo las respuestas editadas por esta persona
  // sobre la última versión. No se reenvía la copia vieja de la hoja entera.
  Future<void> keepLocalAnswers() async {
    if (!conflict || quoting) return;
    quoting = true;
    _show();
    try {
      final fresh = await store.read(id);
      if (!fresh.available) return;
      // Repetir sólo las diferencias con las mismas exclusiones del toque.
      // Copiar las claves sueltas podría dejar una medición y un intervalo.
      var merged = fresh.sheet;
      for (final k in keys) {
        final sides = quickReviewParts[k]!.paired ? ['front', 'rear'] : [''];
        for (final side in sides) {
          final before = data!.sheet.marks(k, side);
          final after = sheet.marks(k, side);
          if (listEquals(before, after)) continue;
          for (final code in {...before, ...after}) {
            if (merged.marks(k, side).contains(code) == after.contains(code)) {
              continue;
            }
            if (!merged.canToggle(k, code, side)) {
              error = 'La hoja tiene una observación más precisa';
              return;
            }
            merged = merged.toggle(k, code, side);
          }
        }
      }
      _data = fresh;
      _sheet = merged;
      _history.clear();
      _sending = null;
      _dirty = true;
      conflict = false;
    } catch (_) {
      error = 'Hoja sin actualizar';
    } finally {
      quoting = false;
      _show();
    }
    if (!conflict) await flush();
  }

  String? _kind;

  /// El presupuesto que se está mirando. Hasta pasarlo sólo se mira.
  String? get kind => _kind == null ? data?.kind : data?.shownKind(_kind);
  void pickKind(String key) {
    if (data?.linked == true) {
      unawaited(quote(kind: key));
    } else {
      _kind = key;
      _show();
    }
  }

  Future<void> quote(
      {String? remove,
      String? restore,
      Map<String, String?>? choose,
      String? kind}) async {
    final seen = data;
    if (seen == null || !seen.writable || quoteBusy) return;
    if (remove == null &&
        restore == null &&
        choose == null &&
        kind == null &&
        seen.linked) {
      return;
    }
    kind ??= seen.linked ? null : this.kind;
    quoting = true;
    _show();
    try {
      final result = await store.quote(seen,
          remove: remove, restore: restore, choose: choose, kind: kind);
      _kind = null;
      if (!_same(result.sheet.json, sheet.json)) _history.clear();
      _adopt(result);
    } catch (_) {
      // Si se perdió la respuesta, primero releer. No repetir el comando
      // hasta saber qué líneas llegaron.
      _stale = true;
      error = 'Presupuesto sin confirmar';
    } finally {
      QuickReviewService.changes.value++;
      quoting = false;
      _show();
    }
  }

  /// Cambia al anotar la transmisión: lo que calza con ella se vuelve a leer.
  int partsRevision = 0;

  Future<void> sayDrivetrain(String config) async {
    await store.sayDrivetrain(data!, config);
    partsRevision++;
    _show();
  }

  /// `false` si irse ahora perdería una marca: la página pregunta antes. Sin
  /// internet la app reintenta un guardado hasta un minuto, y nadie espera eso
  /// con un cliente al frente: lo enviado ya está en la bandeja del equipo y lo
  /// que falte se deja detrás. Sale solo al volver la conexión.
  Future<bool> canLeave() async {
    if (quoting) return false;
    if (saving && !conflict) {
      await flush()
          .timeout(const Duration(milliseconds: 1200), onTimeout: () {});
    }
    if (!saving) return true;
    // Rechazado, o la hoja cambió en otro equipo: no hay nada que lo guarde.
    if (conflict || (error != null && !_queued)) return false;
    return _backUp();
  }

  Future<bool> _backUp() async {
    if (!_dirty) return true;
    final sent = _sending;
    if (sent == null) return false;
    try {
      await store.backUp('quick-review:${const Uuid().v4()}', data!,
          sent: (sent.$2, sent.$3), sheet: sheet);
      _dirty = false;
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    UnsavedWork.release(this);
    _timer?.cancel();
    super.dispose();
  }
}

bool _same(Object? a, Object? b) {
  if (a is Map && b is Map) {
    return a.length == b.length &&
        a.keys.every((k) => b.containsKey(k) && _same(a[k], b[k]));
  }
  if (a is List && b is List) return listEquals(a, b);
  return a == b;
}
