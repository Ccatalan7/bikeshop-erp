import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;
import 'package:uuid/uuid.dart';

import '../../../shared/models/product.dart';
import '../../../shared/services/unsaved_work.dart';
import '../models/bikeshop_models.dart';
import '../models/job_glance.dart';
import 'bike_pending_work.dart';
import 'job_form_lines.dart';
import 'job_line_edits.dart';
import 'job_line_save.dart';

/// Lo que la página de un trabajo manda y lee de sus líneas. Aparte, para que
/// una prueba conteste por la base.
abstract class JobLinesGateway {
  const JobLinesGateway();

  /// Las líneas como están ahora, en el orden en que se agregaron.
  Future<List<MechanicJobItem>> read(String jobId);

  /// Manda el trabajo entero: [seen] es lo que se había leído y [lines], cómo
  /// queda. Las de [added] nacen con este guardado.
  Future<JobLineSaveResult> save({
    required String operationKey,
    required String jobId,
    required List<MechanicJobItem> seen,
    required List<MechanicJobItem> lines,
    required Set<String> added,
  });

  /// Un guardado que quedó sin respuesta: su recibo, o nulo si no se escribió.
  Future<JobLineSaveResult?> settle(String operationKey,
      {required String jobId});

  /// Manda lo que quedó en la bandeja del equipo de una vez anterior. Verdadero
  /// si algo se escribió.
  Future<bool> resume(String jobId);

  /// La línea sale y queda para la próxima visita. Devuelve con qué vuelve.
  Future<String?> decline(String lineId, {required String operationKey});

  /// Las líneas salen del presupuesto y quedan para después. Devuelve con qué
  /// vuelve cada una, por su id.
  Future<Map<String, String>> leave(String jobId, List<String> lineIds,
      {required String operationKey});

  /// Lo que no quiso, o esperaba, vuelve: la misma línea.
  Future<void> restore(String declinedId, {required String operationKey});

  /// Un producto del catálogo, archivado o no. Nulo si no se pudo leer.
  Future<Product?> product(String id);

  /// Qué dicen de cada línea su servicio o la ficha de su repuesto.
  Future<JobLineProducts> about(Iterable<MechanicJobItem> lines);

  Future<List<Product>> search(String text, {required bool onlyParts});
}

