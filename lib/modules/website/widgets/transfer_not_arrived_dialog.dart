import 'package:flutter/material.dart';

import '../../../shared/utils/chilean_utils.dart';
import '../../../shared/widgets/fact_list.dart';
import '../../../shared/widgets/undo_payment_dialog.dart' show bankMovementLeft;
import '../../../shared/widgets/vb_button.dart';
import '../models/online_order_workflow_policy.dart';
import '../models/website_models.dart';

/// «¿No llegó la transferencia?»: cómo queda el pedido, su venta, el producto y lo
/// que sabe el cliente. No es una devolución: esa plata nunca entró.
///
/// [inBank]: el pago está calzado con un abono de la cartola.
Future<bool> askTransferNotArrived(
  BuildContext context, {
  required OnlineOrder order,
  bool inBank = false,
}) async {
  final gone = OnlineOrderWorkflowPolicy.hasLeftTheShop(order.status);
  final one = order.items.length == 1;
  return await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: const Text('¿No llegó la transferencia?'),
          content: FactList([
            Fact(order.orderNumber, ChileanUtils.formatCurrency(order.total)),
            Fact(
                'Pedido',
                !gone
                    ? 'Espera su pago'
                    : order.status == 'delivered'
                        ? 'Entregado, sin pagar'
                        : 'Despachado, sin pagar'),
            if (order.salesInvoiceId == null)
              const Fact('Lo que viene a pedido', 'Se pide cuando pague')
            else ...[
              Fact('Venta', gone ? 'Queda por cobrar' : 'Fuera de los libros'),
              if (!gone)
                Fact(one ? 'Producto' : 'Productos',
                    one ? 'Apartado un día' : 'Apartados un día'),
            ],
            if (inBank)
              Fact(bankMovementLeft.name, bankMovementLeft.value,
                  isWarning: true),
            const Fact('Correo al cliente', 'No se envía'),
          ]),
          actions: [
            VbButton(
              label: 'Cancelar',
              variant: VbButtonVariant.text,
              onPressed: () => Navigator.of(context).pop(false),
            ),
            VbButton(
              key: const ValueKey('transfer-not-arrived'),
              label: 'No llegó',
              onPressed: () => Navigator.of(context).pop(true),
            ),
          ],
        ),
      ) ??
      false;
}
