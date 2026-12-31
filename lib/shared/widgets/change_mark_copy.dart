import '../models/record_change.dart';
import '../utils/chilean_utils.dart';
import '../utils/shop_time.dart';

/// Las palabras de quién hizo cada cambio. La base manda códigos, cifras y
/// nombres; aquí se dicen. Son etiquetas, no frases.
///
/// Un valor que sólo conoce su pantalla (los ajustes de Claude, por ejemplo)
/// lo dice ella con [ChangeValueLabel].
typedef ChangeValueLabel = String? Function(String aspect, String value);

const _weekdays = ['lun', 'mar', 'mié', 'jue', 'vie', 'sáb', 'dom'];
const _months = [
  'ene', 'feb', 'mar', 'abr', 'may', 'jun', //
  'jul', 'ago', 'sep', 'oct', 'nov', 'dic',
];

/// Cuándo, en la hora del taller: `16:42` · `ayer 16:42` · `lun 16:42` ·
/// `12 dic` · `12 dic 25`. [short] deja fuera la hora de lo que no es de hoy:
/// una lista no tiene lugar para más. [withDay] la pone siempre: `hoy 16:42`.
String changeWhen(
  DateTime at, {
  required DateTime now,
  bool short = false,
  bool withDay = false,
}) {
  final time = shopTime(at);
  final days = _daysAgo(time, now);
  final clock = _clock(time);
  if (days <= 0) return withDay ? 'hoy $clock' : clock;
  if (days == 1) return short ? 'ayer' : 'ayer $clock';
  if (days < 7) {
    final day = _weekdays[time.weekday - 1];
    return short ? day : '$day $clock';
  }
  final date = _date(time, now);
  return withDay ? '$date $clock' : date;
}

/// Desde cuándo está así: `desde las 16:42` · `desde ayer 16:42` · `desde el
/// lun 16:42` · `desde el 12 dic`.
String changeSince(DateTime at, {required DateTime now}) {
  final when = changeWhen(at, now: now);
  return switch (_daysAgo(shopTime(at), now)) {
    <= 0 => 'desde las $when',
    1 => 'desde $when',
    _ => 'desde el $when',
  };
}

/// El día que encabeza una parte de la historia: `Hoy`, `Ayer`, `mié 9 dic`.
String changeDay(DateTime at, {required DateTime now}) {
  final time = shopTime(at);
  return switch (_daysAgo(time, now)) {
    <= 0 => 'Hoy',
    1 => 'Ayer',
    _ => '${_weekdays[time.weekday - 1]} ${_date(time, now)}',
  };
}

/// Sólo la hora, en el reloj del taller.
String shopClock(DateTime at) => _clock(shopTime(at));

int _daysAgo(DateTime time, DateTime now) {
  final today = shopTime(now);
  return DateTime.utc(today.year, today.month, today.day)
      .difference(DateTime.utc(time.year, time.month, time.day))
      .inDays;
}

String _clock(DateTime time) =>
    '${time.hour}:${time.minute.toString().padLeft(2, '0')}';

String _date(DateTime time, DateTime now) {
  final text = '${time.day} ${_months[time.month - 1]}';
  return time.year == shopTime(now).year
      ? text
      : '$text ${(time.year % 100).toString().padLeft(2, '0')}';
}

/// Quién: `Vicente`, `Cuenta de Vicente`, `Claude`, `Cliente`, `Automático`.
String changeActorName(ChangeActor? actor) {
  if (actor == null) return 'Sin firma';
  return switch (actor.kind) {
    ChangeActorKind.claude => 'Claude',
    ChangeActorKind.customer => 'Cliente',
    ChangeActorKind.supplier => 'Proveedor',
    ChangeActorKind.system => 'Automático',
    ChangeActorKind.person => switch (actor.firstName) {
        final name? => actor.uncertain ? 'Cuenta de $name' : name,
        null => 'Alguien del equipo',
      },
  };
}