/// La base no lo aceptó, y dice por qué.
class JobLinesRefused implements Exception {
  const JobLinesRefused(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Una línea que salió de este trabajo y espera. Vuelve la misma.
@immutable
class JobWaitingLine {
  const JobWaitingLine({required this.line, this.declinedId, this.work});

  /// Como estaba, con su id y su precio.
  final MechanicJobItem line;

  /// Con qué vuelve. Nulo mientras la base todavía la tiene en el trabajo.
  final String? declinedId;

  /// Cómo quedó anotada en la bici. Nulo recién salida.
  final BikePendingWork? work;

  /// Nulo si no salió de este trabajo: ahí se agrega como otra línea.
  static JobWaitingLine? of(BikePendingWork work, {String? jobBikeId}) {
    if (!work.sameJob || work.gap != null || work.declinedId == null) {
      return null;
    }
    return JobWaitingLine(
      // Vuelve a lo que se había puesto, no a lo que cuesta hoy.
      line: jobLineWith(work.line, unitPrice: work.offeredUnitPrice)
          .copyWith(id: work.itemId, jobBikeId: jobBikeId),
      declinedId: work.declinedId,
      work: work,
    );
  }
}

/// Algo que se agrega con un toque: con qué, cuánto y dónde.
@immutable
class JobPick {
  const JobPick({
    required this.from,
    required this.productId,
    this.quantity = 1,
    this.extra = 0,
    this.side,
    this.jobBikeId,
  });

  /// Qué lo pedía: mientras la línea esté puesta, no se ofrece otra vez.
  final String from;
  final String productId;
  final double quantity;

  /// Lo que se suma a un repuesto por ponerlo.
  final double extra;
  final JobLineSide? side;
  final String? jobBikeId;
}

/// Lo que se dice de un cambio, con lo que se puede hacer.
@immutable
class JobLinesNotice {
  const JobLinesNotice(this.text,
      {this.action, this.onAction, this.warns = false});

  final String text;

  /// `Deshacer`, `Reintentar`.
  final String? action;
  final VoidCallback? onAction;
  final bool warns;
}

enum _State { saved, saving, waiting, failed }

class _Said {
  _Said(this.text, this.undo);

  final String text;
  final VoidCallback? undo;

  /// Ya se muestra. «Guardado» espera a que la base lo tome.
  bool isShown = false;
}

/// Las líneas de un trabajo mientras se cambian en su página (R-375).
///
/// Lo que se toca se ve al tiro y se guarda solo, por el mismo comando del
/// formulario (`save_mechanic_job_lines_v1`), de a uno: lo que cambia mientras
/// uno va en camino sale en el que sigue.
///
/// - Lo que otra persona cambió entre medio se junta con lo de aquí
///   ([mergeJobLines]) y se vuelve a mandar. Nada se pierde ni se pisa callado.
/// - Sin conexión, el guardado queda en la bandeja del equipo y se reintenta.
/// - Diez segundos para deshacer. «Quitar» espera ese rato antes de mandarse:
///   una línea borrada volvería con otro id y sin lo que ya se le aprobó.
/// - La casilla de un presupuesto ([tick]) se marca al tiro y se manda por turno
///   con los guardados. Sin marcar, la línea sale y la base la guarda como estaba:
///   marcada otra vez, vuelve la misma. Si no se pudo, la casilla vuelve sola.
class JobLinesEditor extends ChangeNotifier {
  JobLinesEditor(
    this.jobId,
    this._gateway, {
    this.undoFor = const Duration(seconds: 10),
    this.stepPause = const Duration(milliseconds: 500),
    this.learnFor = const Duration(seconds: 2),
    this.retryAfter = const Duration(seconds: 5),
    String Function()? newKey,
  }) : _newKey = newKey ?? const Uuid().v4 {
    // Va en camino: el cambio de persona y la actualización de la app lo esperan.
    UnsavedWork.watch(this, () => _holds, lostAs: () => '');
  }

  final String jobId;
  final JobLinesGateway _gateway;
  final Duration undoFor;

  /// Cuánto de lo que se busca se ofrece.
  static const offered = 8;

  /// Cuánto se espera después de «+»: tres toques son un solo guardado.
  final Duration stepPause;

  /// Cuánto espera el guardado de algo recién agregado a su ficha técnica, que
  /// dice en qué rueda va.
  final Duration learnFor;
  final Duration retryAfter;
  final String Function() _newKey;

  /// Relee lo demás del trabajo después de guardar: cuánto suma, qué sigue, qué
  /// está aprobado. Lo pone la página.
  Future<void> Function()? onSaved;

  /// Lo que tiene la base, con sus versiones. Nulo mientras no se lee.
  List<MechanicJobItem>? _saved;

  /// Lo que se ve.
  List<MechanicJobItem> _wanted = const [];

  /// Las que todavía no tienen id de la base.
  final Set<String> _added = {};

  /// Con qué llave nació cada línea agregada aquí: la que está abierta no se
  /// cierra porque la base le puso su id.
  final Map<String, String> _keys = {};

  /// Cómo estaba cada línea antes de lo que se está escribiendo.
  final Map<String, MechanicJobItem> _typing = {};

  /// Lo recién quitado, que todavía no se manda.
  ({MechanicJobItem line, int at})? _held;

  /// Lo que salió de este trabajo y espera, como lo tiene la base.
  Map<String, JobWaitingLine> _out = const {};

  /// Las casillas que se tocaron y la base todavía no sabe: verdadero si va.
  final Map<String, bool> _ticks = {};
  Future<bool>? _ticking;

  /// Qué línea nació de cada cosa que se agregó con un toque.
  final Map<String, String> _from = {};
  final Set<String> _putting = {};
  final Set<Future<void>> _puts = {};

  JobLineProducts _products = const JobLineProducts();
  Future<void>? _asking;

  /// Lo que el próximo guardado espera: la ficha de lo recién agregado.
  Future<void>? _learning;

  _State _state = _State.saved;
  String? _error;
  _Said? _said;
  Timer? _saidTimer;
  Timer? _stepTimer;

  /// Sube al partir y al terminar cada escritura: una lectura que partió antes
  /// ya es vieja.
  int _writes = 0;
  Future<void>? _pump;
  Completer<void> _stuck = Completer();
  Completer<void>? _wake;
  Future<void>? _fresh;
  int _refreshing = 0;
  bool _isStale = false;
  bool _isGone = false;

  // ── Lo que se lee ────────────────────────────────────────────────────────

  /// Las líneas como se ven ahora.
  List<MechanicJobItem> get shown => _wanted;

  JobLineProducts get products => _products;

  /// Con esto se pide una lectura; [adopt] descarta la que ya es vieja.
  int get mark => _writes;

  /// Lo que se ve todavía no es lo que la página leyó de la base.
  bool get isAhead => _refreshing > 0 || _holds;

  /// Algo que se cambió y la base todavía no tiene.
  bool get _holds =>
      _pump != null ||
      _ticks.isNotEmpty ||
      _putting.isNotEmpty ||
      _held != null ||
      (_saved != null && _differs(_wanted, _saved!));

  /// Una línea agregada aquí conserva la llave con que nació.
  String keyOf(String lineId) => _keys[lineId] ?? lineId;

  MechanicJobItem? lineOf(String key) => switch (_indexOf(key)) {
        final at when at >= 0 => _wanted[at],
        _ => null,
      };

  /// [glance] con las líneas como se ven ahora. Lo que espera no va.
  JobGlance over(JobGlance glance) =>
      _saved == null ? glance : glance.withItems(_going);

  /// Las líneas que van, con lo que se acaba de marcar.
  List<MechanicJobItem> get _going => _ticks.isEmpty
      ? _wanted
      : [
          for (final line in _wanted)
            if (_ticks[keyOf(line.id!)] != false) line,
          for (final MapEntry(:key, value: waiting) in _out.entries)
            if (_ticks[key] == true && _indexOf(key) < 0) waiting.line,
        ];

  /// Lo que salió de este trabajo y espera, como se ve ahora.
  List<JobWaitingLine> get waiting => [
        for (final line in _wanted)
          if (_ticks[keyOf(line.id!)] == false) JobWaitingLine(line: line),
        for (final MapEntry(:key, value: waiting) in _out.entries)
          if (_ticks[key] != true && _indexOf(key) < 0) waiting,
      ];

  /// Se está agregando.
  bool isPutting(String from) => _putting.contains(from);

  /// Ya tiene su línea en el trabajo, o esperando.
  bool hasPut(String from) => switch (_from[from]) {
        final key? => _indexOf(key) >= 0 || _out.containsKey(key),
        null => false,
      };

  /// De qué salió una línea que se agregó con un toque.
  String? cameFrom(String lineId) {
    final key = keyOf(lineId);
    for (final MapEntry(key: from, value: line) in _from.entries) {
      if (line == key) return from;
    }
    return null;
  }

  JobLinesNotice? get notice {
    if (_state == _State.failed) {
      return JobLinesNotice(_error ?? 'No se guardó',
          action: 'Reintentar', onAction: retry, warns: true);
    }
    // Lo recién hecho se puede deshacer también sin conexión.
    if (_said case final said? when said.isShown) {
      return JobLinesNotice(said.text,
          action: said.undo == null ? null : 'Deshacer',
          onAction: said.undo == null ? null : undo);
    }
    return _state == _State.waiting
        ? const JobLinesNotice('Sin conexión · se guarda al volver',
            warns: true)
        : null;
  }

  /// Lo que leyó la página. [since] es [mark] al pedirlo.
  void adopt(List<MechanicJobItem> items, {required int since}) {
    if (_isGone || _pump != null || since != _writes) return;
    final base = _saved;
    if (base == null || !_differs(_wanted, base)) {
      _saved = items;
      _wanted = items;
    } else {
      _join(base, items);
      if (_state == _State.failed && !_differs(_wanted, items)) {
        _state = _State.saved;
      }
    }
    _notify();
  }

  /// Lo que espera, como lo leyó la página. [since] es [mark] al pedirlo.
  void adoptWaiting(Iterable<JobWaitingLine> waiting, {required int since}) {
    if (_isGone || _pump != null || since != _writes) return;
    _out = {for (final one in waiting) keyOf(one.line.id!): one};
    _notify();
  }

  /// Al abrir: lo que quedó sin mandar de una vez anterior sale primero.
  Future<void> resume() async {
    try {
      if (!await _gateway.resume(jobId)) return;
      _isStale = true;
      _push();
    } catch (error) {
      debugPrint('[JobLines] resume: $error');
    }
  }

  /// Averigua en qué lado va cada cosa y qué pregunta cada servicio. Sin eso la
  /// línea se cambia igual, sin su lado.
  Future<void> learn() async {
    while (_asking != null) {
      await _asking;
    }
    final missing = [
      for (final line in _wanted)
        if (!_products.knows(line)) line,
    ];
    if (missing.isEmpty) return;
    await (_asking = _ask(missing));
  }

  Future<void> _ask(List<MechanicJobItem> lines) async {
    try {
      _products = _products.and(await _gateway.about(lines));
    } catch (error) {
      debugPrint('[JobLines] about: $error');
    } finally {
      _asking = null;
      _notify();
    }
  }

  /// Lo que hay para agregar. Lo archivado ya no se vende: no se ofrece.
  Future<List<Product>> search(String text, {required bool onlyParts}) async =>
      (await _gateway.search(text, onlyParts: onlyParts))
          .where((product) => product.isActive)
          .take(offered)
          .toList();

  // ── Lo que se cambia ─────────────────────────────────────────────────────

  /// Lo que se va escribiendo: se ve al tiro y se guarda con [commit].
  void edit(String key, MechanicJobItem Function(MechanicJobItem line) change) {
    final at = _indexOf(key);
    if (at < 0) return;
    final line = _wanted[at];
    final next = change(line);
    if (jobLineChanges(line, next).isEmpty) return;
    _typing.putIfAbsent(key, () => line);
    _put(at, next);
    _notify();
  }

  /// Se elige de una vez, como el lado.
  void change(
      String key, MechanicJobItem Function(MechanicJobItem line) change) {
    commit();
    edit(key, change);
    commit();
  }

  /// «+» y «−».
  void step(String key, int by) {
    edit(key, (line) {
      final next = line.quantity + by;
      return next < 1 ? line : jobLineWith(line, quantity: next);
    });
    _stepTimer?.cancel();
    _stepTimer = Timer(stepPause, commit);
  }

  /// Al salir del campo: lo escrito se guarda solo.
  void commit() {
    _stepTimer?.cancel();
    _stepTimer = null;
    if (_typing.isEmpty) return;
    final before = {
      for (final MapEntry(:key, value: line) in _typing.entries)
        if (lineOf(key) case final now?)
          if (jobLineChanges(line, now) case final facets
              when facets.isNotEmpty)
            key: (line: line, facets: facets),
    };
    _typing.clear();
    if (before.isEmpty) return;
    _say(
      'Guardado',
      undo: () {
        for (final MapEntry(:key, value: (:line, :facets)) in before.entries) {
          final at = _indexOf(key);
          if (at < 0) continue;
          _put(at, jobLineTaking(facets, from: line, line: _wanted[at]));
        }
      },
    );
    _push();
  }

  /// Agrega algo del catálogo y devuelve su llave.
  String add(Product product, {String? jobBikeId}) => _add(
        (id) => JobPartItem(
          id: id,
          product: product,
          name: product.name,
          isServiceItem: product.isService,
          quantity: 1,
          unitPrice: product.price,
        ),
        jobBikeId: jobBikeId,
      );

  /// Agrega algo escrito a mano, sin precio todavía.
  String addText(String text, {String? jobBikeId}) => _add(
        (id) => JobPartItem(
          id: id,
          name: text.trim(),
          isCatalogProduct: false,
          quantity: 1,
          unitPrice: 0,
        ),
        jobBikeId: jobBikeId,
      );

  String _add(JobPartItem Function(String id) build, {String? jobBikeId}) =>
      _insert([
        (id) => newJobLine(
            id: id, jobId: jobId, from: build(id), jobBikeId: jobBikeId),
      ]).single;

  /// Las líneas nuevas, todas en el mismo guardado.
  List<String> _insert(List<MechanicJobItem Function(String id)> builds) {
    commit();
    final keys = <String>[];
    for (final build in builds) {
      final key = _newKey();
      keys.add(key);
      _added.add(key);
      _wanted = [..._wanted, build(key)];
    }
    _say(
      keys.length == 1
          ? 'Agregado: ${jobLineName(lineOf(keys.single)!.productName)}'
          : 'Agregadas: ${keys.length}',
      undo: () => _wanted = [
        for (final line in _wanted)
          if (!keys.contains(keyOf(line.id!))) line,
      ],
      now: true,
    );
    for (final key in keys) {
      final line = lineOf(key)!;
      if (line.productId != null || line.serviceProductId != null) {
        _settleNew(key);
      }
    }
    _notify();
    _push();
    return keys;
  }

  /// Lo que pide el diagnóstico, con un toque: cada cosa de su lado y con lo que
  /// cuesta ponerla.
  Future<void> put(Iterable<JobPick> picks) => _bring({
        for (final pick in picks)
          pick.from: () async {
            final product = await _gateway.product(pick.productId);
            if (product == null || !product.isActive) return null;
            return (id) => newJobLine(
                  id: id,
                  jobId: jobId,
                  jobBikeId: pick.jobBikeId,
                  from: JobPartItem(
                    id: id,
                    product: product,
                    name: product.name,
                    isServiceItem: product.isService,
                    quantity: pick.quantity,
                    unitPrice:
                        product.price + (product.isService ? 0 : pick.extra),
                    location: pick.side?.location ?? BikeMemoryLocation.none,
                  ),
                );
          },
      });

  /// Lo que quedó sin hacer en otra visita, al precio de hoy.
  Future<void> putAgain(BikePendingWork work, {String? jobBikeId}) => _bring({
        work.key: () async {
          final wanted = work.line.serviceProductId ?? work.line.productId;
          final product =
              wanted == null ? null : await _gateway.product(wanted);
          if (wanted != null && product == null) return null;
          return (id) => jobLineAgain(
                work.line,
                id: id,
                jobId: jobId,
                jobBikeId: jobBikeId,
                product: product?.isActive == true ? product : null,
              );
        },
      });

  Future<void> _bring(
      Map<String, Future<MechanicJobItem Function(String id)?> Function()>
          asked) {
    final fresh = {
      for (final MapEntry(key: from, value: make) in asked.entries)
        if (!_putting.contains(from) && !hasPut(from)) from: make,
    };
    if (fresh.isEmpty) return Future.value();
    _putting.addAll(fresh.keys);
    _notify();
    late final Future<void> turn;
    turn = () async {
      final made = <String, MechanicJobItem Function(String id)>{};
      try {
        await Future.wait([
          for (final MapEntry(key: from, value: make) in fresh.entries)
            make().then((build) {
              if (build != null) made[from] = build;
            }),
        ]);
      } catch (error) {
        debugPrint('[JobLines] put: $error');
      }
      _putting.removeAll(fresh.keys);
      if (made.isEmpty) {
        _say('No se pudo agregar', now: true);
        _notify();
        return;
      }
      // En el orden en que se pidieron.
      final froms = [
        for (final from in fresh.keys)
          if (made.containsKey(from)) from,
      ];
      final keys = _insert([for (final from in froms) made[from]!]);
      for (final (at, from) in froms.indexed) {
        _from[from] = keys[at];
      }
      _notify();
    }()
        .whenComplete(() => _puts.remove(turn));
    _puts.add(turn);
    return turn;
  }

  /// Lo que la ficha técnica decide sola va en el mismo guardado, si llega a
  /// tiempo; si no, en el que sigue.
  void _settleNew(String key) {
    final done = learn().then((_) {
      final at = _indexOf(key);
      if (at < 0) return;
      final settled = switch (jobLineSide(_wanted[at])) {
        // Ya se sabía de qué lado es: falta lo que esa rueda le cambia a la bici.
        final side? when side != JobLineSide.both =>
          jobLineOnSide(_wanted[at], side, _products),
        _ => jobLineSettled(_wanted[at], _products),
      };
      if (jobLineChanges(_wanted[at], settled).isEmpty) return;
      _put(at, settled);
      _notify();
      _push();
    });
    final before = _learning;
    late final Future<void> wait;
    wait = Future.wait([
      if (before != null) before,
      done.timeout(learnFor, onTimeout: () {}),
    ]).whenComplete(() {
      if (identical(_learning, wait)) _learning = null;
    });
    _learning = wait;
  }

  /// Sale de la lista al tiro. La base la borra cuando ya no se puede deshacer.
  void remove(String key) {
    commit();
    final at = _indexOf(key);
    if (at < 0) return;
    final line = _wanted[at];
    _say(
      'Quitado: ${jobLineName(line.productName)}',
      undo: () {
        final held = _held;
        _held = null;
        if (held == null) return;
        _wanted = [..._wanted]
          ..insert(held.at.clamp(0, _wanted.length), held.line);
      },
      now: true,
    );
    _held = (line: line, at: at);
    _wanted = [..._wanted]..removeAt(at);
    _notify();
    // Si había otra quitada, ésa ya sale.
    _push();
  }

  /// La casilla de una línea del presupuesto. Sin marcar, espera.
  void tick(String key, {required bool isIn}) {
    final line = lineOf(key) ?? _out[key]?.line;
    if (line == null || _isIn(key) == isIn) return;
    if (!isIn &&
        !_going.any((it) => keyOf(it.id!) != key && it.lineTotal > 0)) {
      _say('Falta dejar algo en el presupuesto', now: true);
      return;
    }
    _tick(key, isIn);
    _say(
      '${isIn ? 'Agregado' : 'Para después'}: ${jobLineName(line.productName)}',
      undo: () => _tick(key, !isIn),
      now: true,
    );
  }

  bool _isIn(String key) => _ticks[key] ?? _indexOf(key) >= 0;

  void _tick(String key, bool isIn) {
    // Sale o vuelve con lo que se le acaba de escribir.
    flush();
    _ticks[key] = isIn;
    _notify();
    unawaited(_sendTicks());
  }

  /// Lo que se marcó y se desmarcó, por turno con los guardados. Falso si no se
  /// pudo: las casillas vuelven a como estaban.
  Future<bool> _sendTicks() => _ticking ??= () async {
        while (_ticks.isNotEmpty) {
          if (await _alone('No se guardó', _sendOnce)) continue;
          _ticks.clear();
          return false;
        }
        return true;
      }()
          .whenComplete(() {
        _ticking = null;
        _notify();
      });

  Future<void> _sendOnce() async {
    final asked = {..._ticks};
    final leaving = [
      for (final MapEntry(:key, value: isIn) in asked.entries)
        if (lineOf(key) case final line? when !isIn) line,
    ];
    final returning = [
      for (final MapEntry(:key, value: isIn) in asked.entries)
        if (isIn && _indexOf(key) < 0)
          if (_out[key] case final waiting?) (key: key, id: waiting.declinedId),
    ];
    if (leaving.isNotEmpty) {
      final ids = {for (final line in leaving) line.id!};
      final left =
          await _gateway.leave(jobId, [...ids], operationKey: _newKey());
      List<MechanicJobItem> without(List<MechanicJobItem> lines) => [
            for (final line in lines)
              if (!ids.contains(line.id)) line,
          ];
      _saved = without(_saved ?? const []);
      _wanted = without(_wanted);
      _out = {
        ..._out,
        for (final line in leaving)
          keyOf(line.id!):
              JobWaitingLine(line: line, declinedId: left[line.id]),
      };
    }
    for (final (:key, :id) in returning) {
      if (id == null) throw const JobLinesRefused('No volvió');
      await _gateway.restore(id, operationKey: _newKey());
      _out = {..._out}..remove(key);
    }
    if (returning.isNotEmpty) {
      _join(_saved ?? const [], await _gateway.read(jobId));
    }
    // Lo que se tocó mientras tanto va en la que sigue.
    asked.forEach((key, isIn) {
      if (_ticks[key] == isIn) _ticks.remove(key);
    });
  }

  /// El cliente no la quiso: sale y queda anotada para su próxima visita.
  Future<void> decline(String key) {
    flush();
    return _alone('No se anotó', () async {
      final at = _indexOf(key);
      if (at < 0) return;
      final line = _wanted[at];
      _wanted = [..._wanted]..removeAt(at);
      final String? declinedId;
      try {
        declinedId = await _gateway.decline(line.id!, operationKey: _newKey());
      } catch (_) {
        _wanted = [..._wanted]..insert(at.clamp(0, _wanted.length), line);
        rethrow;
      }
      _saved = [
        for (final row in _saved ?? const <MechanicJobItem>[])
          if (row.id != line.id) row,
      ];
      _out = {
        ..._out,
        keyOf(line.id!): JobWaitingLine(line: line, declinedId: declinedId),
      };
      _say(
        'Queda para la próxima visita',
        undo:
            declinedId == null ? null : () => unawaited(_restore(declinedId!)),
        now: true,
      );
    });
  }

  Future<void> _restore(String declinedId) => _alone('No volvió', () async {
        await _gateway.restore(declinedId, operationKey: _newKey());
        _out = {..._out}
          ..removeWhere((_, waiting) => waiting.declinedId == declinedId);
        _join(_saved ?? const [], await _gateway.read(jobId));
      });

  void undo() {
    final said = _said;
    if (said?.undo == null) return;
    _saidTimer?.cancel();
    _said = null;
    said!.undo!();
    _notify();
    _push();
  }

  void retry() => _state == _State.waiting ? _wakeUp() : _push();

  /// Algo que le pasó al trabajo fuera de sus líneas, en la misma franja.
  void tell(String text, {VoidCallback? undo}) =>
      _say(text, undo: undo, now: true);

  void _wakeUp() {
    if (_wake case final wake? when !wake.isCompleted) wake.complete();
  }

  // ── Guardar ──────────────────────────────────────────────────────────────

  /// Deja en la base todo lo que se cambió, y la página al día. Falso si no se
  /// pudo: el aviso dice por qué.
  Future<bool> settle() async {
    flush();
    while (_puts.isNotEmpty) {
      await Future.wait([..._puts]);
    }
    if (_ticking case final ticking? when !await ticking) return false;
    if (!await _drained()) {
      _hush();
      return false;
    }
    await _fresh;
    return true;
  }

  /// Lo escrito y lo quitado salen ya, sin esperar los diez segundos.
  void flush() {
    commit();
    if (_held != null) _hush();
    _release();
    _push();
  }

  Future<bool> _drained() async {
    while (_pump != null && _state != _State.waiting) {
      await Future.any([_pump!, _stuck.future]);
    }
    return _state == _State.saved || _state == _State.saving;
  }

  /// Un comando aparte, por turno con los guardados. Falso si no se pudo: se dice
  /// con [otherwise].
  Future<bool> _alone(String otherwise, Future<void> Function() run) async {
    do {
      if (!await _drained()) {
        // No queda para después: que nadie lo dé por hecho.
        if (_state == _State.waiting) {
          _say('$otherwise: sin conexión', now: true);
        }
        return false;
      }
      // Otro comando pudo tomar el turno.
    } while (_pump != null);
    _writes++;
    var did = true;
    final turn = run().catchError((Object error) {
      did = false;
      debugPrint('[JobLines] $otherwise: $error');
      _say(jobLinesError(error) ?? otherwise, now: true);
    }).whenComplete(() {
      _writes++;
      _pump = null;
      _isStale = true;
    });
    _pump = turn;
    _notify();
    await turn;
    _push();
    return did;
  }

  void _push() {
    if (_pump != null) return;
    if (!_isStale && (_saved == null || !_differs(_toSend(), _saved!))) {
      // Lo que no se pudo guardar se dejó como estaba.
      if (_state == _State.failed) _state = _State.saved;
      return;
    }
    _pump = _run().whenComplete(() {
      _pump = null;
      _notify();
      // Lo que entró justo al terminar.
      if (_state == _State.saved) _push();
    });
  }

  Future<void> _run() async {
    var clashes = 0;
    while (true) {
      if (_learning case final learning?) await learning;
      final seen = _saved;
      final lines = _toSend();
      if (seen == null || !_differs(lines, seen)) break;
      final key = _newKey();
      _state = _State.saving;
      _writes++;
      _notify();
      try {
        final result = await _gateway.save(
          operationKey: key,
          jobId: jobId,
          seen: seen,
          lines: lines,
          added: {..._added},
        );
        if (!_take(lines, result) && !await _rejoin(++clashes)) return;
      } on JobLinesChangedException {
        if (!await _rejoin(++clashes)) return;
      } on JobLineSavePendingException {
        if (!await _wait(key, lines)) return;
      } catch (error) {
        if (!await _refused(error, ++clashes)) return;
      } finally {
        _writes++;
      }
    }
    _state = _State.saved;
    _show();
    if (_isStale) {
      _isStale = false;
      _fresh = _reread();
    }
  }

  /// Lo guardado, con los ids y las versiones del recibo. Lo que se escribió
  /// mientras viajaba queda para el que sigue. Falso si el recibo no trae las
  /// líneas: hay que leerlas.
  bool _take(List<MechanicJobItem> sent, JobLineSaveResult result) {
    _isStale = true;
    final lines = result.lines;
    if (lines == null) return false;
    final kept = {for (final line in lines) line.clientKey ?? line.id: line};
    MechanicJobItem named(MechanicJobItem line) {
      final saved = kept[line.id];
      if (saved == null || saved.id == line.id) return line;
      return line.copyWith(id: saved.id);
    }

    for (final MapEntry(key: own, value: saved) in kept.entries) {
      if (!_added.remove(own)) continue;
      _keys[saved.id] = own;
    }
    _saved = [
      for (final line in sent)
        if (kept[line.id] case final saved?)
          jobLineSeen(line, id: saved.id, version: saved.version),
    ];
    _wanted = [for (final line in _wanted) named(line)];
    if (_held case final held?) {
      _held = (line: named(held.line), at: held.at);
    }
    if (result.invoice case final invoice? when invoice.failed) {
      _say(
        ['La factura quedó pendiente', invoice.errorMessage]
            .nonNulls
            .join(': '),
        now: true,
      );
    }
    return true;
  }

  /// Otra persona cambió las líneas: se juntan y se manda de nuevo.
  Future<bool> _rejoin(int clashes) async {
    if (clashes > 4) {
      _fail(null);
      return false;
    }
    try {
      final now = await _gateway.read(jobId);
      _join(_saved ?? const [], now);
      _isStale = true;
      return true;
    } catch (error) {
      _fail(error);
      return false;
    }
  }

  void _join(List<MechanicJobItem> base, List<MechanicJobItem> now) {
    final (:lines, :lost) = mergeJobLines(
      base: base,
      mine: _wanted,
      theirs: now,
    );
    if (_typing.isNotEmpty) {
      // Lo que se está escribiendo parte ahora de lo que dejó la otra persona:
      // si no, el guardado de otra línea o «Deshacer» se lo devolverían.
      final keys = {..._typing.keys};
      final before =
          mergeJobLines(base: base, mine: _unwritten(), theirs: now).lines;
      _typing.clear();
      for (final line in before) {
        final key = keyOf(line.id!);
        if (keys.contains(key)) _typing[key] = line;
      }
    }
    _saved = now;
    _wanted = lines;
    // Lo quitado que volvió porque otra persona lo cambió ya no espera.
    if (_held case final held?
        when lines.any((line) => line.id == held.line.id)) {
      _held = null;
    }
    if (lost.isNotEmpty) {
      _say(
        'Otra persona cambió ${lost.toSet().map(jobLineName).join(', ')}',
        now: true,
      );
    }
  }

  /// Sin respuesta: el guardado está en la bandeja del equipo. Se pregunta por
  /// él hasta saber si llegó.
  Future<bool> _wait(String key, List<MechanicJobItem> sent) async {
    _state = _State.waiting;
    if (!_stuck.isCompleted) _stuck.complete();
    _notify();
    for (var times = 0; !_isGone; times++) {
      final wake = _wake = Completer<void>();
      final pause = Timer(retryAfter * (1 << times.clamp(0, 4)), _wakeUp);
      await wake.future;
      pause.cancel();
      try {
        final result = await _gateway.settle(key, jobId: jobId);
        _moving();
        // Sin recibo no se escribió: sale de nuevo.
        return result == null || _take(sent, result) || await _rejoin(1);
      } on JobLineSavePendingException {
        continue;
      } on JobLinesChangedException {
        _moving();
        return _rejoin(1);
      } catch (error) {
        _moving();
        return _refused(error, 1);
      }
    }
    // Nadie mira: la bandeja lo manda sola. Lo que se cambió después va detrás;
    // si la base no lo toma, la bandeja lo avisa.
    if (_differs(_toSend(), sent)) {
      try {
        await _gateway.save(
          operationKey: _newKey(),
          jobId: jobId,
          seen: _saved ?? const [],
          lines: _toSend(),
          added: {..._added},
        );
      } catch (error) {
        debugPrint('[JobLines] left waiting: $error');
      }
    }
    return false;
  }

  void _moving() {
    _state = _State.saving;
    if (_stuck.isCompleted) _stuck = Completer();
    _notify();
  }

  /// La base no lo aceptó.
  Future<bool> _refused(Object error, int times) async {
    if (error is PostgrestException) {
      // Dos cosas del mismo trabajo se cruzaron: no se escribió nada.
      if (error.hint == 'retry' && times < 4) return true;
      if (error.hint == 'invoice_posted') {
        // La factura se confirmó entre medio: se corrige desde ella, y aquí
        // vuelve a verse lo que quedó.
        try {
          final now = await _gateway.read(jobId);
          _saved = now;
          _wanted = now;
          _added.clear();
          _typing.clear();
          _held = null;
          _isStale = true;
          _say('La factura ya está confirmada', now: true);
          return true;
        } catch (_) {
          // Se dice abajo, y queda lo escrito.
        }
      }
    }
    _fail(error);
    return false;
  }

  void _fail(Object? error) {
    debugPrint('[JobLines] save: $error');
    _state = _State.failed;
    _error = error == null ? null : jobLinesError(error);
    _notify();
  }

  Future<void> _reread() async {
    final read = onSaved;
    if (read == null || _isGone) return;
    _refreshing++;
    try {
      await read();
    } catch (error) {
      debugPrint('[JobLines] refresh: $error');
    } finally {
      _refreshing--;
      _notify();
    }
  }

  // ── Lo que se dice ───────────────────────────────────────────────────────

  /// Un cambio nuevo cierra el anterior: lo que se había quitado ya no vuelve.
  void _say(String text, {VoidCallback? undo, bool now = false}) {
    _release();
    _saidTimer?.cancel();
    _said = _Said(text, undo);
    if (now) _show();
  }

  void _show() {
    final said = _said;
    if (said == null || said.isShown) return;
    said.isShown = true;
    _saidTimer?.cancel();
    if (_isGone) return;
    _saidTimer = Timer(undoFor, () {
      _said = null;
      _release();
      _notify();
      _push();
    });
    _notify();
  }

  /// Lo último que se dijo ya no va: su «Deshacer» no haría nada, o tapa por qué
  /// no se pudo seguir.
  void _hush() {
    _saidTimer?.cancel();
    _said = null;
    _notify();
  }

  void _release() => _held = null;

  // ── Por dentro ───────────────────────────────────────────────────────────

  int _indexOf(String key) =>
      _wanted.indexWhere((line) => keyOf(line.id!) == key);

  void _put(int at, MechanicJobItem line) =>
      _wanted = [..._wanted]..[at] = line;

  /// Lo que se ve, sin lo que está a medio escribir.
  List<MechanicJobItem> _unwritten() => _typing.isEmpty
      ? _wanted
      : [
          for (final line in _wanted)
            switch (_typing[keyOf(line.id!)]) {
              final before? => jobLineTaking(jobLineChanges(before, line),
                  from: before, line: line),
              null => line,
            },
        ];

  /// Lo que se manda: además, con lo quitado que todavía se puede devolver.
  List<MechanicJobItem> _toSend() {
    final lines = _unwritten();
    final held = _held;
    if (held == null ||
        !(_saved?.any((line) => line.id == held.line.id) ?? false)) {
      return lines;
    }
    return [...lines]..insert(held.at.clamp(0, lines.length), held.line);
  }

  static bool _differs(
      List<MechanicJobItem> lines, List<MechanicJobItem> seen) {
    if (identical(lines, seen)) return false;
    if (lines.length != seen.length) return true;
    final before = {for (final line in seen) line.id: line};
    return lines.any((line) => switch (before[line.id]) {
          final was? => jobLineChanges(was, line).isNotEmpty,
          null => true,
        });
  }

  void _notify() {
    if (!_isGone) notifyListeners();
  }

  /// La página se cerró: lo que falte sale igual.
  @override
  void dispose() {
    _isGone = true;
    UnsavedWork.release(this);
    commit();
    _release();
    _saidTimer?.cancel();
    _push();
    _wakeUp();
    super.dispose();
  }
}

/// Lo que la base contestó, corto. Nulo si no es algo que se pueda decir.
String? jobLinesError(Object error) {
  if (error is JobLinesRefused) return error.message;
  if (error is! PostgrestException) return null;
  return switch (error.code) {
    '42501' => 'Tu cuenta no puede cambiar estas líneas',
    'P0002' => 'El trabajo ya no está',
    '55000' when error.hint == 'invoice_posted' =>
      'La factura ya está confirmada',
    // Mensajes escritos para una persona.
    'P0001' ||
    '22023' ||
    '23503' ||
    '23514' ||
    '55000' when error.message.contains(' ') && !error.message.contains('_') =>
      error.message.trim(),
    _ => null,
  };
}
