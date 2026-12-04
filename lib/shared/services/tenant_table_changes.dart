import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'tenant_broadcast_channel.dart';

/// Topic the database writes a table's changes to (migration
/// `20261204090000`). The client only mirrors the derivation.
String tableChangesTopic(String tenantId) => 'table-changes:$tenantId';

/// Topic of the changes that concern one person (a task handed to them, the
/// push flag of their mailbox). Whoever signs in without a tenant profile —
/// the worker portal — cannot join the tenant's topic, only this one.
String myTableChangesTopic(String userId) => 'my-table-changes:$userId';

/// Reads rows of [table] by id, under the caller's own RLS.
typedef TableRowReader = Future<List<Map<String, dynamic>>> Function(
  String table,
  List<String> ids,
  String columns,
);

/// Asks the database what it sent since [since] to the topics of this
/// session (`table_changes_since_v1`, migration `20261204110000`). With a null
/// [since] the answer is only the database's clock.
typedef MissedTableChangesReader = Future<Map<String, dynamic>> Function(
  DateTime? since,
);

enum MissedTableChangesKind {
  /// The database said exactly what it sent.
  known,

  /// It cannot be told: there is no moment to count from, or it was too much
  /// or too long ago to say one by one.
  untold,

  /// The question did not get an answer. It is asked again later, from the
  /// same moment.
  unanswered,
}

/// The answer to a listener that comes back after a cut.
class MissedTableChanges {
  const MissedTableChanges.known(this.changes)
      : kind = MissedTableChangesKind.known;
  const MissedTableChanges.untold()
      : kind = MissedTableChangesKind.untold,
        changes = const [];
  const MissedTableChanges.unanswered()
      : kind = MissedTableChangesKind.unanswered,
        changes = const [];

  final MissedTableChangesKind kind;
  final List<Map<String, dynamic>> changes;
}

/// Remembers until when nothing is known to be missing, and asks the database
/// what it sent after that.
///
/// **Por qué existe (2026-12-04).** Broadcast no repite lo que mandó mientras
/// un tema no estaba, así que un oyente que vuelve de un corte no sabe qué se
/// perdió. Leer todo de nuevo en cada vuelta sale caro justo cuando la red
/// anda mal: un socket que se cortaba cada 51 segundos leía la bandeja de
/// tareas entera en cada unión (2026-10-31), y una app en segundo plano
/// pierde el socket cada hora, cuando vence su token. Con veinte tablas
/// escuchadas habría sido un gasto nuevo. Realtime guarda tres días lo que la
/// base le pidió mandar: aquí se le pregunta qué mandó desde el último
/// momento en que se sabe que se estaba escuchando, y sólo se vuelve a leer
/// la lista de las tablas que nombra.
///
/// El «momento» es de la base, no de este equipo: se parte de la hora que la
/// base dijo la última vez y se le suma lo transcurrido por un reloj que sólo
/// avanza. Si ese reloj se atrasa (el equipo durmió), se pregunta por más de
/// lo necesario, nunca por menos.
class TableChangeGapLedger {
  TableChangeGapLedger({
    required MissedTableChangesReader ask,
    this.retryAfter = const [Duration(seconds: 3), Duration(seconds: 15)],
  }) : _ask = ask;

  final MissedTableChangesReader _ask;

  /// How long to wait before asking again a question that failed. After the
  /// last one the question stays unanswered.
  final List<Duration> retryAfter;

  DateTime? _asOf;
  final Stopwatch _sinceAsOf = Stopwatch();
  DateTime? _seen;
  bool _aliveBeforeClock = false;
  Future<void>? _clockRequest;
  final Map<int, Future<MissedTableChanges>> _answers = {};

  DateTime? get _databaseNow => _asOf?.add(_sinceAsOf.elapsed);

  /// Until when nothing is known to be missing, by the database's clock. A
  /// listener keeps it when its topic goes away. Null: not known yet.
  DateTime? get seen => _seen;

  /// A topic is joined, or a message just arrived: nothing is missing up to
  /// now.
  void alive() {
    final now = _databaseNow;
    if (now == null) {
      _aliveBeforeClock = true;
      _startClock();
      return;
    }
    _seen = now;
  }

