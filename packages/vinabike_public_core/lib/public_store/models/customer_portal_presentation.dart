// Moved from lib/public_store/models/customer_portal_presentation.dart
// (2026-10-06): the Flutter portal and the HTML store's portal decide labels,
// steps and dates with these rules; the app re-exports them.
import '../../modules/bikeshop/models/bike_type.dart';
import 'contact_greeting.dart';
import 'online_order.dart';
import 'order_confirmation_policy.dart';

/// Tono de un estado en el portal de clientes. El color lo pone el estilo del
/// portal; aquí sólo se decide qué significa.
enum PortalTone { neutral, info, success, warning, danger }

/// En qué pestaña de «Pedidos» cae un pedido.
enum CustomerOrderGroup { inProgress, delivered, cancelled }

/// Cómo ve el cliente un pedido: una sola etiqueta, derivada de lo que pasó
/// con él, no del campo de pago solo.
///
/// La precedencia de pago es la de [OrderConfirmationPolicy] (la misma que
/// muestra `/pedido/:id`): una cancelación manda sobre un pago «pendiente»
/// que quedó viejo. Encima de eso, los estados de entrega (listo para
/// retirar, enviado, entregado) dicen dónde está el pedido una vez pagado.
class CustomerOrderPresentation {
  const CustomerOrderPresentation._({
    required this.label,
    required this.tone,
    required this.group,
    required this.needsCustomer,
    this.nextStep,
    this.awaitsTransfer = false,
  });

  factory CustomerOrderPresentation.of(OnlineOrder order) {
    final state = OrderConfirmationPolicy.resolve(order);
    final status = order.status.trim().toLowerCase();

    if (state == OrderConfirmationState.cancelled) {
      return const CustomerOrderPresentation._(
        label: 'Cancelado',
        tone: PortalTone.neutral,
        group: CustomerOrderGroup.cancelled,
        needsCustomer: false,
      );
    }
    if (status == 'delivered') {
      return const CustomerOrderPresentation._(
        label: 'Entregado',
        tone: PortalTone.success,
        group: CustomerOrderGroup.delivered,
        needsCustomer: false,
      );
    }
    if (status == 'ready_for_pickup') {
      return CustomerOrderPresentation._(
        label: 'Listo para retirar',
        tone: PortalTone.success,
        group: CustomerOrderGroup.inProgress,
        needsCustomer: true,
        nextStep:
            order.transferNotice?.subject ?? 'Pasa a buscarlo a la tienda',
      );
    }
    if (status == 'shipped') {
      return const CustomerOrderPresentation._(
        label: 'En camino',
        tone: PortalTone.info,
        group: CustomerOrderGroup.inProgress,
        needsCustomer: false,
      );
    }
    if (order.transferNotice case final notice?
        when state == OrderConfirmationState.transferPending ||
            state == OrderConfirmationState.orderReceived) {
      return CustomerOrderPresentation._(
        label: notice.stockConfirmed ? 'Esperando transferencia' : 'Recibido',
        tone: notice.stockConfirmed ? PortalTone.warning : PortalTone.info,
        group: CustomerOrderGroup.inProgress,
        needsCustomer: notice.stockConfirmed,
        awaitsTransfer: notice.stockConfirmed,
        nextStep: notice.subject,
      );
    }
    return switch (state) {
      OrderConfirmationState.failed => const CustomerOrderPresentation._(
          label: 'Pago rechazado',
          tone: PortalTone.danger,
          group: CustomerOrderGroup.inProgress,
          needsCustomer: true,
          nextStep: 'Puedes intentar pagar de nuevo',
        ),
      OrderConfirmationState.transferPending =>
        const CustomerOrderPresentation._(
          label: 'Esperando transferencia',
          tone: PortalTone.warning,
          group: CustomerOrderGroup.inProgress,
          needsCustomer: true,
          nextStep: 'Transfiere para que preparemos tu pedido',
          awaitsTransfer: true,
        ),
      OrderConfirmationState.pending => const CustomerOrderPresentation._(
          label: 'Pago en proceso',
          tone: PortalTone.warning,
          group: CustomerOrderGroup.inProgress,
          needsCustomer: false,
        ),
      OrderConfirmationState.paid => const CustomerOrderPresentation._(
          label: 'En preparación',
          tone: PortalTone.info,
          group: CustomerOrderGroup.inProgress,
          needsCustomer: false,
        ),
      _ => const CustomerOrderPresentation._(
          label: 'Recibido',
          tone: PortalTone.info,
          group: CustomerOrderGroup.inProgress,
          needsCustomer: false,
        ),
    };
  }

