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
