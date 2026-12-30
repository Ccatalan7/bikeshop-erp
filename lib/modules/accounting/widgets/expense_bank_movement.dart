import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../shared/access/erp_access.dart';
import '../../../shared/services/current_user_profile_service.dart';
import '../../bikeshop/models/job_next_step.dart' show jobStepMoney;
import '../models/expense_bank_row.dart';
import '../models/expense_page.dart' show expenseSaid;

/// Ir al movimiento del banco que pagó un gasto, también después de cerrar la
/// pantalla. `null` para quien no lleva la contabilidad: no puede abrirlo.
VoidCallback? opensBankMovement(BuildContext context, ExpenseBankRow bank) {
  final route = '/accounting/bank-reconciliation?row=${bank.id}';
  final profile = context.read<CurrentUserProfileService?>()?.profile;
  if (!erpReaches(profile, route)) return null;
  final router = GoRouter.of(context);
  return () => router.push(route);
}

/// Qué pasa al eliminar un gasto que pagó un movimiento del banco, y qué más se
/// va con él: un movimiento dividido vuelve entero.
class ExpenseBankRemoval extends StatelessWidget {
  const ExpenseBankRemoval(this.bank, {super.key, this.style});

  final ExpenseBankRow bank;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
              bank.isBorn
                  ? 'Queda anulado y su movimiento del banco vuelve a quedar por '
                      'aclarar.'
                  : 'Se borra con su asiento y su movimiento del banco vuelve a '
                      'quedar por aclarar. No se puede deshacer.',
              style: style),
          if (bank.others.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(
                bank.isBorn
                    ? 'Se anula también lo demás de ese movimiento'
                    : 'Vuelve también lo demás de ese movimiento',
                style: style),
            const SizedBox(height: 4),
            for (final other in bank.others)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(children: [
                  Expanded(
                      child: Text(expenseSaid(other.what),
                          maxLines: 1, overflow: TextOverflow.ellipsis)),
                  const SizedBox(width: 16),
                  Text(jobStepMoney(other.amount),
                      style: const TextStyle(
                          fontFeatures: [FontFeature.tabularFigures()])),
                ]),
              ),
          ],
        ],
      );
}
