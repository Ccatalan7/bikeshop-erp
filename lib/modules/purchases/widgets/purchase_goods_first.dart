import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import '../../../shared/utils/shop_time.dart';
import '../../../shared/utils/error_words.dart';
import '../../../shared/widgets/fact_list.dart';
import '../../../shared/widgets/undo_payment_dialog.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../bikeshop/models/job_next_step.dart' show jobStepMoney;
import '../../sales/models/sales_invoice_reading.dart' show invoiceDay;
import '../models/purchase_invoice.dart';
import '../models/purchase_payment.dart';
import '../models/purchase_reading.dart' show purchaseUnits;
import '../models/purchase_receipt.dart';
import '../services/purchase_receiving_service.dart';
import '../services/purchase_service.dart';

/// En qué terminó una compra que volvía atrás con algo adentro.
class PurchaseStepBack {
  const PurchaseStepBack._(
      {this.purchase, this.text = '', this.isDone = false});

  /// Salió todo y la compra volvió. Si no, la persona no quiso o la base no dejó, y
  /// no se movió nada.
  final bool isDone;

  /// La compra como quedó.
  final PurchaseInvoice? purchase;

  /// «12 unidades fuera del stock, 3 productos bajo cero hasta recibirla de nuevo,
  /// pago de $30.000 deshecho». Vacío si ya no había nada que sacar.
  final String text;
}

String goodsOutText(int units, int belowZero) => [
      '${purchaseUnits(units)} fuera del stock',
      if (belowZero > 0)
        '${_products(belowZero)} bajo cero hasta recibirla de nuevo',
    ].join(', ');

String _products(int count) => count == 1 ? '1 producto' : '$count productos';

/// Lo que se deshace y lo que vuelve a quedar a favor, por separado.
({List<double> undone, List<double> inFavor}) _money(
        PurchaseGoodsInside inside) =>
    (
      undone: [
        for (final payment in inside.payments)
          if (!payment.inFavor) payment.amount
      ],
      inFavor: [
        for (final payment in inside.payments)
          if (payment.inFavor) payment.amount
      ],
    );

String _sum(List<double> amounts) =>
    jobStepMoney(amounts.fold(0, (sum, amount) => sum + amount));

String purchaseOutText(PurchaseGoodsInside inside) {
  final (:undone, :inFavor) = _money(inside);
  return [
    if (inside.receipts.isNotEmpty)
      goodsOutText(inside.units, inside.belowZero),
    if (undone.length == 1) 'pago de ${_sum(undone)} deshecho',
    if (undone.length > 1)
      '${undone.length} pagos por ${_sum(undone)} deshechos',
    if (inFavor.isNotEmpty) '${_sum(inFavor)} a favor',
  ].join(', ');
}

/// Por qué la base no dejó, en una línea.
String purchaseRefusal(Object error) => errorWords(error, const [
      (
        'posted supplier returns',
        'tiene una devolución al proveedor, que se anula primero'
      ),
      (
        'discrepancy resolutions',
        'tiene una diferencia ya resuelta, que se anula primero'
      ),
      ('reserved for online orders', 'un pedido web tiene apartada una parte'),
      ('Insufficient current stock', 'una parte ya se vendió'),
      (
        'accounting review',
        'el asiento de su pago no está claro: se revisa en Contabilidad'
      ),
    ]);

/// En qué quedó un borrador que se pidió eliminar
/// ([PurchaseService.deletePurchaseInvoice]).
String purchaseDeletedText(PurchaseInvoice? left) => switch (left?.status) {
      null => 'Borrador eliminado',
      PurchaseInvoiceStatus.cancelled =>
        'Quedó anulada, con la historia de su pago',
      _ => 'El borrador no se eliminó',
    };

/// Una compra no vuelve a borrador (ni a enviada) con mercadería o pagos adentro:
/// quedaría stock sin compra, o plata que paga una deuda que ya no está. La base
/// tampoco la deja (`purchase_step_back_guard`, 20261231203000 y 20261231204000).
///
/// Si hay algo adentro lo muestra, ofrece sacarlo y la devuelve en la misma
/// operación. Nulo si no hay nada que sacar: el que llama sigue como siempre.
Future<PurchaseStepBack?> stepBackTakingGoodsOut(
  BuildContext context, {
  required PurchaseService service,
  required String purchaseId,
  required PurchaseInvoiceStatus from,
  required PurchaseInvoiceStatus to,
  DateTime Function() clock = shopNow,
}) async {
  if (from != PurchaseInvoiceStatus.confirmed ||
      (to != PurchaseInvoiceStatus.draft && to != PurchaseInvoiceStatus.sent)) {
    return null;
  }
  final inside = await PurchaseReceivingService().goodsInside(purchaseId);
  if (inside.isEmpty) return null;
  if (!context.mounted) return const PurchaseStepBack._();
  return await showDialog<PurchaseStepBack>(
        context: context,
        builder: (_) => _GoodsInsideDialog(
          service: service,
          purchaseId: purchaseId,
          to: to,
          inside: inside,
          now: clock(),
        ),
      ) ??
      const PurchaseStepBack._();
}

