import 'package:flutter/foundation.dart';

import '../models/agent_today.dart';

/// Lo que se está eligiendo en una ficha. El «volver» sale de aquí antes que de
/// la ficha.
enum AgentTodaySheetStep {
  /// «⋯»: lo que se hace a veces.
  more,

  /// «Después»: para cuándo.
  later,

  /// «No corresponde»: por qué.
  dismiss,

  /// «Pasar a alguien»: a quién.
  handoff,

  /// Los datos que faltan para dejar anotado lo que se hizo.
  note,
}

/// Lo que la ficha dice sobre su botón: algo que no se pudo hacer, o que otra
/// persona cambió mientras se miraba.
typedef AgentTodaySheetNotice = ({String text, bool isProblem});

/// En qué quedó algo que se resolvió en su ficha.
@immutable
class AgentTodayOutcome {
  const AgentTodayOutcome(this.title, {this.detail, this.undo});

  final String title;
  final String? detail;

  /// Lo deja como estaba. Devuelve por qué no se pudo, o nulo si quedó. Nulo si
  /// no se deshace desde aquí.
  final Future<String?> Function()? undo;
}

/// Lo último que se resolvió, como lo muestra la lista: en el lugar de su fila y
/// con «Deshacer». La fila se iba de golpe y el aviso salía al pie, lejos de ella.
@immutable
class AgentTodayReceipt {
  const AgentTodayReceipt({
    required this.item,
    required this.outcome,
    required this.at,
    this.before = const [],
    this.title,
  });

  /// Cuánto se queda. Se va antes si se resuelve otra cosa o se abre una ficha.
  static const lasts = Duration(minutes: 1);

  final AgentTodayItem item;
  final AgentTodayOutcome outcome;
  final DateTime at;

  /// Las que iban antes que ella, de la más cercana a la primera: con la lista
  /// releída, dicen dónde va.
  final List<String> before;

  /// Cuando eran varias y ninguna las nombra a todas.
  final String? title;
}

/// La cosa de «Hoy» abierta en su ficha y el orden en que se recorren.
///
/// Vive con el controlador y no en la pantalla: abrir un chat o una página
/// desmonta el panel, y al volver se está en la misma ficha, con lo escrito.
///
/// El orden se fija al abrir. La lista se relee sola y lo resuelto sale de
/// ella; si el recorrido la siguiera, la cosa de al lado cambiaría bajo el dedo.
class AgentTodaySheet extends ChangeNotifier {
  AgentTodaySheet({DateTime Function() now = DateTime.now}) : _now = now;

  final DateTime Function() _now;
  AgentTodayItem? _item;

  /// Las claves del recorrido, como se veían en la lista.
  List<String> _stops = const [];
  AgentTodaySheetStep? _step;
  AgentTodaySheetNotice? _notice;
  final Map<String, AgentTodayOutcome> _outcomes = {};
  final Map<String, Object> _drafts = {};
  AgentTodayReceipt? _receipt;

  /// La última que se abrió: su fila queda marcada al volver a la lista.
  AgentTodayItem? get item => _item;
  AgentTodaySheetStep? get step => _step;

  AgentTodayOutcome? get outcome => _outcomes[_item?.key];

  /// Va en la ficha y no al pie de la pantalla: ahí tapaba el botón justo cuando
  /// había que reintentar.
  AgentTodaySheetNotice? get notice => _notice;

  void showProblem(String? problem) =>
      _say(problem == null ? null : (text: problem, isProblem: true));

  void showNotice(String text) => _say((text: text, isProblem: false));

  void _say(AgentTodaySheetNotice? notice) {
    if (_notice == notice) return;
    _notice = notice;
    notifyListeners();
  }

  /// Lo que se iba llenando para esta cosa.
  T? draft<T extends Object>() {
    final draft = _drafts[_item?.key];
    return draft is T ? draft : null;
  }

  /// No avisa: lo guarda la misma pantalla que lo muestra.
  void keepDraft(Object? draft) {
    final key = _item?.key;
    if (key == null) return;
    draft == null ? _drafts.remove(key) : _drafts[key] = draft;
  }

  void open(
    AgentTodayItem item, {
    required List<String> among,
    AgentTodaySheetStep? step,
  }) {
    _stops = among.contains(item.key) ? among : [item.key];
    // Un recorrido nuevo: lo que quedó hecho en el anterior ya no se deshace
    // desde aquí.
    _outcomes.keys.forEach(_drafts.remove);
    _outcomes.clear();
    _receipt = null;
    _item = item;
    _step = step;
    _notice = null;
    notifyListeners();
  }

  /// Pasa a otra del mismo recorrido, sin resolver ésta.
  void go(AgentTodayItem item) {
    _item = item;
    _step = null;
    _notice = null;
    notifyListeners();
  }

