import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../shared/widgets/save_failure_feedback.dart';
import '../models/cash_count_copy.dart';
import '../services/cash_count_service.dart';
import '../services/expense_service.dart';

/// El flete que el taller pagó al recibir, a su gasto y con la caja: un toque,
/// desde «Hoy» o desde la página de la caja.
///
/// Deshacerlo es borrar ese gasto, y el flete vuelve a la lista.
Future<void> recordCashFreight(
  BuildContext context,
  String freightOrder, {
  CashCountService? service,
}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final expenses = _expenses(context);
  final CashFreight saved;
  try {
    saved = await (service ?? CashCountService()).recordFreight(freightOrder);
  } catch (error) {
    debugPrint('[Cash] freight failed: $error');
    if (context.mounted) {
      showSaveFailure(context, error, failed: 'No se anotó el flete');
    }
    return;
  }
  messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      persist: false,
      content: Text(saved.already
          ? 'Ese flete ya estaba anotado'
          : 'Flete anotado · ${cashMoney(saved.amount)}'),
      action: saved.already || expenses == null
          ? null
          : SnackBarAction(
              label: 'Deshacer',
              onPressed: () =>
                  unawaited(_undo(messenger, expenses, saved.expenseId)),
            ),
    ));
}

Future<void> _undo(
  ScaffoldMessengerState messenger,
  ExpenseService expenses,
  String expenseId,
) async {
  try {
    await expenses.deleteExpense(expenseId);
  } catch (error) {
    debugPrint('[Cash] freight undo failed: $error');
    messenger
        .showSnackBar(const SnackBar(content: Text('No se pudo deshacer')));
  }
  CashCountService.changes.value++;
}

ExpenseService? _expenses(BuildContext context) {
  try {
    return context.read<ExpenseService>();
  } on ProviderNotFoundException {
    return null;
  }
}
