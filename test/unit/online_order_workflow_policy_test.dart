import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/website/models/online_order_transfer.dart';
import 'package:vinabike_erp/modules/website/models/online_order_workflow_policy.dart';
import 'package:vinabike_erp/modules/website/models/website_models.dart';

void main() {
  group('OnlineOrderWorkflowPolicy', () {
    test('offers only forward shipping transitions', () {
      expect(
        OnlineOrderWorkflowPolicy.legalNextStatuses(
          currentStatus: 'pending',
          deliveryType: 'shipping',
        ),
        ['confirmed', 'cancelled'],
      );
      expect(
        OnlineOrderWorkflowPolicy.legalNextStatuses(
          currentStatus: 'confirmed',
          deliveryType: 'shipping',
        ),
        ['shipped', 'processing', 'cancelled'],
      );
      expect(
        OnlineOrderWorkflowPolicy.legalNextStatuses(
          currentStatus: 'processing',
          deliveryType: 'shipping',
        ),
        ['shipped', 'cancelled'],
      );
      expect(
        OnlineOrderWorkflowPolicy.legalNextStatuses(
          currentStatus: 'shipped',
          deliveryType: 'shipping',
        ),
        ['delivered'],
      );
    });

    test('branches pickup orders through ready for pickup', () {
      expect(
        OnlineOrderWorkflowPolicy.legalNextStatuses(
          currentStatus: 'confirmed',
          deliveryType: 'pickup',
        ),
        ['processing', 'cancelled'],
      );
      expect(
        OnlineOrderWorkflowPolicy.legalNextStatuses(
          currentStatus: 'processing',
          deliveryType: 'pickup',
        ),
        ['ready_for_pickup', 'cancelled'],
      );
      expect(
        OnlineOrderWorkflowPolicy.legalNextStatuses(
          currentStatus: 'ready_for_pickup',
          deliveryType: 'pickup',
        ),
        ['delivered'],
      );
    });

    test('paid orders never offer the destructive cancellation shortcut', () {
      expect(
        OnlineOrderWorkflowPolicy.legalNextStatuses(
          currentStatus: 'pending',
          deliveryType: 'shipping',
          paymentStatus: 'paid',
        ),
        ['confirmed'],
      );
      expect(
        OnlineOrderWorkflowPolicy.legalNextStatuses(
          currentStatus: 'processing',
          deliveryType: 'shipping',
          paymentStatus: 'refunded',
        ),
        ['shipped'],
      );
    });

    test('delivered and cancelled orders are terminal', () {
      for (final status in ['delivered', 'cancelled']) {
        expect(OnlineOrderWorkflowPolicy.isTerminal(status), isTrue);
        expect(
          OnlineOrderWorkflowPolicy.legalNextStatuses(
            currentStatus: status,
            deliveryType: 'shipping',
          ),
          isEmpty,
        );
      }

      final cancelled = OnlineOrderWorkflowPolicy.definitionFor('cancelled');
      expect(cancelled.meaning, contains('no se prepara'));
      expect(cancelled.meaning, contains('solicita un nuevo pago'));
    });

    test('manual payment is restricted to pending bank transfers with invoice',
        () {
      expect(
        OnlineOrderWorkflowPolicy.canConfirmManualPayment(
          orderStatus: 'confirmed',
          paymentStatus: 'pending',
          paymentMethod: 'transferencia',
          hasInvoice: true,
        ),
        isTrue,
      );
      expect(
        OnlineOrderWorkflowPolicy.canConfirmManualPayment(
          orderStatus: 'confirmed',
          paymentStatus: 'pending',
          paymentMethod: 'mercadopago',
          hasInvoice: true,
        ),
        isFalse,
      );
      expect(
        OnlineOrderWorkflowPolicy.canConfirmManualPayment(
          orderStatus: 'cancelled',
          paymentStatus: 'pending',
          paymentMethod: 'bank_transfer',
          hasInvoice: true,
        ),
        isFalse,
      );
      expect(
        OnlineOrderWorkflowPolicy.canConfirmManualPayment(
          orderStatus: 'confirmed',
          paymentStatus: 'pending',
          paymentMethod: 'bank_transfer',
          hasInvoice: false,
        ),
        isFalse,
      );
    });

    test('only a paid bank transfer can be said not to have arrived', () {
      bool can(String payment, String? method, [String status = 'confirmed']) =>
          OnlineOrderWorkflowPolicy.canMarkTransferNotArrived(
            orderStatus: status,
            paymentStatus: payment,
            paymentMethod: method,
          );
      expect(can('paid', 'transfer'), isTrue);
      expect(can('paid', 'bank_transfer', 'delivered'), isTrue);
      expect(can('pending', 'transfer'), isFalse);
      expect(can('refunded', 'transfer'), isFalse);
      expect(can('paid', 'mercadopago'), isFalse);
      expect(can('paid', 'transfer', 'cancelled'), isFalse);
    });

    test('guide definitions include both delivery branches and ownership', () {
      final statuses = OnlineOrderWorkflowPolicy.definitions
          .map((definition) => definition.status)
          .toSet();
      expect(statuses, containsAll(['shipped', 'ready_for_pickup']));
      expect(
        OnlineOrderWorkflowPolicy.definitionFor('confirmed').owner,
        'Trabajador de Viñabike',
      );
      expect(
        OnlineOrderWorkflowPolicy.isWebhookOwnedPayment('mercado_pago'),
        isTrue,
      );
    });

    test('each order falls in the list of what the shop has to do', () {
      OnlineOrderQueue queue(
        String status,
        String payment, {
        bool attention = false,
      }) =>
          OnlineOrderWorkflowPolicy.queueFor(
            status: status,
            paymentStatus: payment,
            paymentNeedsAttention: attention,
          );

      expect(queue('confirmed', 'paid'), OnlineOrderQueue.attend);
      expect(queue('processing', 'paid'), OnlineOrderQueue.attend);
      // Paid in Mercado Pago, sale still to create: the shop acts first.
      expect(
        queue('pending', 'paid', attention: true),
        OnlineOrderQueue.attend,
      );
      expect(queue('pending', 'pending'), OnlineOrderQueue.awaitingPayment);
      expect(queue('confirmed', 'pending'), OnlineOrderQueue.awaitingPayment);
      expect(queue('pending', 'failed'), OnlineOrderQueue.awaitingPayment);
      expect(queue('shipped', 'paid'), OnlineOrderQueue.onTheWay);
      expect(queue('ready_for_pickup', 'paid'), OnlineOrderQueue.onTheWay);
      expect(queue('delivered', 'paid'), OnlineOrderQueue.closed);
      // Salió y su transferencia no llegó (20261231321000): no está cerrado.
      expect(queue('delivered', 'pending'), OnlineOrderQueue.awaitingPayment);
      expect(queue('shipped', 'pending'), OnlineOrderQueue.awaitingPayment);
      expect(queue('cancelled', 'pending'), OnlineOrderQueue.closed);
      expect(queue('confirmed', 'refunded'), OnlineOrderQueue.closed);
    });

    // 2026-12-23: WEB-26-00027 waited a day and a half for the shop while the
    // list said «Esperando transferencia» and «Por atender 0». A transfer order
    // is born `confirmed`, so its status never says whether somebody looked.
    test('a transfer order nobody confirmed is the shop\'s turn', () {
      OnlineOrder order(
              {String payment = 'pending', String status = 'confirmed'}) =>
          OnlineOrder.fromJson({
            'id': 'order-1',
            'tenant_id': 'tenant-1',
            'order_number': 'WEB-1',
            'customer_email': 'cliente@example.invalid',
            'customer_name': 'Cliente',
            'subtotal': 4202,
            'tax_amount': 798,
            'total': 5000,
            'status': status,
            'payment_status': payment,
            'payment_method': 'transfer',
            'created_at': '2026-12-22T20:53:00Z',
            'updated_at': '2026-12-22T20:53:00Z',
          });
      String step(OnlineOrder order, [OnlineOrderWait? wait]) =>
          OnlineOrderWorkflowPolicy.stepLabel(order, wait: wait);
      OnlineOrderQueue queue(OnlineOrderWait wait) =>
          OnlineOrderWorkflowPolicy.queueFor(
            status: 'confirmed',
            paymentStatus: 'pending',
            shopMustAct: wait.asksShop,
          );

      expect(step(order(), OnlineOrderWait.stock), 'Por confirmar');
      expect(queue(OnlineOrderWait.stock), OnlineOrderQueue.attend);
      expect(step(order(), OnlineOrderWait.receipt), 'Comprobante por revisar');
      expect(queue(OnlineOrderWait.receipt), OnlineOrderQueue.attend);
      expect(
          step(order(), OnlineOrderWait.transfer), 'Esperando transferencia');
      expect(queue(OnlineOrderWait.transfer), OnlineOrderQueue.awaitingPayment);
      // Sin la confirmación encendida, como siempre.
      expect(step(order()), 'Esperando transferencia');
      // Un pago manda sobre un aviso que llegó tarde.
      expect(step(order(payment: 'paid'), OnlineOrderWait.stock), 'Preparar');
      expect(
          step(order(status: 'cancelled'), OnlineOrderWait.stock), 'Cancelado');
      // Salió y su transferencia no llegó.
      expect(step(order(status: 'delivered')), 'Entregado, sin pagar');
      expect(step(order(status: 'shipped')), 'Despachado, sin pagar');
      expect(step(order(status: 'delivered', payment: 'paid')), 'Entregado');
      expect(step(order(status: 'shipped', payment: 'paid')), 'Despachado');

      expect(OnlineOrderWait.parse('web_stock'), OnlineOrderWait.stock);
      expect(OnlineOrderWait.parse('otra_cosa'), isNull);
    });

    // 2026-10-13: the page opens on what is still active, «Por atender» next.
    test('«Activos» is every order not closed, and it comes first', () {
      expect(OnlineOrderList.values.first, OnlineOrderList.active);
      expect(OnlineOrderList.values[1], OnlineOrderList.attend);
      expect(
        OnlineOrderQueue.values.where(OnlineOrderList.active.includes),
        [
          OnlineOrderQueue.attend,
          OnlineOrderQueue.awaitingPayment,
          OnlineOrderQueue.onTheWay,
        ],
      );
      expect(
          OnlineOrderQueue.values.every(OnlineOrderList.all.includes), isTrue);
      for (final queue in OnlineOrderQueue.values) {
        final lists = OnlineOrderList.values
            .where((list) =>
                list != OnlineOrderList.active &&
                list != OnlineOrderList.all &&
                list.includes(queue))
            .toList();
        expect(lists, hasLength(1), reason: '$queue is in one queue list');
        expect(lists.single.label, queue.label);
      }
    });

    group('progress steps', () {
      String read(List<OnlineOrderProgressStep> steps) => steps
          .map((step) => switch (step.state) {
                OnlineOrderProgressState.done => '✓${step.label}',
                OnlineOrderProgressState.current => '>${step.label}',
                OnlineOrderProgressState.upcoming => step.label,
              })
          .join(' ');

      test('a paid order waiting to be prepared stands on Preparar', () {
        expect(
          read(OnlineOrderWorkflowPolicy.progressSteps(
            status: 'confirmed',
            deliveryType: 'shipping',
            paymentStatus: 'paid',
          )),
          '✓Pagado >Preparar Despachar Entregado',
        );
      });

      test('an unpaid order stands on its payment', () {
        expect(
          read(OnlineOrderWorkflowPolicy.progressSteps(
            status: 'pending',
            deliveryType: 'pickup',
            paymentStatus: 'pending',
          )),
          '>Pago Preparar Por retirar Entregado',
        );
      });

      test('shipped and handed-over orders wait for the delivery', () {
        expect(
          read(OnlineOrderWorkflowPolicy.progressSteps(
            status: 'ready_for_pickup',
            deliveryType: 'pickup',
            paymentStatus: 'paid',
          )),
          '✓Pagado ✓Preparar ✓Por retirar >Entregado',
        );
        expect(
          read(OnlineOrderWorkflowPolicy.progressSteps(
            status: 'delivered',
            deliveryType: 'shipping',
            paymentStatus: 'paid',
          )),
          '✓Pagado ✓Preparar ✓Despachar ✓Entregado',
        );
      });

      test('what left the shop unpaid still stands on its payment', () {
        expect(
          read(OnlineOrderWorkflowPolicy.progressSteps(
            status: 'delivered',
            deliveryType: 'shipping',
            paymentStatus: 'pending',
          )),
          '>Pago ✓Preparar ✓Despachar ✓Entregado',
        );
      });

      test('a cancelled order has no steps', () {
        expect(
          OnlineOrderWorkflowPolicy.progressSteps(
            status: 'cancelled',
            deliveryType: 'shipping',
            paymentStatus: 'paid',
          ),
          isEmpty,
        );
      });
    });
  });
}