  /// Lo que se decide aquí trae otra cosa a la lista: se ofrece después de ésta.
  void putNext(String key) {
    final here = _here;
    if (here < 0 || _stops.contains(key)) return;
    _stops = [..._stops.take(here + 1), key, ..._stops.skip(here + 1)];
  }

  void showStep(AgentTodaySheetStep? step) {
    if (_step == step) return;
    _step = step;
    _notice = null;
    notifyListeners();
  }

  /// Vuelve un paso dentro de la ficha. `false` si no había ninguno abierto.
  bool back() {
    final step = _step;
    if (step == null) return false;
    showStep(switch (step) {
      AgentTodaySheetStep.later ||
      AgentTodaySheetStep.dismiss ||
      AgentTodaySheetStep.handoff =>
        AgentTodaySheetStep.more,
      AgentTodaySheetStep.more || AgentTodaySheetStep.note => null,
    });
    return true;
  }

  /// Quedó hecha. Lo que se iba llenando se guarda hasta el próximo recorrido:
  /// deshacer la deja como estaba.
  void finish(AgentTodayOutcome outcome) {
    final item = _item;
    if (item == null) return;
    _outcomes[item.key] = outcome;
    _step = null;
    _notice = null;
    settle(item, outcome, among: _stops);
  }

  /// Quedó hecha desde la lista, donde iba entre [among].
  void settle(
    AgentTodayItem item,
    AgentTodayOutcome outcome, {
    required List<String> among,
    String? title,
  }) {
    final here = among.indexOf(item.key);
    _receipt = AgentTodayReceipt(
      item: item,
      outcome: outcome,
      at: _now(),
      before: [for (var at = here - 1; at >= 0; at--) among[at]],
      title: title,
    );
    notifyListeners();
  }

  /// Lo último que se resolvió, mientras su lugar siga siendo suyo.
  AgentTodayReceipt? receiptAt(DateTime now) => switch (_receipt) {
        final last? when now.difference(last.at) < AgentTodayReceipt.lasts =>
          last,
        _ => null,
      };

  /// Pasó su minuto.
  void forget(AgentTodayReceipt receipt) {
    if (!identical(_receipt, receipt)) return;
    _receipt = null;
    notifyListeners();
  }

  /// Se deshizo, o no se pudo guardar: [key] vuelve a estar por hacer.
  void takeBack(String key) {
    final wasDone = _outcomes.remove(key) != null;
    final isLast = _receipt?.item.key == key;
    if (isLast) _receipt = null;
    if (wasDone || isLast) notifyListeners();
  }

  /// La que se está mirando vuelve a estar por hacer.
  void reopen() {
    if (_item case final item?) takeBack(item.key);
  }

  /// Otro taller u otra cuenta: nada de lo anterior es suyo.
  void clear() {
    if (_item == null && _receipt == null && _drafts.isEmpty) return;
    _item = null;
    _receipt = null;
    _step = null;
    _notice = null;
    _stops = const [];
    _outcomes.clear();
    _drafts.clear();
    notifyListeners();
  }

  int get _here => _item == null ? -1 : _stops.indexOf(_item!.key);

  /// La de al lado que sigue en [today]. Lo que otro resolvió se salta.
  AgentTodayItem? neighbour(AgentToday? today, int direction) {
    final open = _openIn(today);
    for (var at = _here + direction;
        _here >= 0 && at >= 0 && at < _stops.length;
        at += direction) {
      if (open[_stops[at]] case final item?) return item;
    }
    return null;
  }

  /// La que sigue por resolver: las de abajo y después las que quedaron arriba.
  AgentTodayItem? next(AgentToday? today) {
    final here = _here;
    if (here < 0) return null;
    final open = _openIn(today);
    for (var turn = 1; turn < _stops.length; turn++) {
      if (open[_stops[(here + turn) % _stops.length]] case final item?) {
        return item;
      }
    }
    return null;
  }

  Map<String, AgentTodayItem> _openIn(AgentToday? today) => {
        for (final item in today?.everything ?? const <AgentTodayItem>[])
          // La que espera que pase algo no se ofrece: vuelve sola.
          if (item.wait == null && !_outcomes.containsKey(item.key))
            item.key: item,
      };

  /// Lo último que se sabe de ella: si la lista la trajo de nuevo, manda ésa.
  AgentTodayItem? current(AgentToday? today) {
    final open = _item;
    if (open == null) return null;
    for (final item in today?.everything ?? const <AgentTodayItem>[]) {
      if (item.key == open.key) return item;
    }
    return open;
  }

  bool isListed(AgentToday? today) =>
      today?.everything.any((item) => item.key == _item?.key) ?? false;
}