  /// What the database sent after [since]. Listeners that lost their topic at
  /// the same moment share one question.
  Future<MissedTableChanges> missedSince(DateTime? since) {
    if (since == null) {
      _startClock();
      return Future.value(const MissedTableChanges.untold());
    }
    final key = since.microsecondsSinceEpoch;
    final asked = _answers[key];
    if (asked != null) return asked;
    final answer = _askSince(since, key);
    _answers[key] = answer;
    while (_answers.length > 8) {
      _answers.remove(_answers.keys.first);
    }
    return answer;
  }

  Future<MissedTableChanges> _askSince(DateTime since, int key) async {
    for (var attempt = 0;; attempt++) {
      try {
        final answer = await _ask(since);
        _tell(answer);
        if (answer['complete'] != true) {
          return const MissedTableChanges.untold();
        }
        final changes = answer['changes'];
        return MissedTableChanges.known([
          if (changes is List)
            for (final change in changes)
              if (change is Map) Map<String, dynamic>.from(change),
        ]);
      } catch (error) {
        if (attempt >= retryAfter.length) {
          debugPrint(
            '⚠️ [TableChanges] no se pudo preguntar qué cambió: $error',
          );
          // The next return asks again, from the same moment.
          _answers.remove(key);
          return const MissedTableChanges.unanswered();
        }
        await Future<void>.delayed(retryAfter[attempt]);
      }
    }
  }

  void _startClock() {
    if (_asOf != null || _clockRequest != null) return;
    _clockRequest = _ask(null).then(_tell).catchError((Object _) {
      // Without a clock the first cut is answered «it cannot be told».
    }).whenComplete(() => _clockRequest = null);
  }

  void _tell(Map<String, dynamic> answer) {
    final asOf = DateTime.tryParse(answer['as_of']?.toString() ?? '')?.toUtc();
    if (asOf == null) return;
    _asOf = asOf;
    _sinceAsOf
      ..reset()
      ..start();
    if (_aliveBeforeClock && _seen == null) _seen = asOf;
    _aliveBeforeClock = false;
  }
}

/// Turns the database's «these rows changed» messages into the
/// [PostgresChangePayload] a `postgres_changes` callback used to receive.
///
/// **Por qué existe (2026-12-04).** Mientras hubiera una sola suscripción a
/// `postgres_changes`, Realtime le preguntaba a la base qué cambió 96 veces por
/// minuto: el 35 % de todo el tiempo de la base, de noche, con el taller
/// cerrado y sin una fila escrita. Tres equipos con el ERP abierto mantenían 30
/// suscripciones. Ahora cada tabla avisa ella misma por un tema privado de la
/// tienda, y el aviso lleva el id, nunca el contenido: la fila se vuelve a leer
/// aquí, con la sesión de quien mira, antes de entregarla. Unirse al tema
/// prueba que se es de la tienda, no que se puede ver cada fila.
///
/// Los mensajes se procesan de a uno y en orden: leer la fila es asíncrono, y
/// un borrado que adelantara a la lectura de un cambio anterior devolvería a
/// la pantalla una fila que ya no existe.
class TableChangeDispatcher {
  TableChangeDispatcher({
    required this.table,
    required this.tenantId,
    required this.fallbackFilter,
    required this.event,
    required this.readRows,
    required this.columns,
    required this.where,
    required this.reader,
    required this.onChange,
    this.onReload,
  }) : assert(
          !readRows || onReload != null,
          'A listener that reads rows needs onReload: a statement that changes '
          'more rows than a message names cannot be delivered row by row.',
        );

  final String table;

  /// The tenant of the topic; null on a person's own topic.
  final String? tenantId;

  /// How the same rows are asked from `postgres_changes` on the fallback.
  final PostgresChangeFilter fallbackFilter;
  final PostgresChangeEvent event;

  /// Whether the callback needs the row. A callback that only reloads what it
  /// shows receives the id and the routing columns, without a read.
  final bool readRows;
  final String columns;

  /// Routing columns that must match (a conversation, a user) before the row
  /// is read at all.
  final Map<String, String> where;
  final TableRowReader reader;
  final void Function(PostgresChangePayload payload) onChange;

