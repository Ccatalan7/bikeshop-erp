String buildMailMessageRoute({
  required String providerId,
  required String messageId,
}) {
  return Uri(
    path: '/mail',
    queryParameters: {
      'providerId': providerId,
      'messageId': messageId,
    },
  ).toString();
}

String buildStoredFileRoute(String fileId) {
  return Uri(
    path: '/storage',
    queryParameters: {'file': fileId},
  ).toString();
}

/// Adds a one-use navigation identity to concrete notification destinations.
///
/// A user may close a modal/preview or select another row while the URL still
/// points at the prior notification target. GoRouter treats navigation to that
/// identical URI as a no-op, so concrete destinations receive a fresh request
/// identity on every click. Aggregate module routes remain stable.
String withNotificationOpenRequest(
  String route, {
  String? requestId,
}) {
  final uri = Uri.tryParse(route);
  if (uri == null || uri.hasScheme || !_hasConcreteNotificationTarget(uri)) {
    return route;
  }

  return uri.replace(
    queryParameters: {
      ...uri.queryParameters,
      'openRequest':
          requestId ?? DateTime.now().microsecondsSinceEpoch.toString(),
    },
  ).toString();
}

/// Pseudo-ruta de una notificación cuyo destino es una herramienta del rail,
/// no una ruta de GoRouter. El panel de notificaciones la intercepta y abre
/// la bandeja de Tareas directamente en esa tarea.
const String taskToolRoutePrefix = 'tool:tasks';

String buildTaskToolRoute(String taskId) =>
    '$taskToolRoutePrefix?taskId=${Uri.encodeComponent(taskId)}';

String? taskIdFromToolRoute(String route) {
  if (!route.startsWith(taskToolRoutePrefix)) return null;
  return Uri.tryParse(route)?.queryParameters['taskId'];
}

const dayCloseRoute = '/accounting/cash/day-close';

/// The push, the foreground alert and the bell open this dated detail over
/// the active workspace. Returning must restore the page beneath it.
bool isDayCloseRoute(String route) =>
    route == dayCloseRoute || route.startsWith('$dayCloseRoute?');

/// «Hoy», que no es una página: vive en la barra derecha y la abre
/// `RightToolbarService.openLink`. Una versión anterior que reciba este enlace
/// abre Inicio.
const todayRoute = '/dashboard?abrir=hoy';

bool isTodayRoute(String route) {
  final uri = Uri.tryParse(route);
  return uri != null &&
      uri.path == '/dashboard' &&
      uri.queryParameters['abrir'] == 'hoy';
}

/// A bike intake that somebody passed to this phone («Seguir en el celular»).
const phoneHandoffRoutePrefix = '/taller/bicicletas/celular/';

/// The code a computer shows to link a phone (Configuración › Celulares).
const phoneLinkRoutePrefix = '/settings/phones/';

/// Entrar en el computador del taller, confirmándolo en este teléfono
/// (`PhoneSignInPage`). La abren el aviso y el código que muestra el computador.
const shopSignInRoutePrefix = '/settings/entrar/';

/// La transferencia de un cliente por confirmar (`IncomingTransferPage`).
const incomingTransferRoutePrefix = '/sales/transferencias/';

/// Los avisos en este teléfono, paso a paso (`NoticesHerePage`). El aviso de
/// prueba la abre con `?llego=1`: haberlo tocado es la prueba de que suena.
const noticesHerePath = '/settings/avisos';

/// La misma página para mandársela a alguien del equipo: se abre en el navegador
/// de su teléfono, que es donde se activan.
const noticesHereLink = 'https://project-vinabike.web.app$noticesHerePath';

/// La lleva la dirección de un aviso que muestra el navegador
/// (`notice_devices.ts`): quien la abre tocó uno, y eso es lo único que prueba
/// que ahí suena.
const _noticeMark = 'aviso=1';

/// [address] sin esa marca, o `null` si no la trae.
String? withoutNoticeMark(String address) {
  final start = address.indexOf('?');
  if (start < 0) return null;
  final end = address.indexOf('#', start);
  final query = address.substring(start + 1, end < 0 ? null : end);
  final rest = query.split('&').where((one) => one != _noticeMark).join('&');
  if (rest == query) return null;
  return [
    address.substring(0, start),
    if (rest.isNotEmpty) '?$rest',
    if (end >= 0) address.substring(end),
  ].join();
}

/// What opens over the page the person had, and returns to it when it ends.
bool opensOverCurrentPage(String route) =>
    isDayCloseRoute(route) ||
    route == noticesHerePath ||
    route.startsWith('$noticesHerePath?') ||
    route.startsWith(phoneHandoffRoutePrefix) ||
    route.startsWith(phoneLinkRoutePrefix) ||
    route.startsWith(shopSignInRoutePrefix) ||
    route.startsWith(incomingTransferRoutePrefix);