/// El último pago de una compra y qué pasa al deshacerlo, con la misma pregunta en
/// las tres pantallas. Nulo si no hay ninguno, o si la persona lo deja como está.
Future<PurchasePayment?> askToUndoPurchasePayment(
  BuildContext context, {
  required PurchaseService service,
  required String purchaseId,
  DateTime Function() clock = shopNow,
}) async {
  // Sólo agrega qué pasa con el banco: sin eso, se pregunta igual.
  final goods = PurchaseReceivingService().goodsInside(purchaseId).catchError(
        (_) => const PurchaseGoodsInside(),
      );
  final payments = await service.getPaymentsForInvoice(purchaseId);
  final inside = await goods;
  if (!context.mounted) return null;
  if (payments.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No hay pagos para deshacer')));
    return null;
  }
  final last = payments.reduce((a, b) => b.date.isAfter(a.date) ? b : a);
  final known =
      inside.payments.where((payment) => payment.id == last.id).firstOrNull;
  final day = invoiceDay(last.date, now: clock());
  final yes = await askToUndoPayment(
    context,
    payment: known == null ? 'Pago del $day' : '${known.method}, $day',
    amount: jobStepMoney(last.amount),
    inBank: known?.inBank ?? false,
    inFavor: known?.inFavor ?? false,
  );
  return yes ? last : null;
}

class _GoodsInsideDialog extends StatefulWidget {
  const _GoodsInsideDialog({
    required this.service,
    required this.purchaseId,
    required this.to,
    required this.inside,
    required this.now,
  });

  final PurchaseService service;
  final String purchaseId;
  final PurchaseInvoiceStatus to;
  final PurchaseGoodsInside inside;
  final DateTime now;

  @override
  State<_GoodsInsideDialog> createState() => _GoodsInsideDialogState();
}

class _GoodsInsideDialogState extends State<_GoodsInsideDialog> {
  late PurchaseGoodsInside _inside = widget.inside;
  bool _busy = false;
  String? _refused;

  Future<void> _takeOut() async {
    setState(() {
      _busy = true;
      _refused = null;
    });
    final inside = _inside;
    try {
      final purchase = await widget.service.stepBackTakingGoodsOut(
        widget.purchaseId,
        widget.to,
        receiptIds: [for (final receipt in inside.receipts) receipt.id],
        paymentIds: [for (final payment in inside.payments) payment.id],
      );
      if (!mounted) return;
      Navigator.of(context).pop(PurchaseStepBack._(
        isDone: true,
        purchase: purchase,
        text: purchaseOutText(inside),
      ));
    } catch (error) {
      debugPrint('[Purchase] goods not out: $error');
      await _said(error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Si entretanto entró otra entrega o se pagó algo, se muestra lo que hay ahora y
  /// se decide de nuevo.
  Future<void> _said(Object error) async {
    var why = 'No se pudo volver atrás: ${purchaseRefusal(error)}';
    var inside = _inside;
    if (error is PostgrestException &&
        const {'purchase_goods_changed', 'purchase_payment_still_posted'}
            .contains(error.hint)) {
      try {
        inside =
            await PurchaseReceivingService().goodsInside(widget.purchaseId);
        why = 'Cambió mientras tanto: esto es lo que hay ahora';
      } catch (error) {
        debugPrint('[Purchase] goods inside: $error');
      }
    }
    if (!mounted) return;
    setState(() {
      _inside = inside;
      _refused = why;
    });
  }

  @override
  Widget build(BuildContext context) {
    final receipts = _inside.receipts;
    final payments = _inside.payments;
    final (:undone, :inFavor) = _money(_inside);
    final isDraft = widget.to == PurchaseInvoiceStatus.draft;
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        title: Text(switch ((receipts.isNotEmpty, payments.isNotEmpty)) {
          (true, false) => 'La mercadería ya entró',
          (true, true) => 'Ya entró y está pagada en parte',
          (false, true) => 'Está pagada en parte',
          (false, false) => 'Ya no tiene nada adentro',
        }),
        content: FactList(refused: _refused, [
          if (receipts.isNotEmpty)
            Fact('Sale del stock', purchaseUnits(_inside.units)),
          for (final receipt in receipts)
            Fact(
                '${receipt.number}, '
                '${invoiceDay(receipt.receivedAt, now: widget.now)}',
                receipts.length > 1 ? '${receipt.units}' : '',
                isDetail: true),
          if (receipts.isNotEmpty && _inside.belowZero > 0)
            Fact('Bajo cero, ya vendidos', _products(_inside.belowZero),
                isWarning: true),
          for (final (name, amounts, isFavor) in [
            (
              undone.length == 1
                  ? 'Se deshace el pago'
                  : 'Se deshacen ${undone.length} pagos',
              undone,
              false
            ),
            ('Vuelve a quedar a favor', inFavor, true),
          ])
            if (amounts.isNotEmpty) ...[
              Fact(name, _sum(amounts)),
              for (final payment in payments)
                if (payment.inFavor == isFavor)
                  Fact(
                      '${payment.method}, '
                      '${invoiceDay(payment.date, now: widget.now)}',
                      amounts.length > 1 ? jobStepMoney(payment.amount) : '',
                      isDetail: true),
            ],
          if (payments.any((payment) => payment.inBank)) bankMovementLeft,
          Fact('La compra queda', isDraft ? 'En borrador' : 'Enviada'),
          const Fact('Su asiento contable', 'Se borra'),
        ]),
        actions: [
          VbButton(
            label: 'Cancelar',
            variant: VbButtonVariant.text,
            onPressed: _busy ? null : () => Navigator.of(context).pop(),
          ),
          VbButton(
            key: const ValueKey('purchase-goods-out'),
            label: switch ((receipts.length, undone.length)) {
              (0, 0) => isDraft ? 'Volver a borrador' : 'Volver a enviada',
              (1, 0) => 'Anular la recepción',
              (final count, 0) => 'Anular las $count recepciones',
              (0, 1) => 'Deshacer el pago',
              (0, final count) => 'Deshacer los $count pagos',
              _ => 'Deshacer todo',
            },
            variant: receipts.isEmpty && undone.isEmpty
                ? VbButtonVariant.primary
                : VbButtonVariant.destructive,
            busy: _busy,
            onPressed: _takeOut,
          ),
        ],
      ),
    );
  }
}