  /// Called when the listener must read again everything it shows: a
  /// statement changed more rows than a message names, a row could not be
  /// read, or the topic came back after a cut during which something of this
  /// listener changed (or it cannot be told).
  final VoidCallback? onReload;

  Future<void> _tail = Future<void>.value();
  bool _closed = false;

  void close() => _closed = true;

  /// A pending chain of deliveries, for tests.
  @visibleForTesting
  Future<void> get settled => _tail;

  void handle(Map<String, dynamic> signal) {
    if (_closed) return;
    if (signal['table'] != table) return;
    final operation = _operation(signal['operation']);
    if (operation == null) return;
    if (event != PostgresChangeEvent.all && event != operation) return;
    if (kDebugMode) {
      // Tabla, operación y cantidad: nunca el contenido de una fila.
      debugPrint(
        '🔔 [TableChanges] $table: llegó un aviso '
        '(${signal['operation']}, ${signal['count'] ?? '?'})',
      );
    }
    _tail = _tail.then((_) => _process(signal, operation)).catchError(
      (Object error, StackTrace stackTrace) {
        debugPrint('⚠️ [TableChanges] $table: $error');
      },
    );
  }

  /// Whether a message the database sent is one this listener would have
  /// acted on: its table, an operation it listens to and, when the message
  /// names its rows, at least one that passes the routing columns.
  bool concerns(Map<String, dynamic> signal) {
    if (signal['table'] != table) return false;
    final operation = _operation(signal['operation']);
    if (operation == null) return false;
    if (event != PostgresChangeEvent.all && event != operation) return false;
    final rows = signal['rows'];
    // It says how many, not which: it cannot be ruled out.
    if (rows is! List) return true;
    for (final raw in rows) {
      if (raw is Map && _matches(Map<String, dynamic>.from(raw))) return true;
    }
    return false;
  }

  /// Something of this listener changed while its topic was away (or it
  /// cannot be told): what it shows is read again, once.
  void reloadAfterGap() {
    if (_closed) return;
    _tail = _tail.then((_) => _reload(PostgresChangeEvent.update));
  }

  /// A `postgres_changes` payload from the fallback path, filtered like a
  /// signal would have been.
  void handleLegacy(PostgresChangePayload payload) {
    if (_closed) return;
    if (where.isNotEmpty) {
      final record =
          payload.newRecord.isNotEmpty ? payload.newRecord : payload.oldRecord;
      // A delete under the default replica identity carries only the key:
      // it cannot be filtered, so it is delivered.
      final canFilter = where.keys.every(record.containsKey);
      if (canFilter && !_matches(record)) return;
    }
    _tail = _tail.then((_) {
      if (!_closed) onChange(payload);
    });
  }

  Future<void> _process(
    Map<String, dynamic> signal,
    PostgresChangeEvent operation,
  ) async {
    if (_closed) return;
    final rows = signal['rows'];
    if (rows is! List) {
      _reload(operation);
      return;
    }
    final matching = <Map<String, dynamic>>[];
    for (final raw in rows) {
      if (raw is! Map) continue;
      final row = Map<String, dynamic>.from(raw);
      if (row['id'] == null) continue;
      if (!_matches(row)) continue;
      matching.add(row);
    }
    if (matching.isEmpty) return;

    if (operation == PostgresChangeEvent.delete) {
      for (final row in matching) {
        _deliver(operation, const {}, _stamped(row));
      }
      return;
    }

    if (!readRows) {
      for (final row in matching) {
        _deliver(operation, _stamped(row), {'id': row['id']});
      }
      return;
    }

    final ids = [for (final row in matching) row['id'].toString()];
    final List<Map<String, dynamic>> read;
    try {
      read = await reader(table, ids, columns);
    } catch (error) {
      debugPrint('⚠️ [TableChanges] $table: no se pudo leer la fila: $error');
      _reload(operation);
      return;
    }
    if (_closed) return;
    final byId = {for (final row in read) row['id']?.toString(): row};
    for (final id in ids) {
      // A row this session cannot read, or one already deleted, stays
      // silent: postgres_changes would not have delivered it either.
      final row = byId[id];
      if (row == null) continue;
      _deliver(operation, row, {'id': id});
    }
  }

