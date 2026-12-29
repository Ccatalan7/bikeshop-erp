import '../../../shared/utils/shop_time.dart';
import '../../bikeshop/models/job_next_step.dart' show jobStepMoney;
import 'sales_models.dart';

/// Cómo se lee una factura: qué estado se dice, de dónde salió, y dónde va cada
/// cosa que se puede hacer con ella (2026-12-29).
///
/// Casi todas nacen solas —de un trabajo, de una venta rápida, de la web— y se
/// abren para mirarlas, ya pagadas. Aquí no hay reglas de plata: qué se debe lo
/// dice [Invoice.amountDue], y cada acción es el comando de siempre.

// ───────────── Lo que se puede hacer ─────────────

enum InvoiceAction {
  charge,
  send,
  confirm,
  edit,
  conversation,
  pdf,
  pdfWithDiagnosis,
  print,
  printWithDiagnosis,
  backToDraft,
  backToSent,
  undoPayment,
  delete,
}

/// Dónde va cada acción: una con relleno, una al lado del «⋯» cuando no hay
/// nada que resolver, y el resto adentro, lo que borra al final.
class InvoiceActions {
  const InvoiceActions._({this.main, this.beside, required this.menu});

  final InvoiceAction? main;
  final InvoiceAction? beside;
  final List<List<InvoiceAction>> menu;

  Iterable<InvoiceAction> get all => [
        if (main != null) main!,
        if (beside != null) beside!,
        ...menu.expand((g) => g)
      ];

  factory InvoiceActions.of(
    Invoice invoice, {
    bool fromJob = false,
    bool conversation = false,
  }) {
    final job = fromJob || invoice.source == 'mechanic_job';
    final status = invoice.status;
    final owes = invoiceOwes(invoice);
    final main = switch (status) {
      InvoiceStatus.draft => InvoiceAction.send,
      InvoiceStatus.sent => InvoiceAction.confirm,
      InvoiceStatus.confirmed ||
      InvoiceStatus.overdue =>
        owes ? InvoiceAction.charge : null,
      InvoiceStatus.paid || InvoiceStatus.cancelled => null,
    };
    final beside = main == null ? InvoiceAction.pdf : null;
    final undo = switch (status) {
      InvoiceStatus.sent => InvoiceAction.backToDraft,
      InvoiceStatus.confirmed => invoice.paidAmount > 0
          ? InvoiceAction.undoPayment
          : InvoiceAction.backToSent,
      InvoiceStatus.paid => InvoiceAction.undoPayment,
      _ => null,
    };
    return InvoiceActions._(
      main: main,
      beside: beside,
      menu: [
        [
          if (status != InvoiceStatus.paid) InvoiceAction.edit,
          if (conversation) InvoiceAction.conversation,
        ],
        [
          if (beside != InvoiceAction.pdf) InvoiceAction.pdf,
          if (job) InvoiceAction.pdfWithDiagnosis,
          InvoiceAction.print,
          if (job) InvoiceAction.printWithDiagnosis,
        ],
        [if (undo != null) undo],
        [
          if (status.canBeDeleted && invoice.source != 'mechanic_job')
            InvoiceAction.delete,
        ],
      ],
    );
  }
}

String invoiceActionLabel(InvoiceAction action, Invoice invoice,
        {int payments = 0}) =>
    switch (action) {
      InvoiceAction.charge => 'Cobrar ${jobStepMoney(invoice.amountDue)}',
      // No manda nada: sólo cambia el estado.
      InvoiceAction.send => 'Marcar enviada',
      InvoiceAction.confirm => 'Confirmar',
      InvoiceAction.edit => 'Editar',
      InvoiceAction.conversation => 'Conversación del equipo',
      InvoiceAction.pdf => 'PDF',
      InvoiceAction.pdfWithDiagnosis => 'PDF con diagnóstico',
      InvoiceAction.print => 'Imprimir',
      InvoiceAction.printWithDiagnosis => 'Imprimir con diagnóstico',
      InvoiceAction.backToDraft => 'Volver a borrador',
      InvoiceAction.backToSent => 'Volver a enviada',
      InvoiceAction.undoPayment =>
        payments > 1 ? 'Deshacer el último pago' : 'Deshacer pago',
      InvoiceAction.delete => 'Eliminar borrador',
    };