  final String label;
  final PortalTone tone;
  final CustomerOrderGroup group;

  /// El cliente tiene algo que hacer: pagar, reintentar o ir a retirar.
  final bool needsCustomer;

  /// Qué hacer, en una frase, cuando [needsCustomer].
  final String? nextStep;

  /// Espera una transferencia: sus datos están en la página del pedido.
  final bool awaitsTransfer;

  /// El titular y la frase de un pedido cuando va en grande en el resumen:
  /// lo que el cliente tiene que hacer, no el estado repetido.
  static ({String headline, String? message}) feature(
    OnlineOrder order, {
    required String formattedTotal,
  }) {
    final items = itemsSummary(order);
    if (order.transferNotice case final notice? when !order.isCancelled) {
      return (headline: notice.subject, message: items);
    }
    if (CustomerOrderPresentation.of(order).group ==
            CustomerOrderGroup.inProgress &&
        order.status.trim().toLowerCase() == 'ready_for_pickup') {
      return (
        headline: 'Retira tu pedido',
        message: '$items. Pasa a buscarlo a la tienda.',
      );
    }
    final presentation = CustomerOrderPresentation.of(order);
    if (presentation.group != CustomerOrderGroup.inProgress) {
      return (headline: items, message: null);
    }
    return switch (OrderConfirmationPolicy.resolve(order)) {
      OrderConfirmationState.transferPending => (
          headline: 'Transfiere $formattedTotal',
          message: '$items. Preparamos tu pedido apenas veamos el pago.',
        ),
      OrderConfirmationState.failed => (
          headline: 'Reintenta el pago',
          message: '$items. El pago no pasó; puedes intentarlo de nuevo.',
        ),
      _ => (headline: items, message: null),
    };
  }

  /// Cuántos productos lleva el pedido, contando las unidades.
  static int unitCount(OnlineOrder order) =>
      order.items.fold(0, (sum, item) => sum + item.quantity);

  /// «Aceite mineral Shimano» o «Aceite mineral Shimano y 2 más».
  static String itemsSummary(OnlineOrder order) {
    final names = order.items
        .map((item) => item.productName.trim())
        .where((name) => name.isNotEmpty)
        .toList(growable: false);
    if (names.isEmpty) return 'Sin detalle de productos';
    if (names.length == 1) return names.first;
    return '${names.first} y ${names.length - 1} más';
  }
}

/// Cómo ve el cliente un trabajo de taller.
///
/// Los nombres de `job_statuses` son del taller («REPUESTOS», «COMENZAR»,
/// «Desglosar»), no del cliente, y el cliente no puede leer esa tabla. Cada
/// código conocido tiene aquí su frase; un código nuevo que agregue el taller
/// se muestra como «En el taller», activo, hasta que se le dé una.
class CustomerWorkshopPresentation {
  const CustomerWorkshopPresentation._({
    required this.label,
    required this.tone,
    required this.isActive,
    required this.needsCustomer,
    this.nextStep,
  });

