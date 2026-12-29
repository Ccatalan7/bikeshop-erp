import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/expense_entry_check.dart';

/// Pregunta por un gasto mientras se escribe.
///
/// Espera a que se deje de escribir, vale sólo la última respuesta, y si la
/// pregunta falla el formulario sigue igual: esto ayuda, no es un paso.
class ExpenseEntryWatch extends ChangeNotifier {
  ExpenseEntryWatch(
    this._ask, {
    this.pause = const Duration(milliseconds: 450),
  });

  final Future<ExpenseEntryCheck> Function(ExpenseEntry entry) _ask;
  final Duration pause;

  ExpenseEntry? _entry;
  Timer? _timer;
  bool _disposed = false;

  ExpenseEntryCheck get check => _check;
  ExpenseEntryCheck _check = ExpenseEntryCheck.nothing;

  /// Se llama con cada cambio del formulario; lo que no cambió no se pregunta.
  void look(ExpenseEntry entry) {
    if (entry == _entry) return;
    _entry = entry;
    _timer?.cancel();
    _timer = Timer(pause, () => unawaited(_run(entry)));
  }

  Future<void> _run(ExpenseEntry entry) async {
    var check = ExpenseEntryCheck.nothing;
    if (entry.text.trim().length > 2 ||
        entry.supplierName.trim().length > 2 ||
        entry.document.trim().length > 2) {
      try {
        check = await _ask(entry);
      } catch (error) {
        debugPrint('[ExpenseEntryWatch] $error');
      }
    }
    if (_disposed || entry != _entry) return;
    if (check.accountId == _check.accountId &&
        check.noted?.id == _check.noted?.id) {
      return;
    }
    _check = check;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}