String resolveErpNotificationRoute(Map<String, dynamic> row) {
  final type = _text(row['type']);
  final entityType = _text(row['entity_type']);
  final data = row['data'] is Map
      ? Map<String, dynamic>.from(row['data'] as Map)
      : const <String, dynamic>{};
  final storedRoute = _text(row['route']);

  if (type == 'day_closed') {
    final day = _text(data['day']);
    if (day.isNotEmpty) {
      return Uri(path: dayCloseRoute, queryParameters: {'day': day}).toString();
    }
    return isDayCloseRoute(storedRoute) ? storedRoute : dayCloseRoute;
  }

  if (entityType == 'smart_task') {
    final taskId = _firstText([row['entity_id'], data['task_id']]);
    if (taskId != null) return buildTaskToolRoute(taskId);
  }
  // Cada nota de servicio tiene su propio aviso (su entidad es la nota), y
  // abre la tarea donde se escribió.
  if (entityType == 'smart_task_service_note') {
    final taskId = _firstText([data['task_id']]);
    if (taskId != null) return buildTaskToolRoute(taskId);
  }

  // Meta interaction URLs go through the dedicated trusted-host validator at
  // navigation time. Keep their exact stored destination intact here.
  if (type.startsWith('meta_') && storedRoute.isNotEmpty) {
    return storedRoute;
  }

  // The payment row no longer exists after an audited reversal. Its durable
  // activity therefore opens the surviving invoice instead of constructing a
  // dead exact-payment destination from `entity_id`.
  if (type == 'sales_payment_voided') {
    final invoiceId = _firstText([data['invoice_id']]);
    if (invoiceId != null) {
      return '/sales/invoices/${Uri.encodeComponent(invoiceId)}';
    }
    return storedRoute.isEmpty ? '/sales/invoices' : storedRoute;
  }

  // Archived jobs and physically deleted expenses no longer have a live
  // exact-detail destination. Their durable activity opens the canonical
  // module projection instead of manufacturing a dead entity route.
  if (type == 'mechanic_job_archived') {
    return storedRoute.isEmpty ? '/taller/pegas' : storedRoute;
  }
  if (type == 'expense_deleted') {
    return storedRoute.isEmpty ? '/accounting/expenses' : storedRoute;
  }

  final entityId = _firstText([
    row['entity_id'],
    switch (type) {
      'mechanic_job_created' || 'mechanic_job_archived' => data['job_id'],
      'sales_payment_received' => data['payment_id'],
      'expense_recorded' ||
      'expense_voided' ||
      'expense_deleted' =>
        data['expense_id'],
      'online_order_created' || 'online_order_cancelled' => data['order_id'],
      'whatsapp_catalog_approved' => data['product_id'],
      _ => null,
    },
  ]);

  if ((type == 'mechanic_job_created' || entityType == 'mechanic_job') &&
      entityId != null) {
    return '/taller/pegas/${Uri.encodeComponent(entityId)}';
  }

  if ((type == 'sales_payment_received' || entityType == 'sales_payment') &&
      entityId != null) {
    return Uri(
      path: '/sales/payments',
      queryParameters: {'paymentId': entityId},
    ).toString();
  }

  if ((type == 'expense_recorded' ||
          type == 'expense_voided' ||
          entityType == 'expense') &&
      entityId != null) {
    return '/accounting/expenses/${Uri.encodeComponent(entityId)}';
  }

  if ((type == 'online_order_created' ||
          type == 'online_order_cancelled' ||
          entityType == 'online_order') &&
      entityId != null) {
    return Uri(
      path: '/website/orders',
      queryParameters: {'order': entityId},
    ).toString();
  }

  // Cada aviso de una cotización (pedida, aceptada, con cambios, rechazada)
  // abre la cotización en su bandeja.
  if (type.startsWith('customer_quote_') ||
      entityType == 'customer_quote' ||
      entityType == 'customer_quote_offer') {
    final quoteId = _firstText([
      data['quote_id'],
      entityType == 'customer_quote' ? row['entity_id'] : null,
    ]);
    if (quoteId != null) {
      return Uri(
        path: '/sales/quotes',
        queryParameters: {'quote': quoteId},
      ).toString();
    }
  }

  if ((type == 'whatsapp_catalog_approved' || entityType == 'product') &&
      entityId != null) {
    return '/inventory/products/${Uri.encodeComponent(entityId)}/edit';
  }

  final providerId = _firstText([
    data['provider_id'],
    data['provider'],
  ]);
  final messageId = _firstText([
    data['message_id'],
    entityType == 'mail_message' ? entityId : null,
  ]);
  if (providerId != null && messageId != null) {
    return buildMailMessageRoute(
      providerId: providerId,
      messageId: messageId,
    );
  }

  final conversationId = _firstText([
    data['conversation_id'],
    entityType == 'conversation' ? entityId : null,
  ]);
  if (conversationId != null) {
    return Uri(
      path: '/chat',
      queryParameters: {'conversation': conversationId},
    ).toString();
  }

  final fileId = _firstText([
    data['file_id'],
    entityType == 'app_file' ? entityId : null,
  ]);
  if (fileId != null) return buildStoredFileRoute(fileId);

  return storedRoute.isEmpty ? '/' : storedRoute;
}

bool _hasConcreteNotificationTarget(Uri uri) {
  const identityKeys = {
    'attendanceId',
    'conversation',
    'file',
    'messageId',
    'order',
    'paymentId',
    'quote',
  };
  if (uri.queryParameters.keys.any(identityKeys.contains)) return true;
  if (RegExp(r'^/taller/pegas/[^/]+$').hasMatch(uri.path)) return true;
  if (RegExp(r'^/sales/invoices/[^/]+$').hasMatch(uri.path)) return true;
  if (RegExp(r'^/accounting/expenses/[^/]+$').hasMatch(uri.path)) return true;
  return RegExp(r'^/inventory/products/[^/]+/edit$').hasMatch(uri.path);
}

String _text(Object? value) => value?.toString().trim() ?? '';

String? _firstText(Iterable<Object?> values) {
  for (final value in values) {
    final text = _text(value);
    if (text.isNotEmpty) return text;
  }
  return null;
}
