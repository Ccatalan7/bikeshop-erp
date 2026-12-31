import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/shared/utils/notification_deep_link.dart';

void main() {
  test('la marca de un aviso se saca sin tocar lo demás de la dirección', () {
    expect(withoutNoticeMark('https://erp.example/chat?conversation=7&aviso=1'),
        'https://erp.example/chat?conversation=7');
    expect(withoutNoticeMark('/mail?messageId=a%40b&aviso=1&x=1+2#fin'),
        '/mail?messageId=a%40b&x=1+2#fin');
    expect(withoutNoticeMark('https://erp.example/?aviso=1'),
        'https://erp.example/');
    for (final plain in [
      '/chat',
      '/chat?conversation=7',
      '/chat?aviso=10',
      '/chat?otroaviso=1',
    ]) {
      expect(withoutNoticeMark(plain), isNull, reason: plain);
    }
  });

  group('notification deep links', () {
    test('opens the exact workshop job', () {
      expect(
        resolveErpNotificationRoute({
          'type': 'mechanic_job_created',
          'entity_type': 'mechanic_job',
          'entity_id': 'job/42',
          'route': '/taller/pegas',
        }),
        '/taller/pegas/job%2F42',
      );
    });

    test('archived workshop activity opens the surviving jobs module', () {
      expect(
        resolveErpNotificationRoute({
          'type': 'mechanic_job_archived',
          'entity_type': 'mechanic_job',
          'entity_id': 'archived-job-42',
          'route': '/taller/pegas',
        }),
        '/taller/pegas',
      );
    });

    test('every quote notice opens the quote in its inbox', () {
      expect(
        resolveErpNotificationRoute({
          'type': 'customer_quote_requested',
          'entity_type': 'customer_quote',
          'entity_id': 'q-1',
          'route': '/sales/quotes/q-1',
          'data': {'quote_id': 'q-1'},
        }),
        '/sales/quotes?quote=q-1',
      );
      // Accepted, rejected and changes point at the offer; the quote id
      // travels in data.
      expect(
        resolveErpNotificationRoute({
          'type': 'customer_quote_accepted',
          'entity_type': 'customer_quote_offer',
          'entity_id': 'offer-2',
          'route': '/sales/quotes/q-1',
          'data': {'quote_id': 'q-1'},
        }),
        '/sales/quotes?quote=q-1',
      );
    });

    test('un traspaso abre «Hoy», y sólo su ruta lo hace', () {
      expect(
        resolveErpNotificationRoute({
          'type': 'today_handoff',
          'entity_type': 'agent_today_handoff',
          'entity_id': 'handoff-1',
          'route': todayRoute,
          'data': {'day': '2026-12-29', 'things': 5},
        }),
        todayRoute,
      );
      expect(isTodayRoute(todayRoute), isTrue);
      expect(isTodayRoute('/dashboard'), isFalse);
      expect(isTodayRoute('/dashboard?abrir=otra'), isFalse);
      expect(isTodayRoute('/chat?abrir=hoy'), isFalse);
      // Un toque repetido no le agrega nada: no es una página.
      expect(withNotificationOpenRequest(todayRoute), todayRoute);
    });

    test('opens the exact sales payment', () {
      expect(
        resolveErpNotificationRoute({
          'type': 'sales_payment_received',
          'entity_type': 'sales_payment',
          'entity_id': 'payment-42',
          'route': '/sales/payments',
        }),
        '/sales/payments?paymentId=payment-42',
      );
    });

    test('opens the surviving invoice for a voided sales payment', () {
      expect(
        resolveErpNotificationRoute({
          'type': 'sales_payment_voided',
          'entity_type': 'sales_payment',
          'entity_id': 'deleted-payment-42',
          'route': '/sales/invoices/invoice-42',
          'data': {'invoice_id': 'invoice/42'},
        }),
        '/sales/invoices/invoice%2F42',
      );
      expect(
        withNotificationOpenRequest(
          '/sales/invoices/invoice-42',
          requestId: 'request-voided',
        ),
        '/sales/invoices/invoice-42?openRequest=request-voided',
      );
    });

    test('opens the exact expense', () {
      expect(
        resolveErpNotificationRoute({
          'type': 'expense_recorded',
          'entity_type': 'expense',
          'entity_id': 'expense/42',
          'route': '/accounting/expenses',
        }),
        '/accounting/expenses/expense%2F42',
      );
    });

    test('expense lifecycle routes only target records that still exist', () {
      expect(
        resolveErpNotificationRoute({
          'type': 'expense_voided',
          'entity_type': 'expense',
          'entity_id': 'expense/voided',
        }),
        '/accounting/expenses/expense%2Fvoided',
      );
      expect(
        resolveErpNotificationRoute({
          'type': 'expense_deleted',
          'entity_type': 'expense',
          'entity_id': 'expense/deleted',
          'route': '/accounting/expenses',
        }),
        '/accounting/expenses',
      );
    });

    test('opens the exact online order and catalog product', () {
      expect(
        resolveErpNotificationRoute({
          'type': 'online_order_created',
          'data': {'order_id': 'order-42'},
        }),
        '/website/orders?order=order-42',
      );
      expect(
        resolveErpNotificationRoute({
          'type': 'online_order_cancelled',
          'data': {'order_id': 'cancelled-order-42'},
        }),
        '/website/orders?order=cancelled-order-42',
      );
      expect(
        resolveErpNotificationRoute({
          'type': 'whatsapp_catalog_approved',
          'data': {'product_id': 'product-42'},
        }),
        '/inventory/products/product-42/edit',
      );
    });

    test('preserves exact mail, chat, and stored-file identity', () {
      expect(
        resolveErpNotificationRoute({
          'type': 'mail',
          'data': {
            'provider_id': 'zoho ventas',
            'message_id': 'message/42',
          },
        }),
        '/mail?providerId=zoho+ventas&messageId=message%2F42',
      );
      expect(
        resolveErpNotificationRoute({
          'entity_type': 'conversation',
          'entity_id': 'conversation-42',
        }),
        '/chat?conversation=conversation-42',
      );
      expect(
        resolveErpNotificationRoute({
          'entity_type': 'app_file',
          'entity_id': 'file-42',
        }),
        '/storage?file=file-42',
      );
    });

    test('keeps trusted-provider and generic stored routes as fallbacks', () {
      expect(
        resolveErpNotificationRoute({
          'type': 'meta_instagram_comment',
          'route': 'https://www.instagram.com/p/example/',
        }),
        'https://www.instagram.com/p/example/',
      );
      expect(
        resolveErpNotificationRoute({
          'type': 'other',
          'route': '/dashboard',
        }),
        '/dashboard',
      );
    });

    test('makes repeated concrete destinations independently actionable', () {
      expect(
        withNotificationOpenRequest(
          '/mail?providerId=gmail&messageId=message-42',
          requestId: 'request-a',
        ),
        '/mail?providerId=gmail&messageId=message-42&openRequest=request-a',
      );
      expect(
        withNotificationOpenRequest(
          '/sales/payments?paymentId=payment-42',
          requestId: 'request-b',
        ),
        '/sales/payments?paymentId=payment-42&openRequest=request-b',
      );
      expect(
        withNotificationOpenRequest(
          '/taller/pegas/job-42',
          requestId: 'request-c',
        ),
        '/taller/pegas/job-42?openRequest=request-c',
      );
      expect(
        withNotificationOpenRequest(
          '/accounting/expenses/expense-42',
          requestId: 'request-d',
        ),
        '/accounting/expenses/expense-42?openRequest=request-d',
      );
      expect(
        withNotificationOpenRequest(
          '/sales/payments',
          requestId: 'ignored',
        ),
        '/sales/payments',
      );
    });

    test('a smart_task notification opens the tray, not a router route', () {
      final route = resolveErpNotificationRoute({
        'type': 'smart_task_assigned',
        'entity_type': 'smart_task',
        'entity_id': 'aaaa1111-0000-4000-8000-000000000001',
        'data': {'task_id': 'aaaa1111-0000-4000-8000-000000000001'},
      });
      expect(route, startsWith(taskToolRoutePrefix));
      expect(
        taskIdFromToolRoute(route),
        'aaaa1111-0000-4000-8000-000000000001',
      );
      // La pseudo-ruta no es un destino de GoRouter y no recibe openRequest.
      expect(withNotificationOpenRequest(route), route);
      expect(taskIdFromToolRoute('/taller/pegas'), isNull);
    });

    test('el aviso de una nota de servicio abre la tarea, no la nota', () {
      final route = resolveErpNotificationRoute({
        'type': 'smart_task_service_note',
        'entity_type': 'smart_task_service_note',
        'entity_id': 'bbbb2222-0000-4000-8000-000000000002',
        'data': {'task_id': 'aaaa1111-0000-4000-8000-000000000001'},
      });
      expect(
        taskIdFromToolRoute(route),
        'aaaa1111-0000-4000-8000-000000000001',
      );
    });
  });
}