  factory CustomerWorkshopPresentation.of(Map<String, dynamic> job) {
    final code = (job['status'] ?? '').toString().trim().toUpperCase();
    switch (code) {
      case 'ENTREGADO':
        return const CustomerWorkshopPresentation._(
          label: 'Entregada',
          tone: PortalTone.success,
          isActive: false,
          needsCustomer: false,
        );
      case 'RETIRO_SIN_SERVICIO':
        return const CustomerWorkshopPresentation._(
          label: 'Retirada sin servicio',
          tone: PortalTone.neutral,
          isActive: false,
          needsCustomer: false,
        );
      case 'CANCELADO':
        return const CustomerWorkshopPresentation._(
          label: 'Cancelado',
          tone: PortalTone.neutral,
          isActive: false,
          needsCustomer: false,
        );
      case 'FINALIZADO':
      case 'PROBADO':
        return const CustomerWorkshopPresentation._(
          label: 'Lista para retirar',
          tone: PortalTone.success,
          isActive: true,
          needsCustomer: true,
          nextStep: 'Pasa a buscarla al taller',
        );
      case 'ESPERANDO_APROBACION':
        final approved = job['approved_by_customer'] == true;
        return CustomerWorkshopPresentation._(
          label: approved ? 'Presupuesto aprobado' : 'Espera tu aprobación',
          tone: approved ? PortalTone.info : PortalTone.warning,
          isActive: true,
          needsCustomer: !approved,
          nextStep: approved ? null : 'Revisa el presupuesto y apruébalo',
        );
      case 'PRESUPUESTO':
        return const CustomerWorkshopPresentation._(
          label: 'Preparando presupuesto',
          tone: PortalTone.info,
          isActive: true,
          needsCustomer: false,
        );
      case 'PENDIENTE':
        return const CustomerWorkshopPresentation._(
          label: 'Recibida en el taller',
          tone: PortalTone.info,
          isActive: true,
          needsCustomer: false,
        );
      case 'CONTACTAR':
        return const CustomerWorkshopPresentation._(
          label: 'Te vamos a contactar',
          tone: PortalTone.info,
          isActive: true,
          needsCustomer: false,
        );
      case 'DIAGNOSTICO':
        return const CustomerWorkshopPresentation._(
          label: 'En diagnóstico',
          tone: PortalTone.info,
          isActive: true,
          needsCustomer: false,
        );
      case 'ESPERANDO_REPUESTOS':
        return const CustomerWorkshopPresentation._(
          label: 'Esperando repuestos',
          tone: PortalTone.warning,
          isActive: true,
          needsCustomer: false,
        );
      case 'EN_PAUSA':
        return const CustomerWorkshopPresentation._(
          label: 'En pausa',
          tone: PortalTone.warning,
          isActive: true,
          needsCustomer: false,
        );
      case 'GARANTA':
      case 'GARANTIA':
        return const CustomerWorkshopPresentation._(
          label: 'En garantía',
          tone: PortalTone.info,
          isActive: true,
          needsCustomer: false,
        );
      case 'COMENZAR':
      case 'EN_CURSO':
      case 'DESGLOSAR':
        return const CustomerWorkshopPresentation._(
          label: 'En reparación',
          tone: PortalTone.info,
          isActive: true,
          needsCustomer: false,
        );
      default:
        return const CustomerWorkshopPresentation._(
          label: 'En el taller',
          tone: PortalTone.info,
          isActive: true,
          needsCustomer: false,
        );
    }
  }

  final String label;
  final PortalTone tone;

  /// La bici sigue en el taller (o lista para retirar).
  final bool isActive;

  /// El cliente tiene algo que hacer: aprobar un presupuesto o ir a retirar.
  final bool needsCustomer;

  /// Qué hacer, en una frase, cuando [needsCustomer].
  final String? nextStep;

  /// «Specialized Rockhopper», o «Bicicleta» si el taller no anotó marca ni
  /// modelo.
  static String bikeTitle(Map<String, dynamic> data) {
    final brand =
        (data['bike_brand'] ?? data['brand_name'] ?? data['brand'] ?? '')
            .toString()
            .trim();
    final model =
        (data['bike_model'] ?? data['model_name'] ?? data['model'] ?? '')
            .toString()
            .trim();
    final title = '$brand $model'.trim();
    return title.isEmpty ? 'Bicicleta' : title;
  }

  /// Qué se le hace a la bici, con los nombres de los papeles («Mantención de
  /// freno», «Cámara 29, válvula auto»), o nada si el taller todavía no se lo
  /// dice (`work` de `list_my_workshop_jobs_v1`). Hasta el 2026-12-17 era lo
  /// que el taller anotaba del pedido, escrito para el mecánico.
  static List<String> work(Map<String, dynamic> job) => [
        for (final name in job['work'] as List? ?? const [])
          if ('$name'.trim() case final name when name.isNotEmpty) name,
      ];

  /// [work] en una línea: «Mantención de freno · Puños · Cadena de 6 a 8
  /// velocidades · 4 más». Con [most] en nulo, todo.
  static String workSummary(Map<String, dynamic> job, {int? most = 3}) {
    final names = work(job);
    final shown = most == null || names.length <= most + 1
        ? names
        : names.sublist(0, most);
    return [
      ...shown,
      // Sin corte: «3 más» no se parte al final de una línea.
      if (shown.length < names.length)
        '${names.length - shown.length}\u00a0más',
    ].join(' · ');
  }