// ───────────── En qué está ─────────────

/// Debe de verdad: se vendió y falta plata. Menos de un peso es redondeo.
bool invoiceOwes(Invoice invoice) =>
    invoice.amountDue >= 1 &&
    const {InvoiceStatus.confirmed, InvoiceStatus.overdue, InvoiceStatus.paid}
        .contains(invoice.status);

enum InvoiceTone { plain, quiet, owing, late, gone }

/// «Pagada», «Sin pagar · venció el 27 ene», «Pagada en parte», «Borrador».
/// Cuánto falta lo dice su botón, «Cobrar $46.000»; sin botón, se dice aquí.
({String text, InvoiceTone tone}) invoiceState(Invoice invoice,
    {required DateTime now}) {
  switch (invoice.status) {
    case InvoiceStatus.cancelled:
      return (text: 'Anulada', tone: InvoiceTone.gone);
    case InvoiceStatus.draft:
      return (text: 'Borrador', tone: InvoiceTone.quiet);
    case InvoiceStatus.sent:
      return (text: 'Enviada, sin confirmar', tone: InvoiceTone.quiet);
    case InvoiceStatus.confirmed:
    case InvoiceStatus.overdue:
    case InvoiceStatus.paid:
      break;
  }
  if (!invoiceOwes(invoice)) {
    return invoice.status == InvoiceStatus.paid || invoice.amountReceived > 0
        ? (text: 'Pagada', tone: InvoiceTone.plain)
        : (text: 'Confirmada', tone: InvoiceTone.plain);
  }
  final owes = switch (invoice) {
    Invoice(status: InvoiceStatus.paid) =>
      'Debe ${jobStepMoney(invoice.amountDue)}',
    Invoice(amountReceived: >= 1) => 'Pagada en parte',
    _ => 'Sin pagar',
  };
  final due = invoice.dueDate;
  return due != null && due.isBefore(now)
      ? (
          text: '$owes · venció el ${invoiceDay(due, now: now)}',
          tone: InvoiceTone.late
        )
      : (text: owes, tone: InvoiceTone.owing);
}

// ───────────── De quién y de dónde salió ─────────────

const _nobody = {'mostrador', 'cliente mostrador', 'sin registro', 'cliente'};

/// De quién es, o vacío si nadie dio su nombre: la venta rápida la guarda como
/// «Cliente Mostrador» y otras, como «Sin registro».
String invoiceCustomer(Invoice invoice) {
  final name = invoice.customerName?.trim() ?? '';
  return _nobody.contains(name.toLowerCase()) ? '' : name;
}

/// El trabajo de una factura y su bici.
class InvoiceJob {
  const InvoiceJob({required this.id, this.number, this.bike});

  final String id;
  final String? number;
  final String? bike;

  String get label => [
        if (number?.isNotEmpty == true) number! else 'Trabajo',
        if (bike?.isNotEmpty == true) bike!,
      ].join(' · ');
}

/// «Pedido online #WEB-26-00012 (Envío)» → «WEB-26-00012 · Envío».
String? invoiceWebOrder(String? reference) {
  final match =
      RegExp(r'#?(WEB-[\w-]+)\s*(?:\(([^)]+)\))?', caseSensitive: false)
          .firstMatch(reference ?? '');
  if (match == null) return null;
  return [match[1]!, if (match[2]?.trim().isNotEmpty == true) match[2]!.trim()]
      .join(' · ');
}

