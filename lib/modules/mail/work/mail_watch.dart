import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/services/tenant_broadcast_channel.dart';
import '../../../shared/services/tenant_table_changes.dart';
import 'mail_work_models.dart';

/// Abre el aviso de una tabla del correo y devuelve cómo cerrarlo.
typedef MailChangeListen = Future<Future<void> Function()> Function({
  required String table,
  required VoidCallback onChange,
  required void Function(TenantBroadcastStatus status) onStatus,
});

/// Cuándo volver a leer el correo (R-08, 2026-12-09).
///
/// Antes el número del menú se pedía cada 3 minutos desde cada ERP abierto, y
/// la pantalla del correo cada minuto, porque el estado de un correo cambia
/// con otros registros (un pago, una compra, una respuesta) sin que nadie
/// avisara. Desde `20261209234100` la base avisa por el tema de la tienda
/// cuando cambia un correo, el estado guardado de uno o el encendido de una
/// casilla, y el conteo dice cuándo cambia sólo por la hora (`changes_at`,
/// contado desde `as_of`, el reloj de la base). Entre una cosa y otra no se
/// pregunta.
///
/// Defensa, y es defensa: una lectura cada [liveReadEvery] con los avisos
/// vivos, por si uno se pierde, y cada [degradedReadEvery] sin ellos, que es
/// lo que se hacía antes.
class MailWatch {
  MailWatch({
    required this.onDue,
    MailChangeListen? listen,
    this.debounce = const Duration(milliseconds: 1500),
    this.liveReadEvery = const Duration(minutes: 30),
    this.degradedReadEvery = const Duration(minutes: 3),
    this.tick = const Duration(minutes: 1),
  }) : _listen = listen;

  /// Las tablas cuyo cambio puede mover una lista o un número del correo.
  static const List<String> tables = [
    'mail_messages',
    'mail_message_states',
    'mail_mailboxes',
  ];

  /// Lo que hay que hacer cuando toca leer: el número, la lista o el correo
  /// abierto.
  final VoidCallback onDue;
  final Duration debounce;
  final Duration liveReadEvery;
  final Duration degradedReadEvery;
  final Duration tick;

  final MailChangeListen? _listen;
  final Map<String, TenantBroadcastStatus> _status = {};
  final List<Future<void> Function()> _closers = [];
  Timer? _debounceTimer;
  Timer? _clockTimer;
  Timer? _tickTimer;
  // Lo que pasó desde la última lectura, contado por el mismo tic que mira
  // el reloj (con la app dormida el tic también duerme, y la defensa espera).
  Duration _sinceRead = Duration.zero;
  bool _started = false;
  bool _stopped = false;

  /// Todos los avisos llegan: la defensa espera más.
  bool get live =>
      _status.length == tables.length &&
      _status.values.every((s) => s == TenantBroadcastStatus.subscribed);

  @visibleForTesting
  bool get clockArmed => _clockTimer?.isActive ?? false;

  /// Empieza la defensa y los avisos de la tienda [tenantId]. Sin la tienda
  /// (no se pudo saber al partir) no hay avisos que abrir: queda la defensa,
  /// a su paso de siempre.
  Future<void> start({required String? tenantId, SupabaseClient? client}) async {
    if (_started || _stopped) return;
    _started = true;
    _sinceRead = Duration.zero;
    _tickTimer = Timer.periodic(tick, (_) => _readWhenDue());
    if (tenantId == null) return;
    final listen =
        _listen ?? _tableChanges(client ?? Supabase.instance.client, tenantId);
    for (final table in tables) {
      try {
        final close = await listen(
          table: table,
          onChange: _changed,
          onStatus: (status) => _status[table] = status,
        );
        if (_stopped) {
          await close();
          return;
        }
        _closers.add(close);
      } catch (error) {
        // Sin el aviso de una tabla queda la defensa, a su paso de siempre.
        debugPrint('⚠️ [MailWatch] $table: sin aviso ($error)');
      }
    }
  }

  /// Se leyó: la defensa cuenta desde ahora.
  void read() {
    _sinceRead = Duration.zero;
  }

  /// Se leyó el conteo: además, a la hora en que cambia sólo por el reloj se
  /// vuelve a leer.
  void counted(MailCounts counts) {
    read();
    _clockTimer?.cancel();
    _clockTimer = null;
    final wait = counts.clockChangeIn;
    if (wait == null || _stopped) return;
    // Un segundo después de la hora: la base cuenta con `>` y `<`.
    _clockTimer = Timer(wait + const Duration(seconds: 1), _due);
  }

  Future<void> stop() async {
    if (_stopped) return;
    _stopped = true;
    _debounceTimer?.cancel();
    _clockTimer?.cancel();
    _tickTimer?.cancel();
    final closers = List.of(_closers);
    _closers.clear();
    for (final close in closers) {
      try {
        await close();
      } catch (_) {}
    }
  }

  /// Varios avisos seguidos (una sincronización trae varios correos) son una
  /// sola lectura.
  void _changed() {
    if (_stopped) return;
    _debounceTimer?.cancel();
    _debounceTimer = Timer(debounce, _due);
  }

  void _readWhenDue() {
    _sinceRead += tick;
    final every = live ? liveReadEvery : degradedReadEvery;
    if (_sinceRead >= every) _due();
  }

  void _due() {
    if (_stopped) return;
    read();
    onDue();
  }

  static MailChangeListen _tableChanges(
      SupabaseClient client, String tenantId) {
    return ({required table, required onChange, required onStatus}) async {
      final subscription = await TenantTableChanges.instance.listen(
        client: client,
        tenantId: tenantId,
        table: table,
        readRows: false,
        onChange: (_) => onChange(),
        onReload: onChange,
        onStatus: (status, _) => onStatus(status),
      );
      return subscription.unsubscribe;
    };
  }
}