  /// El total del trabajo, o `null` si todavía no tiene precio.
  static double? total(Map<String, dynamic> job) {
    for (final key in const ['total_cost', 'final_cost', 'estimated_cost']) {
      final value = job[key];
      final amount =
          value is num ? value.toDouble() : double.tryParse('${value ?? ''}');
      if (amount != null && amount > 0) return amount;
    }
    return null;
  }

  /// Cuándo entró la bici: `arrival_date` está en todos los trabajos;
  /// `completed_at` y `delivered_at` no son confiables.
  static DateTime? receivedAt(Map<String, dynamic> job) =>
      portalParseDate(job['arrival_date']) ??
      portalParseDate(job['created_at']);
}

/// Cómo se llama, en la ficha de un trabajo, lo que se le hace a la bici
/// ([CustomerWorkshopPresentation.work]): vale antes, durante y después.
const customerWorkshopWorkLabel = 'Trabajo y repuestos';

/// Los pasos que el cliente ve de un trabajo de taller, en orden.
const customerWorkshopSteps = [
  'Recibida',
  'Diagnóstico',
  'Presupuesto',
  'Reparación',
  'Lista',
];

/// En qué paso de [customerWorkshopSteps] va un trabajo: 0 al recibirla, 4
/// cuando está lista y [customerWorkshopSteps.length] cuando ya se entregó.
/// `null` cuando no recorrió los pasos (cancelado, retirada sin servicio) o
/// el taller usó un código que el portal todavía no conoce: mejor no mostrar
/// avance que mostrar uno falso.
int? customerWorkshopStep(Map<String, dynamic> job) {
  final code = (job['status'] ?? '').toString().trim().toUpperCase();
  return switch (code) {
    'PENDIENTE' => 0,
    'DIAGNOSTICO' || 'CONTACTAR' => 1,
    'PRESUPUESTO' || 'ESPERANDO_APROBACION' => 2,
    'COMENZAR' ||
    'EN_CURSO' ||
    'DESGLOSAR' ||
    'ESPERANDO_REPUESTOS' ||
    'EN_PAUSA' ||
    'GARANTA' ||
    'GARANTIA' =>
      3,
    'FINALIZADO' || 'PROBADO' => 4,
    'ENTREGADO' => customerWorkshopSteps.length,
    _ => null,
  };
}

/// El dibujo con que el portal muestra una bici: el taller no les saca foto
/// (0 de 472 el 2026-09-26), así que cada tipo tiene su silueta.
enum CustomerBikeSilhouette { hardtail, fullSuspension, road, city }

/// Sin tipo, o «Otra», se dibuja rígida: es lo que más llega al taller.
CustomerBikeSilhouette customerBikeSilhouette(Object? bikeType) {
  final type = BikeType.fromDbValue((bikeType ?? '').toString().trim());
  return switch (type) {
    BikeType.mountain => CustomerBikeSilhouette.fullSuspension,
    BikeType.road || BikeType.gravel => CustomerBikeSilhouette.road,
    BikeType.hybrid ||
    BikeType.folding ||
    BikeType.cruiser ||
    BikeType.paseo =>
      CustomerBikeSilhouette.city,
    _ => CustomerBikeSilhouette.hardtail,
  };
}

/// La etiqueta del tipo de bici, o `null` si el taller no la anotó.
String? customerBikeTypeLabel(Object? bikeType) {
  final type = BikeType.fromDbValue((bikeType ?? '').toString().trim());
  if (type == null || type == BikeType.other) return null;
  return type.displayName;
}

/// Lo primero que el cliente tiene que hacer, para el aviso de arriba del
/// portal: un trabajo que espera su aprobación o está listo, o un pedido que
/// espera su pago o su retiro. Los trabajos van antes: la bici ocupa espacio
/// en el taller.
class CustomerPendingAction {
  const CustomerPendingAction._({
    required this.status,
    required this.subject,
    required this.actionLabel,
    this.job,
    this.order,
  });