  void _reload(PostgresChangeEvent operation) {
    if (_closed) return;
    final reload = onReload;
    if (reload != null) {
      reload();
      return;
    }
    // A callback that only reloads does so on any payload.
    _deliver(operation, const {}, const {});
  }

  void _deliver(
    PostgresChangeEvent operation,
    Map<String, dynamic> newRecord,
    Map<String, dynamic> oldRecord,
  ) {
    if (_closed) return;
    onChange(
      PostgresChangePayload(
        schema: 'public',
        table: table,
        commitTimestamp: DateTime.now().toUtc(),
        eventType: operation,
        newRecord: newRecord,
        oldRecord: oldRecord,
        errors: null,
      ),
    );
  }

  Map<String, dynamic> _stamped(Map<String, dynamic> row) {
    final tenant = tenantId;
    return tenant == null ? row : {...row, 'tenant_id': tenant};
  }

  bool _matches(Map<String, dynamic> row) {
    for (final entry in where.entries) {
      if (row[entry.key]?.toString() != entry.value) return false;
    }
    return true;
  }

  static PostgresChangeEvent? _operation(Object? value) {
    return switch (value) {
      'insert' => PostgresChangeEvent.insert,
      'update' => PostgresChangeEvent.update,
      'delete' => PostgresChangeEvent.delete,
      _ => null,
    };
  }
}

/// One listener on one table of one tenant. Mirrors the part of
/// [RealtimeChannel] its owners used: it is cancelled with [unsubscribe].
class TenantTableChangeSubscription {
  TenantTableChangeSubscription._(
    this._client,
    this._dispatcher,
    this._ledger,
    this._onStatus,
  ) : _gapSince = _ledger.seen;

  /// A listener without a topic of its own, driven by hand.
  @visibleForTesting
  TenantTableChangeSubscription.detached({
    required TableChangeDispatcher dispatcher,
    required TableChangeGapLedger ledger,
    void Function(TenantBroadcastStatus status, Object? error)? onStatus,
  }) : this._(null, dispatcher, ledger, onStatus);

  final SupabaseClient? _client;
  final TableChangeDispatcher _dispatcher;
  final TableChangeGapLedger _ledger;
  final void Function(TenantBroadcastStatus status, Object? error)? _onStatus;

  /// A cut that cannot be told about is answered by reading everything again,
  /// and not more often than this: a socket that keeps dropping must not read
  /// every list on every return.
  static const Duration blindReloadEvery = Duration(minutes: 5);

  TenantBroadcastListener? _listener;
  RealtimeChannel? _fallback;
  bool _joinedOnce = false;
  bool _sawGap = false;
  bool _closed = false;

  /// Until when this listener knows it missed nothing, kept from the moment
  /// its topic went away (or, before the first join, from its creation).
  DateTime? _gapSince;

  /// Something may have been missed and has not been answered yet.
  bool _gapOpen = false;
  bool _recovering = false;
  DateTime? _blindReloadAt;

  String get table => _dispatcher.table;
  bool get isClosed => _closed;

  /// Whether this listener is on the `postgres_changes` fallback.
  bool get usesFallback => _fallback != null;

  Future<void> unsubscribe() async {
    if (_closed) return;
    _closed = true;
    _dispatcher.close();
    final listener = _listener;
    _listener = null;
    final fallback = _fallback;
    _fallback = null;
    if (listener != null) await listener.cancel();
    if (fallback != null) await _client?.removeChannel(fallback);
  }

  @visibleForTesting
  void debugStatus(TenantBroadcastStatus status, [Object? error]) =>
      _handleStatus(status, error);

  @visibleForTesting
  void debugSignal(Map<String, dynamic> signal) => _handleSignal(signal);

  /// The question about a cut, while one is being asked.
  @visibleForTesting
  Future<void>? get recovering => _recovery;
  Future<void>? _recovery;

  void _handleSignal(Map<String, dynamic> signal) {
    if (_closed) return;
    _ledger.alive();
    _dispatcher.handle(signal);
    // A message proves the topic is back: a question that got no answer is
    // asked again.
    if (_gapOpen && !_sawGap) _recoverGap();
  }