/// Cómo: por dónde entró, o qué lo movió.
String? changeHow(RecordChange change) {
  final actor = change.actor;
  if (actor == null) return null;
  // Se dice dónde estaba cada uno, no quién fue: eso no se sabe.
  if (actor.there case final there?) {
    return there.isEmpty
        ? 'No estaba en el taller'
        : 'En el taller ${_present(there)}';
  }
  final channel = change.aspect == 'approval' ? _channels[change.note] : null;
  return switch (actor.kind) {
    ChangeActorKind.system => _moved(change, actor),
    ChangeActorKind.person => switch (actor.source) {
        'proposal' => 'Aceptó la propuesta de Claude',
        'assistant' => 'Con el asistente',
        // Confirmó la transferencia que avisó un banco (20261231420000).
        'bank' => 'Con el aviso del banco',
        _ => channel,
      },
    ChangeActorKind.claude => switch (actor.source) {
        'chat' => 'Leyó el chat',
        'supplier_chat' => 'Leyó el chat del proveedor',
        'review' => 'Revisó lo pendiente',
        'after_hours' => 'Con el taller cerrado',
        'sheet' => 'Leyó el producto',
        'maintenance' => 'Arreglo de datos',
        _ => null,
      },
    ChangeActorKind.customer => switch (actor.source) {
        'whatsapp' || 'whatsapp_button' || 'quote_button' => 'Con el botón',
        'link' => 'Con su enlace',
        'signature_link' => 'Firmó con su enlace',
        'signature' => 'Firmó en el taller',
        'web' => 'En la web',
        'account' => 'Desde su cuenta',
        _ => channel,
      },
    // Por dónde se supo: «Despachado · por correo» se lee como la encomienda.
    ChangeActorKind.supplier => switch (actor.source) {
        'mail' => 'Avisó por correo',
        'portal' => 'Según su portal',
        _ => null,
      },
  };
}

/// Sí estaba, y no solo: el computador del taller es de todos.
String? changeAlsoThere(ChangeActor? actor) =>
    switch (actor?.also ?? const <String>[]) {
      [] => null,
      final others => 'También ${_present(others)}',
    };

String _present(List<String> names) => names.length == 1
    ? 'estaba ${names.single}'
    : 'estaban ${names.take(names.length - 1).join(', ')} y ${names.last}';

const _channels = {
  'whatsapp_button': 'Con el botón',
  'whatsapp_text': 'Escrito por WhatsApp',
  'in_person': 'En persona',
  'phone': 'Por teléfono',
  'erp': 'En el ERP',
  'workshop': 'Autorizó el taller',
  'customer_link': 'Con su enlace',
};

/// Por dónde salió un aviso. La base junta las vías: `whatsapp,email`.
String? _sentBy(String? channels) => switch (channels) {
      'whatsapp' => 'Por WhatsApp',
      'email' => 'Por correo',
      'whatsapp,email' => 'Por WhatsApp y correo',
      _ => null,
    };

String? _moved(RecordChange change, ChangeActor actor) {
  if (change.aspect == 'notice') return _sentBy(change.note);
  final cause = actor.cause;
  final step = switch (change.what) {
    'approve' => cause?.kind == ChangeActorKind.customer
        ? 'Al aprobar el cliente'
        : 'Al aprobar',
    'send_quote' => 'Al enviar el presupuesto',
    'part_arrived' => 'Al llegar el repuesto',
    'missing_part' => 'Al faltar un repuesto',
    'finish' => 'Al terminar',
    'ready_button' => 'Al avisar que está lista',
    // Pagó en el local una bici lista y nadie la marcó (20261231820000).
    'deliver' => 'Pagó en el local',
    _ => null,
  };
  if (step != null) return step;
  if (cause != null) return 'Con lo que hizo ${_whoDid(cause)}';
  return switch (actor.source) {
    'bank' => 'Avisó el banco',
    'sql' => 'Directo en la base',
    _ => null,
  };
}

String _whoDid(ChangeActor actor) => switch (actor.kind) {
      ChangeActorKind.customer => 'el cliente',
      ChangeActorKind.supplier => 'el proveedor',
      _ => changeActorName(actor),
    };