  static CustomerPendingAction? first({
    required List<OnlineOrder> orders,
    required List<Map<String, dynamic>> jobs,
  }) {
    for (final job in jobs) {
      final presentation = CustomerWorkshopPresentation.of(job);
      if (!presentation.needsCustomer) continue;
      return CustomerPendingAction._(
        status: presentation.label,
        subject: CustomerWorkshopPresentation.bikeTitle(job),
        actionLabel: 'Ver ficha',
        job: job,
      );
    }
    for (final order in orders) {
      final presentation = CustomerOrderPresentation.of(order);
      if (!presentation.needsCustomer) continue;
      return CustomerPendingAction._(
        status: presentation.label,
        subject: 'Pedido ${order.orderNumber}',
        actionLabel: 'Ver pedido',
        order: order,
      );
    }
    return null;
  }

  /// «Espera tu aprobación».
  final String status;

  /// «Trek Marlin 7» o «Pedido WEB-26-00004».
  final String subject;
  final String actionLabel;
  final Map<String, dynamic>? job;
  final OnlineOrder? order;
}

/// Detalle de una bici en palabras del cliente: tipo, color y aro.
///
/// El tipo usa las mismas palabras que el ERP ([BikeType.displayName]). Que
/// el formulario del ERP parta en `mountain_hardtail` es intencional: la
/// mayoría de las bicis que llegan al taller son MTB rígidas (el dueño,
/// 2026-09-25). «Otra» no dice nada y no se muestra.
String customerBikeDetails(Map<String, dynamic> bike) {
  final color = (bike['color'] ?? bike['bike_color'] ?? '').toString().trim();
  final type = BikeType.fromDbValue(
    (bike['bike_type'] ?? '').toString().trim(),
  );
  return [
    if (type != null && type != BikeType.other) type.displayName,
    if (color.isNotEmpty) color[0].toUpperCase() + color.substring(1),
    if (customerWheelSize(bike['wheel_size']) case final wheel?) 'aro $wheel',
    if (bike['year'] case final num year) '${year.toInt()}',
  ].join(' · ');
}

/// «3 servicios · último 12 sep 2026». `service_count` y
/// `last_service_date` los arma `CustomerAccountService.loadBikes` con la
/// fecha de ingreso del último trabajo.
String customerBikeServiceSummary(Map<String, dynamic> bike) {
  final count = (bike['service_count'] as num?)?.toInt() ?? 0;
  final last = portalParseDate(bike['last_service_date']);
  final services = switch (count) {
    0 => 'Sin servicios todavía',
    1 => '1 servicio',
    _ => '$count servicios',
  };
  return last == null ? services : '$services · último ${portalDate(last)}';
}

/// La foto de la bici, si el taller le sacó una.
String? customerBikeImage(Map<String, dynamic> bike) {
  final single = (bike['image_url'] ?? '').toString().trim();
  if (single.isNotEmpty) return single;
  for (final url in (bike['image_urls'] as List? ?? const [])) {
    final value = (url ?? '').toString().trim();
    if (value.isNotEmpty) return value;
  }
  return null;
}

/// «29», «27.5», «700c». El taller lo escribe de mil maneras: `29"`, `29''`,
/// `29`, `700`.
String? customerWheelSize(Object? raw) {
  var value = (raw ?? '').toString().trim().replaceAll(RegExp("[\"'”″]"), '');
  value = value.replaceAll(',', '.').trim();
  if (value.isEmpty) return null;
  if (value == '700') return '700c';
  return value;
}

/// Cómo ve el cliente una conversación con la tienda.
class CustomerConversationPresentation {
  const CustomerConversationPresentation._({
    required this.title,
    required this.preview,
    required this.lastActivity,
    this.statusLabel,
    this.tone = PortalTone.neutral,
  });

  factory CustomerConversationPresentation.of(
    Map<String, dynamic> conversation, {
    String? currentUserId,
  }) {
    final rawTitle = (conversation['title'] ?? '').toString().trim();
    final title = rawTitle
        .replaceFirst(RegExp(r'^chat:\s*', caseSensitive: false), '')
        .trim();

    final messages = [
      for (final message in (conversation['messages'] as List? ?? const []))
        if (message is Map) Map<String, dynamic>.from(message),
    ]..sort((a, b) => (portalParseDate(a['created_at']) ?? DateTime(0))
        .compareTo(portalParseDate(b['created_at']) ?? DateTime(0)));
    final last = messages.isEmpty ? null : messages.last;
    final content = (last?['content'] ?? '')
        .toString()
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final mine = currentUserId != null && last?['sender_id'] == currentUserId;

    final (label, tone) =
        switch ((conversation['status'] ?? '').toString().toLowerCase()) {
      'pending' => ('Esperando al equipo', PortalTone.warning),
      'rejected' => ('Cerrada', PortalTone.neutral),
      'resolved' || 'closed' || 'archived' => ('Archivada', PortalTone.neutral),
      _ => (null, PortalTone.neutral),
    };

    return CustomerConversationPresentation._(
      title: title.isEmpty ? 'Consulta' : title,
      preview: content.isEmpty
          ? null
          : mine
              ? 'Tú: $content'
              : content,
      lastActivity: portalParseDate(conversation['last_message_at']) ??
          portalParseDate(last?['created_at']) ??
          portalParseDate(conversation['created_at']),
      statusLabel: label,
      tone: tone,
    );
  }