  void _handleStatus(TenantBroadcastStatus status, Object? error) {
    if (_closed) return;
    switch (status) {
      case TenantBroadcastStatus.subscribed:
        final hadFallback = _fallback != null;
        if (hadFallback) {
          final fallback = _fallback!;
          _fallback = null;
          unawaited(_client?.removeChannel(fallback));
        }
        final cameBack = _sawGap;
        if (!_joinedOnce && kDebugMode) {
          debugPrint(
            '📡 [TableChanges] ${_dispatcher.table}: escuchando los avisos '
            'de la base (${_listener?.topic.split(':').first ?? 'tema'})',
          );
        }
        _joinedOnce = true;
        _sawGap = false;
        _ledger.alive();
        if (hadFallback) {
          // The switch from the old way to the topic is not covered by
          // either: read again.
          _closeGap();
          _dispatcher.reloadAfterGap();
        } else if (cameBack || _gapOpen) {
          _gapOpen = true;
          _recoverGap();
        }
      case TenantBroadcastStatus.degraded:
        _noteGap();
        if (!_joinedOnce && isRefusedBroadcastJoin(error)) {
          _startFallback(error);
        }
      case TenantBroadcastStatus.closed:
        _noteGap();
    }
    _onStatus?.call(status, error);
  }

  void _noteGap() {
    if (!_gapOpen) {
      _gapOpen = true;
      // Before the first join the moment is the one of its creation.
      if (_joinedOnce) _gapSince = _ledger.seen;
    }
    _sawGap = true;
  }

  void _closeGap() {
    _gapOpen = false;
    _gapSince = null;
  }

  void _recoverGap() {
    if (_recovering || _closed) return;
    _recovering = true;
    _recovery = _askWhatWasMissed().whenComplete(() {
      _recovering = false;
      _recovery = null;
    });
  }

  /// The topic is back. Instead of reading everything again, the database is
  /// asked what it sent meanwhile: nothing of this listener, nothing is read.
  Future<void> _askWhatWasMissed() async {
    final missed = await _ledger.missedSince(_gapSince);
    // Away again while asking: the cut is still open, from the same moment.
    if (_closed || _sawGap) return;
    switch (missed.kind) {
      case MissedTableChangesKind.unanswered:
        // Stays open: the next message or the next return asks again.
        return;
      case MissedTableChangesKind.untold:
        final last = _blindReloadAt;
        final now = DateTime.now();
        if (last != null && now.difference(last) < blindReloadEvery) return;
        _blindReloadAt = now;
        _closeGap();
        _dispatcher.reloadAfterGap();
      case MissedTableChangesKind.known:
        _closeGap();
        final concerned = missed.changes.any(_dispatcher.concerns);
        if (kDebugMode) {
          debugPrint(
            '🔎 [TableChanges] ${_dispatcher.table}: volvió el tema; '
            '${concerned ? 'cambió mientras no escuchaba, se lee de nuevo' : 'nada cambió mientras no escuchaba'}',
          );
        }
        if (concerned) _dispatcher.reloadAfterGap();
    }
  }

  /// The server refused the first join: the database may not send to this
  /// topic yet, or this session is not allowed in. The table is watched the
  /// old way until a join succeeds. A topic that was joined and dropped is
  /// the hub's to bring back; the old way would be down with the same socket.
  void _startFallback(Object? error) {
    final client = _client;
    if (_closed || _joinedOnce || _fallback != null || client == null) return;
    debugPrint(
      '↩️ [TableChanges] ${_dispatcher.table}: el tema rechazó la entrada '
      '($error); se escucha por postgres_changes hasta que se una',
    );
    _fallback = client
        .channel(
          'table-changes-fallback:${_dispatcher.table}:${identityHashCode(this)}',
        )
        .onPostgresChanges(
          event: _dispatcher.event,
          schema: 'public',
          table: _dispatcher.table,
          filter: _dispatcher.fallbackFilter,
          callback: _dispatcher.handleLegacy,
        )
        .subscribe();
  }
}

/// Listens to the rows of a table as the database says they changed.
class TenantTableChanges {
  TenantTableChanges._();

  static final TenantTableChanges instance = TenantTableChanges._();

  SupabaseClient? _ledgerClient;
  TableChangeGapLedger? _ledger;