/// El dato que cambió, para el encabezado de la ficha.
String changeField(RecordChange change, {ChangeKind kind = ChangeKind.job}) =>
    switch (change.aspect) {
      'created' when kind == ChangeKind.expense =>
        change.what == 'bank' ? 'Anotado desde el banco' : 'Anotado',
      'created' => kind == ChangeKind.job ? 'Recibida' : 'Creada',
      'status' when change.what == 'void' => 'Anulado',
      'status' => 'Estado',
      'deadline' => 'Plazo de entrega',
      'priority' => 'Prioridad',
      'quote' => 'Presupuesto enviado',
      'approval' => switch (change.what) {
          'undone' => 'Aprobación deshecha',
          'change' => 'Cambio aprobado',
          _ => 'Presupuesto aprobado',
        },
      'line' => switch (change.what) {
          'added' => (change.count ?? 1) > 1
              ? '${change.count} ítems agregados'
              : 'Ítem agregado',
          'removed' => 'Ítem sacado',
          'declined' => 'No lo aceptó',
          'quantity' => 'Cantidad',
          'price' => 'Precio',
          _ => 'Ítem',
        },
      'customer' => 'Cliente',
      'bike' => 'Bici',
      'discount' => 'Descuento',
      'request' => 'Solicitud',
      'diagnosis' => 'Diagnóstico',
      'work' => 'Trabajos a realizar',
      'notes' => 'Notas',
      'description' => 'Qué fue',
      'category' => 'Categoría',
      'supplier' => 'Proveedor',
      'document' => 'Documento',
      'document_number' => 'N° de documento',
      'date' => 'Fecha',
      'method' => 'Medio de pago',
      'payment' => change.what == 'removed' ? 'Pago eliminado' : 'Pago',
      'total' => 'Total',
      'reception' => 'Recepción aceptada',
      'notice' => _notices[change.what] ?? 'Aviso al cliente',
      'task' => switch (change.what) {
          'completed' => 'Tarea hecha',
          'cancelled' => 'Tarea cancelada',
          _ => 'Tarea',
        },
      'ordered' => 'Pedido',
      'invoiced' => 'Factura del proveedor',
      'shipment' => _shipments[change.what] ?? 'Despacho',
      'received' =>
        change.what == 'registered' ? 'Compra registrada' : 'Ingresada',
      'value' => 'Ajuste',
      'check_out' => 'Salida',
      'price' => 'Precio',
      'website_price' => 'Precio web',
      'on_website' => 'En la tienda',
      'name' => 'Nombre',
      _ => 'Cambio',
    };

const _notices = {
  'received': 'Aviso de recepción',
  'reception_copy': 'Copia de la recepción',
  'quote_ready': 'Presupuesto al cliente',
  'quote_reminder': 'Recordatorio del presupuesto',
  'change_approval': 'Aviso de un cambio por aprobar',
  'change_notice': 'Aviso de un cambio',
  'part_ordered': 'Aviso de repuesto pedido',
  'part_late': 'Aviso de repuesto atrasado',
  'ready': 'Aviso de lista para retiro',
  'pickup_reminder': 'Recordatorio de retiro',
  'storage_notice': 'Aviso de bodegaje',
  'delivered': 'Comprobante de entrega',
  'released': 'Aviso de salida sin arreglar',
  'maintenance_reminder': 'Recordatorio de mantención',
};

const _shipments = {
  'ready': 'Listo para despacho',
  'shipped': 'Despachado',
  'out_for_delivery': 'En reparto',
  'delivered': 'Entregado por el transporte',
};

/// En una lista, la palabra que cabe: `Plazo`, `Ítems`, `Aprobado`.
String changeShort(RecordChange change, {ChangeKind kind = ChangeKind.job}) =>
    switch (change.aspect) {
      'deadline' => 'Plazo',
      'quote' => 'Enviado',
      'approval' => change.what == 'undone' ? 'Sin aprobar' : 'Aprobado',
      'line' => 'Ítems',
      'work' => 'Trabajos',
      'reception' => 'Firmada',
      'check_out' => 'Puesta después',
      _ => changeField(change, kind: kind),
    };

