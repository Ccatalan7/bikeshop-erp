import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/database_refusal.dart';
import '../../../shared/widgets/undo_payment_dialog.dart';
import '../../bikeshop/models/job_next_step.dart' show jobStepMoney;
import '../models/sales_invoice_reading.dart' show invoiceMoment;
import '../models/sales_models.dart';
import '../services/sales_service.dart';

/// «Deshacer pago», igual en las tres pantallas: dice cuál es el último y qué pasa
/// al deshacerlo, lo hace y avisa cómo terminó. Devuelve la venta como quedó; nula
/// si no hay pagos, si la persona lo deja como está, si la base no deja o si no se
/// pudo releer.
Future<Invoice?> undoLastSalesPayment(
  BuildContext context, {
  required SalesService sales,
  required String invoiceId,
  DateTime Function() clock = DateTime.now,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final danger = VinabikeThemeRoles.of(context).danger;
  void say(String text, {bool failed = false}) =>
      messenger.showSnackBar(SnackBar(
        content: Text(text,
            style: failed ? TextStyle(color: danger.onAccent) : null),
        backgroundColor: failed ? danger.accent : null,
      ));
  try {
    final last = await sales.paymentToUndo(invoiceId);
    if (!context.mounted) return null;
    if (last == null) {
      say('No hay pagos para deshacer');
      return null;
    }
    final yes = await askToUndoPayment(
      context,
      payment: '${last.method}, ${invoiceMoment(last.date, now: clock())}',
      amount: jobStepMoney(last.amount),
      inBank: last.inBank,
      together: last.together,
    );
    if (!yes) return null;
    final updated = await sales.undoPayment(invoiceId, last.id);
    say(updated == null
        ? 'Pago deshecho. La factura se actualiza al abrirla de nuevo'
        : 'Pago deshecho');
    return updated;
  } catch (error) {
    debugPrint('[Sales] payment not undone: $error');
    say('No se pudo deshacer el pago: ${salesPaymentRefusal(error)}',
        failed: true);
    return null;
  }
}

/// Por qué la base no dejó deshacer un pago, en una línea.
String salesPaymentRefusal(Object error) => databaseRefusal(error, const [
      (
        'not authorized to register payments',
        'este usuario no tiene permiso para registrar pagos'
      ),
      (
        'Payment invariants failed',
        'los montos de la venta no cuadran: se revisa en Contabilidad'
      ),
    ]);

/// En qué quedó un borrador que se pidió eliminar ([SalesService.deleteInvoice]).
String salesDeletedText(Invoice? left) => left == null
    ? 'Borrador eliminado'
    : 'Quedó anulada, con la historia de su pago';