  TableChangeGapLedger _ledgerFor(SupabaseClient client) {
    final ledger = _ledger;
    if (ledger != null && identical(_ledgerClient, client)) return ledger;
    _ledgerClient = client;
    return _ledger = TableChangeGapLedger(
      ask: (since) async {
        final answer = await client.rpc(
          'table_changes_since_v1',
          params: {'p_since': since?.toUtc().toIso8601String()},
        );
        return Map<String, dynamic>.from(answer as Map);
      },
    );
  }

  /// Starts listening to [table] of [tenantId].
  ///
  /// [onChange] receives what a `postgres_changes` callback received: the
  /// current row in `newRecord` for an insert or an update (read again here
  /// under this session's RLS when [readRows]), and the id and routing
  /// columns in `oldRecord` for a delete. With [readRows] false the callback
  /// only learns that something changed. [where] keeps the rows whose routing
  /// columns match, before anything is read. [onReload] is asked to read
  /// everything again when rows cannot be delivered one by one.
  Future<TenantTableChangeSubscription> listen({
    required SupabaseClient client,
    required String tenantId,
    required String table,
    required void Function(PostgresChangePayload payload) onChange,
    PostgresChangeEvent event = PostgresChangeEvent.all,
    Map<String, String> where = const {},
    bool readRows = true,
    String columns = '*',
    VoidCallback? onReload,
    void Function(TenantBroadcastStatus status, Object? error)? onStatus,
    TableRowReader? reader,
  }) async {
    final dispatcher = TableChangeDispatcher(
      table: table,
      tenantId: tenantId,
      fallbackFilter: PostgresChangeFilter(
        type: PostgresChangeFilterType.eq,
        column: 'tenant_id',
        value: tenantId,
      ),
      event: event,
      readRows: readRows,
      columns: columns,
      where: where,
      reader: reader ?? _readerFor(client),
      onChange: onChange,
      onReload: onReload,
    );
    return _join(client, tableChangesTopic(tenantId), dispatcher, onStatus);
  }

  /// Starts listening to the rows of [table] that concern [userId]: the ones
  /// whose [userColumn] is that person. It joins the person's own topic, which
  /// needs no tenant profile.
  Future<TenantTableChangeSubscription> listenForUser({
    required SupabaseClient client,
    required String userId,
    required String table,
    required String userColumn,
    required void Function(PostgresChangePayload payload) onChange,
    PostgresChangeEvent event = PostgresChangeEvent.all,
    bool readRows = true,
    String columns = '*',
    VoidCallback? onReload,
    void Function(TenantBroadcastStatus status, Object? error)? onStatus,
    TableRowReader? reader,
  }) async {
    final dispatcher = TableChangeDispatcher(
      table: table,
      tenantId: null,
      fallbackFilter: PostgresChangeFilter(
        type: PostgresChangeFilterType.eq,
        column: userColumn,
        value: userId,
      ),
      event: event,
      readRows: readRows,
      columns: columns,
      where: {userColumn: userId},
      reader: reader ?? _readerFor(client),
      onChange: onChange,
      onReload: onReload,
    );
    return _join(client, myTableChangesTopic(userId), dispatcher, onStatus);
  }

  Future<TenantTableChangeSubscription> _join(
    SupabaseClient client,
    String topic,
    TableChangeDispatcher dispatcher,
    void Function(TenantBroadcastStatus status, Object? error)? onStatus,
  ) async {
    final subscription = TenantTableChangeSubscription._(
      client,
      dispatcher,
      _ledgerFor(client),
      onStatus,
    );
    try {
      final listener = await TenantBroadcastHub.instance.listen(
        client: client,
        topic: topic,
        onEvent: subscription._handleSignal,
        onStatus: subscription._handleStatus,
      );
      if (subscription.isClosed) {
        await listener.cancel();
      } else {
        subscription._listener = listener;
      }
    } catch (error) {
      debugPrint(
        '⚠️ [TableChanges] ${dispatcher.table}: no se pudo pedir el tema: '
        '$error',
      );
    }
    return subscription;
  }

  static TableRowReader _readerFor(SupabaseClient client) {
    return (table, ids, columns) async {
      final rows = await client.from(table).select(columns).inFilter('id', ids);
      return [for (final row in rows) Map<String, dynamic>.from(row)];
    };
  }
}