/// Un valor, dicho para una persona. `null` si no hay nada que mostrar.
String? changeValue(
  RecordChange change,
  String? value, {
  required DateTime now,
  ChangeValueLabel? label,
}) {
  if (value == null) return null;
  if (label?.call(change.aspect, value) case final said?) return said;
  switch (change.aspect) {
    case 'deadline':
      final at = DateTime.tryParse(value);
      if (at == null) return value;
      final other = [change.before, change.after]
          .where((side) => side != value)
          .map((side) => side == null ? null : DateTime.tryParse(side))
          .firstOrNull;
      final time = shopTime(at);
      final date = '${_weekdays[time.weekday - 1]} ${_date(time, now)}';
      // El mismo día a otra hora: sin la hora se leería «30 dic → 30 dic».
      return other != null && _sameDay(time, shopTime(other))
          ? '$date ${_clock(time)}'
          : date;
    case 'priority':
      return const {
            'URGENTE': 'Urgente',
            'ALTA': 'Alta',
            'NORMAL': 'Normal',
            'BAJA': 'Baja',
          }[value.toUpperCase()] ??
          value;
    case 'discount' || 'total':
      return _pesos(num.tryParse(value)) ?? value;
    case 'document':
      return const {
            'invoice': 'Factura',
            'receipt': 'Boleta',
            'ticket': 'Ticket',
            'reimbursement': 'Reembolso',
            'other': 'Otro',
          }[value] ??
          value;
    case 'date':
      return switch (DateTime.tryParse(value)) {
        null => value,
        final at => _expenseDate(at, now),
      };
    case 'check_out':
      // Con su día: la puso otro.
      if (DateTime.tryParse(value) case final at?) {
        final time = shopTime(at);
        return '${_weekdays[time.weekday - 1]} ${_date(time, now)} '
            '${_clock(time)}';
      }
      return value;
    case 'request' || 'diagnosis' || 'work' || 'notes':
      // La base guarda las primeras 280 letras.
      return value.length < 280 ? value : '${value.trimRight()}…';
    case 'line' when change.what == 'price':
      return _pesos(num.tryParse(value)) ?? value;
    case 'price' || 'website_price':
      return _pesos(num.tryParse(value)) ?? value;
    case 'on_website':
      return const {'true': 'Visible', 'false': 'Oculto'}[value] ?? value;
    case 'status' || 'created':
      return const {
            'draft': 'Borrador',
            'sent': 'Enviada',
            'confirmed': 'Confirmada',
            'paid': 'Pagada',
            'partially_paid': 'Con abono',
            'overdue': 'Vencida',
            'cancelled': 'Anulada',
            'canceled': 'Anulada',
          }[value] ??
          value;
  }
  return value;
}

/// Lo que cambió, sin el dato: `28 dic → 30 dic`, `Cadena Beta`, `$ 60.000`.
({String? before, String? after}) changeSides(
  RecordChange change, {
  required DateTime now,
  ChangeValueLabel? label,
}) {
  final before = changeValue(change, change.before, now: now, label: label);
  final after = changeValue(change, change.after, now: now, label: label);
  if (before != null || after != null) {
    return (before: before, after: after ?? 'Sin ${_nothing(change)}');
  }
  return (
    before: null,
    after: [
      if (change.label case final name?)
        change.what == 'added' ? _items(change) : _flat(name),
      if (_pesos(change.amount) case final money?) money,
    ].join(' · ').nullIfEmpty,
  );
}

/// Los ítems que entraron juntos, y cuántos faltan por nombrar. La base une sus
/// nombres y corta en 240 letras: el último puede venir a medias. [room]: las
/// letras que caben.
String _items(RecordChange change, {int? room}) {
  final label = change.label ?? '';
  final names = [
    for (final part in label.split(' · '))
      if (_flat(part) case final name when name.isNotEmpty) name,
  ];
  final cut = names.length < (change.count ?? 0) || label.length >= 239;
  if (cut && names.length > 1) names.removeLast();
  final shown = <String>[];
  var length = 0;
  for (final name in names) {
    final text = room == null ? name : _start(name, 44);
    if (room != null && shown.isNotEmpty && length + text.length > room) break;
    shown.add(text);
    length += text.length;
  }
  final left = (change.count ?? shown.length) - shown.length;
  return [shown.join(' · '), if (left > 0) 'y $left más'].join(' ');
}