/// Qué es y cómo se llama. Nulo: una factura antigua que no lo guardó.
({String label, String value})? invoiceOrigin(Invoice invoice,
    {InvoiceJob? job}) {
  if (job != null) return (label: 'Trabajo', value: job.label);
  return switch (invoice.source) {
    'mechanic_job' => (
        label: 'Trabajo',
        // Unas pocas antiguas perdieron el vínculo y sólo lo dicen escrito.
        value: [invoice.jobNumber, _code(invoice.reference, 'PG')]
            .map((number) => number?.trim() ?? '')
            .firstWhere((number) => number.isNotEmpty,
                orElse: () => 'Del taller')
      ),
    'ecommerce' => (
        label: 'Pedido web',
        value: invoiceWebOrder(invoice.reference) ?? 'De la tienda web'
      ),
    'quick_sale' => (label: 'Origen', value: 'Venta rápida'),
    'pos' => (label: 'Origen', value: 'Punto de venta'),
    'manual_sale' => (label: 'Origen', value: 'Hecha a mano'),
    _ => null,
  };
}

String? _code(String? text, String prefix) =>
    RegExp('$prefix-[\\w-]+', caseSensitive: false).firstMatch(text ?? '')?[0];

/// La referencia, si dice algo que no diga ya su origen.
String? invoiceReference(Invoice invoice, {InvoiceJob? job}) {
  final text = invoice.reference?.trim() ?? '';
  if (text.isEmpty) return null;
  final wholly = RegExp(
      r'^(Trabajo\s+PG-[\w-]+|Pedido online\s+#?WEB-[\w-]+(\s*\([^)]*\))?)$',
      caseSensitive: false);
  final code = _code(text, 'PG') ?? _code(text, 'WEB');
  final origin = invoiceOrigin(invoice, job: job)?.value ?? '';
  final repeats = code != null &&
      wholly.hasMatch(text) &&
      origin.toUpperCase().contains(code.toUpperCase());
  return repeats ? null : text;
}

// ───────────── Cuándo y con qué ─────────────

const _months = [
  'enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', //
  'septiembre', 'octubre', 'noviembre', 'diciembre',
];
const _weekdays = [
  'lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado', 'domingo', //
];

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// La hora en el taller, o nulo si sólo se guardó el día.
String? invoiceClock(DateTime value) {
  final local = shopTime(value);
  if (local.hour == 0 && local.minute == 0) return null;
  return '${local.hour}:${local.minute.toString().padLeft(2, '0')}';
}

/// «hoy», «ayer», «28 dic», «28 dic 2025».
String invoiceDay(DateTime value, {required DateTime now}) {
  final local = shopTime(value);
  final today = shopTime(now);
  if (_sameDay(local, today)) return 'hoy';
  if (_sameDay(local, today.subtract(const Duration(days: 1)))) return 'ayer';
  final short = '${local.day} ${_months[local.month - 1].substring(0, 3)}';
  return local.year == today.year ? short : '$short ${local.year}';
}

/// «ayer, 16:27».
String invoiceMoment(DateTime value, {required DateTime now}) => [
      invoiceDay(value, now: now),
      if (invoiceClock(value) case final clock?) clock
    ].join(', ');

/// «Martes 29 de diciembre, 16:20»; con el año si no es éste.
String invoiceLongDate(DateTime value,
    {required DateTime now, bool clock = true}) {
  final local = shopTime(value);
  final weekday = _weekdays[local.weekday - 1];
  final date = '${weekday[0].toUpperCase()}${weekday.substring(1)} '
      '${local.day} de ${_months[local.month - 1]}'
      '${local.year == shopTime(now).year ? '' : ' de ${local.year}'}';
  final time = clock ? invoiceClock(value) : null;
  return time == null ? date : '$date, $time';
}

/// La fecha en el taller como la escribe la base: `2026-12-29`.
String invoiceDayKey(DateTime value) {
  final local = shopTime(value);
  String two(int n) => n.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)}';
}

/// «Tarjeta de débito» → «Débito», como se dice en el mesón; la antigua «Tarjeta
/// de Crédito/Débito» no sabe cuál fue.
String invoiceMethodName(String name) {
  final short = name
      .replaceFirst(RegExp(r'^Tarjeta de ', caseSensitive: false), '')
      .trim();
  if (short.isEmpty) return name;
  if (short.contains('/')) return 'Tarjeta';
  return short[0].toUpperCase() + short.substring(1);
}

/// «2», «1,5».
String invoiceQuantity(double quantity) => quantity % 1 == 0
    ? quantity.toInt().toString()
    : quantity.toString().replaceAll('.', ',');
