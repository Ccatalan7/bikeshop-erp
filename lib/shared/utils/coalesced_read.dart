import 'dart:async';

/// Runs a read one at a time. A request that arrives while a read is in
/// flight is answered by **one** more read after it, however many arrive.
///
/// **Por qué existe (2026-12-04).** Un aviso de la base puede llegar en
/// ráfaga: marcar cincuenta notificaciones como leídas es una sentencia que
/// manda cincuenta avisos a cada ERP abierto. Si cada aviso dispara su
/// propia lectura, son cincuenta lecturas al mismo tiempo por equipo para
/// llegar a la misma respuesta. Aquí son dos: la que estaba en camino y una
/// más, que ya ve todo lo que cambió.
///
/// Quien espera [request] espera una lectura que empezó después de pedirla:
/// sirve también para leer justo después de una escritura propia.
class CoalescedRead {
  CoalescedRead(this._read);

  final Future<void> Function() _read;
  Future<void>? _running;
  bool _again = false;

  /// Whether a read is in flight.
  bool get isReading => _running != null;

  Future<void> request() {
    final running = _running;
    if (running != null) {
      _again = true;
      return running;
    }
    return _running = _loop();
  }

  Future<void> _loop() async {
    try {
      do {
        _again = false;
        await _read();
      } while (_again);
    } finally {
      _running = null;
    }
  }
}

/// One [CoalescedRead] per key, kept only while it is reading.
///
/// **Por qué existe (2026-12-04).** Un guardado de un trabajo del taller
/// escribe su fila varias veces, y cada escritura es un aviso: seis «cambió
/// este trabajo» en 213 ms, y otros tantos de su factura. Cada aviso volvía a
/// leer el trabajo entero con sus proyecciones —tres o cuatro pedidos—, así
/// que un equipo que sólo miraba leyó el mismo trabajo 42 veces en veinte
/// segundos. Con esto son dos por ráfaga y por trabajo: la que estaba en
/// camino y una más, que ya ve todo lo que cambió. Los avisos de otro trabajo
/// no esperan a los de éste.
class KeyedCoalescedReads<K> {
  KeyedCoalescedReads(this._read);

  final Future<void> Function(K key) _read;
  final Map<K, CoalescedRead> _reads = {};

  /// Keys with a read in flight.
  int get activeKeys => _reads.length;

  /// Reads [key], or joins the read of [key] that is in flight and asks for
  /// one more after it. Completes when what was asked for has been read; an
  /// error of the read is the caller's.
  Future<void> request(K key) {
    final read = _reads.putIfAbsent(
      key,
      () => CoalescedRead(() => _read(key)),
    );
    return read.request().whenComplete(() {
      if (!read.isReading && identical(_reads[key], read)) _reads.remove(key);
    });
  }

  /// Forgets every key. A read in flight finishes; nothing waits on it here.
  void clear() => _reads.clear();
}