String _nothing(RecordChange change) => switch (change.aspect) {
      'deadline' => 'plazo',
      'notes' => 'notas',
      'diagnosis' => 'diagnóstico',
      'supplier' => 'proveedor',
      'document_number' => 'número',
      'check_out' => 'hora',
      _ => 'dato',
    };

/// Lo que una fila tras otra repetiría: de quién es la cuenta y quién estaba en
/// el taller, o por dónde avisó el proveedor. La historia lo dice una vez.
String? changeOrigin(RecordChange change) => switch (change.actor) {
      final who? when who.uncertain =>
        '${changeActorName(who)} · ${_lower(changeHow(change)!)}',
      ChangeActor(kind: ChangeActorKind.supplier) => changeHow(change),
      _ => null,
    };

/// Una fila de la historia. Sin [origin], calla lo que ya dijo la de arriba
/// ([changeOrigin]).
({String title, String? detail}) changeLine(
  RecordChange change, {
  required DateTime now,
  ChangeKind kind = ChangeKind.job,
  ChangeValueLabel? label,
  bool origin = true,
}) {
  final field = changeField(change, kind: kind);
  final sides = changeSides(change, now: now, label: label);
  final from = changeOrigin(change);
  final then = [
    for (final moved in change.then)
      if (changeValue(moved, moved.after, now: now) case final state?)
        'pasó a $state',
  ];
  final detail = [
    if (from == null)
      if (changeHow(change) case final how?) how,
    if (origin && from != null) from,
    ...then,
  ].join(' · ').nullIfEmpty;
  final named = change.aspect == 'line' &&
      const {'quantity', 'price'}.contains(change.what);
  final title = switch (change.aspect) {
    'created' => field,
    // Un texto: cómo quedó. Lo que decía antes está en el cambio anterior.
    'request' ||
    'diagnosis' ||
    'work' ||
    'notes' when sides.after != null =>
      '$field: ${_start(sides.after!)}',
    _ when named => '${_flat(change.label ?? field)}: '
        '${sides.before ?? ''} → ${sides.after ?? ''}',
    'line' when change.what == 'added' && change.label != null =>
      '$field · ${_items(change, room: 80)}',
    _ when sides.before != null => '$field: ${sides.before} → ${sides.after}',
    _ when sides.after != null => change.after == null && change.before == null
        ? '$field · ${sides.after}'
        : '$field: ${sides.after}',
    _ => field,
  };
  return (title: title, detail: detail);
}

/// Lo que lee en voz alta un lector de pantalla.
String changeSpoken(
  RecordChange change, {
  required DateTime now,
  ChangeKind kind = ChangeKind.job,
  String? field,
}) =>
    [
      field ?? changeField(change, kind: kind),
      changeActorName(change.actor),
      changeWhen(change.at, now: now, withDay: true),
    ].join(', ');

/// Un día escrito a secas viene a medianoche UTC: es ese día, no la tarde
/// anterior.
String _expenseDate(DateTime at, DateTime now) {
  final utc = at.toUtc();
  final isPlainDay = utc == DateTime.utc(utc.year, utc.month, utc.day);
  return _date(isPlainDay ? utc : shopTime(at), now);
}

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

String? _pesos(num? value) => value == null
    ? null
    : ChileanUtils.formatCurrency(value.toDouble()).replaceFirst(r'$ ', r'$');

String _lower(String text) => text[0].toLowerCase() + text.substring(1);

/// En una línea: los nombres del catálogo traen saltos y tabulaciones.
String _flat(String text) => text.replaceAll(RegExp(r'\s+'), ' ').trim();

/// El comienzo de un texto largo, sin cortar una palabra.
String _start(String text, [int most = 90]) {
  final line = _flat(text);
  if (line.length <= most) return line;
  final cut = line.lastIndexOf(' ', most - 2);
  return '${line.substring(0, cut > most ~/ 2 ? cut : most - 2)}…';
}

extension on String {
  String? get nullIfEmpty => isEmpty ? null : this;
}
