import 'dart:async';
import 'dart:collection';

/// Cuántas lecturas le pide el ERP a la base al mismo tiempo.
///
/// **Por qué existe (2026-12-30).** Abrir el ERP pide unas 25 lecturas en el
/// mismo segundo, y cada una que sale mientras las otras esperan le abre a la
/// base una conexión nueva, que parte cargando todo de cero. La base tiene poca
/// memoria: a Vicente, «Hoy» le falló dos veces en un día por pasar de ocho
/// segundos, cuando sola toma menos de uno. Medido con los mismos 18 pedidos
/// del arranque: todas juntas, 2,1 a 2,2 s y «Hoy» al final; de a seis, 2,1 s y
/// «Hoy» a los 1,2 s. Es lo mismo que hace un navegador con cada sitio.
///
/// Van en el orden en que se pidieron. Una que se demora más de [patience] deja
/// pasar a la siguiente sin haber terminado: con la red cortada, seis lecturas
/// colgadas no pueden tener esperando a todo lo demás.
class ReadLanes {
  ReadLanes({this.width = 6, this.patience = const Duration(seconds: 4)})
      : assert(width > 0);

  final int width;
  final Duration patience;

  int _busy = 0;
  final Queue<Completer<void>> _waiting = Queue<Completer<void>>();

  /// Las que esperan su turno.
  int get waiting => _waiting.length;

  Future<T> run<T>(Future<T> Function() read) async {
    if (_busy >= width) {
      final turn = Completer<void>();
      _waiting.add(turn);
      // Quien termina entrega su lugar: [_busy] no cambia.
      await turn.future;
    } else {
      _busy += 1;
    }
    var left = false;
    void leave() {
      if (left) return;
      left = true;
      if (_waiting.isEmpty) {
        _busy -= 1;
      } else {
        _waiting.removeFirst().complete();
      }
    }

    final slow = Timer(patience, leave);
    try {
      return await read();
    } finally {
      slow.cancel();
      leave();
    }
  }
}
