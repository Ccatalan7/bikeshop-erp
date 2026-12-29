import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../shared/access/erp_access.dart';
import '../../../shared/services/current_user_profile_service.dart';
import '../models/expense.dart';

/// Si esta persona puede corregir o eliminar [expense]. Con contabilidad,
/// cualquiera; quien compra sin llevarla ve también el flete que anotó otra
/// persona, y ése no lo cambia. La base pide lo mismo
/// (`require_expense_internal`): aquí se dice antes de abrir el formulario.
bool expenseIsMineToChange(BuildContext context, Expense expense) {
  final profile = context.read<CurrentUserProfileService?>()?.profile;
  if (erpCan(profile, ErpAccess.accounting) ||
      expense.createdBy == null ||
      expense.createdBy == profile?.userId) {
    return true;
  }
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(const SnackBar(content: Text('Lo anotó otra persona')));
  return false;
}
