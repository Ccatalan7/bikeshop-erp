import 'package:flutter/material.dart';

import 'fact_list.dart';
import 'vb_button.dart';

/// El movimiento del banco que explicaba un pago deshecho vuelve como pregunta.
const bankMovementLeft = Fact('Su movimiento del banco', 'Por aclarar');

/// «¿Deshacer el pago?», la misma pregunta en una venta y en una compra: cuál es y
/// qué pasa con su asiento, con el banco y con lo que se había transferido antes.
///
/// [together]: cuántos pagos más explicaba ese movimiento del banco, que también
/// quedan sin calzar.
Future<bool> askToUndoPayment(
  BuildContext context, {
  required String payment,
  required String amount,
  bool inBank = false,
  int together = 0,
  bool inFavor = false,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('¿Deshacer el pago?'),
        content: FactList([
          Fact(payment, amount),
          const Fact('Su asiento contable', 'Se borra'),
          if (inBank) bankMovementLeft,
          if (inBank && together > 0)
            Fact(
                together == 1
                    ? 'También explica otro pago'
                    : 'También explica otros $together pagos',
                '',
                isDetail: true),
          if (inFavor) const Fact('Lo transferido', 'Vuelve a quedar a favor'),
        ]),
        actions: [
          VbButton(
            label: 'Cancelar',
            variant: VbButtonVariant.text,
            onPressed: () => Navigator.of(context).pop(false),
          ),
          VbButton(
            key: const ValueKey('undo-payment'),
            label: 'Deshacer pago',
            variant: VbButtonVariant.destructive,
            onPressed: () => Navigator.of(context).pop(true),
          ),
        ],
      ),
    ) ??
    false;