  /// «Factura #FV-00573», «Trabajo #PG-00305» o «Consulta».
  final String title;

  /// El último mensaje, con «Tú:» si lo escribió el cliente.
  final String? preview;
  final DateTime? lastActivity;

  /// Sólo cuando no está abierta: una conversación activa es lo normal.
  final String? statusLabel;
  final PortalTone tone;
}

/// El nombre con que el portal saluda, o `null` si la cuenta no tiene uno
/// real. «Usuario» y «Cliente» son relleno que quedó guardado en algunas
/// cuentas, y la parte local del correo no es un nombre: en esos casos el
/// portal pide el nombre en vez de saludar a «Usuario».
///
/// Es el saludo que eligió el cliente («Cómo te saludamos», 20261121200000):
/// el primer nombre si nadie eligió.
String? customerFirstName(Map<String, dynamic>? profile) {
  final name = (profile?['name'] ?? '').toString().trim();
  if (name.isEmpty) return null;
  final lower = name.toLowerCase();
  if (lower == 'usuario' || lower == 'cliente') return null;
  final email = (profile?['email'] ?? '').toString().trim().toLowerCase();
  final at = email.indexOf('@');
  if (at > 0 && lower == email.substring(0, at)) return null;
  final greeting = contactGreetingName(
    fullName: name,
    style: ContactGreetingStyle.fromWire(profile?['greeting_style']),
    customName: profile?['greeting_custom_name']?.toString(),
  );
  return greeting.isEmpty ? null : greeting;
}

const _shortMonths = [
  'ene',
  'feb',
  'mar',
  'abr',
  'may',
  'jun',
  'jul',
  'ago',
  'sep',
  'oct',
  'nov',
  'dic',
];

const _longMonths = [
  'enero',
  'febrero',
  'marzo',
  'abril',
  'mayo',
  'junio',
  'julio',
  'agosto',
  'septiembre',
  'octubre',
  'noviembre',
  'diciembre',
];

/// Cómo una fecha pasa a la hora del cliente. En el navegador es la del
/// dispositivo; el servidor HTML, que corre en UTC, la cambia por la de la
/// tienda al arrancar.
DateTime Function(DateTime date) portalLocalTime = _deviceLocalTime;

DateTime _deviceLocalTime(DateTime date) => date.toLocal();

/// «19 jul 2026», en la hora local del cliente. Sin depender de que el
/// formato de fechas en español esté cargado en la tienda.
String portalDate(DateTime date) {
  final local = portalLocalTime(date);
  return '${local.day} ${_shortMonths[local.month - 1]} ${local.year}';
}

/// «hoy», «ayer» o «19 jul 2026»: para la última actividad de un chat.
String portalRelativeDay(DateTime date, {DateTime? now}) {
  final local = portalLocalTime(date);
  final today = portalLocalTime(now ?? DateTime.now().toUtc());
  final day = DateTime(local.year, local.month, local.day);
  final diff = DateTime(today.year, today.month, today.day).difference(day);
  if (diff.inDays == 0) return 'hoy';
  if (diff.inDays == 1) return 'ayer';
  return portalDate(local);
}

/// «septiembre de 2025».
String portalMonthYear(DateTime date) {
  final local = portalLocalTime(date);
  return '${_longMonths[local.month - 1]} de ${local.year}';
}

/// Lee una fecha de una fila de Supabase (`String` ISO o `DateTime`).
DateTime? portalParseDate(Object? value) {
  if (value is DateTime) return value;
  if (value == null) return null;
  return DateTime.tryParse(value.toString());
}
