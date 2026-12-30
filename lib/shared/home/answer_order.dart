/// Las respuestas a algo que se pide más de una vez: se muestra la primera que
/// llega, y nunca una más vieja que la que ya se ve.
///
/// Al abrir el Inicio, el canal en vivo entra un momento después y pide releer
/// por si algo cambió entremedio. Quedarse sólo con la última respuesta botaba
/// la que ya venía en camino: la franja esperaba a la segunda (2026-12-30).
class AnswerOrder {
  int _asked = 0;
  int _shown = 0;

  /// El número de una lectura que parte.
  int ask() => ++_asked;

  /// Si [request] es la última que se pidió.
  bool isLast(int request) => request == _asked;

  /// Si la respuesta de [request] se muestra. Con un sí, las anteriores ya no.
  bool show(int request) {
    if (request <= _shown) return false;
    _shown = request;
    return true;
  }

  /// Lo que venga en camino ya no sirve: es de otro taller, o de otra cosa.
  void drop() => _shown = _asked;
}
