import '../../../shared/utils/row_search.dart';
import '../../../shared/utils/shop_time.dart';
import '../../bikeshop/models/job_next_step.dart' show jobStepMoney;
import 'purchase_invoice.dart';
import 'purchase_receipt.dart';

/// Cómo se lee una compra: en qué está su plata, en qué está su caja, qué trajo
/// y dónde va cada cosa que se puede hacer con ella (2026-12-29).
///
/// Casi todas están pagadas y recibidas: se abren para mirar qué se compró y a
/// cuánto. Aquí no hay reglas de plata ni de stock: qué se debe lo dice
/// [PurchaseInvoice.owed], qué llegó lo dice [PurchaseReceiptFulfillment], y cada
/// acción es el comando de siempre.

// ───────────── Su plata y su caja ─────────────

bool _posted(PurchaseInvoice purchase) => const {
      PurchaseInvoiceStatus.confirmed,
      PurchaseInvoiceStatus.received,
      PurchaseInvoiceStatus.paid,
    }.contains(purchase.status);

/// Se le debe al proveedor. Menos de un peso es redondeo.
bool purchaseOwes(PurchaseInvoice purchase) =>
    _posted(purchase) && purchase.owed >= 1;

/// Lo que llegó: lo que trae la fila o, si vino sin eso, lo que dice su estado.
/// Nulo si nada lo dice todavía, que no es lo mismo que «no llegó».
PurchaseReceiptFulfillment? purchaseArrivals(PurchaseInvoice purchase) {
  final told = purchase.receiptFulfillment;
  if (told != null) return told;
  if (purchase.status != PurchaseInvoiceStatus.received &&
      purchase.receivedDate == null) {
    return null;
  }
  return PurchaseReceiptFulfillment.derive(
    expectedQuantities: [
      for (final item in purchase.items) item.quantity.round(),
    ],
    acceptedByLine: const {},
    legacyReceived: true,
  );
}

enum PurchaseGoods {
  /// Todavía no es una compra, o se anuló: no hay caja que esperar.
  none,

  /// Falta leer lo que llegó. No se dice «sin recibir» ni se ofrece recibirla.
  unknown,

  /// Falta la caja entera.
  waiting,

  /// Llegó una parte.
  partial,

  /// Llegó, y algo quedó sin aclarar con el proveedor.
  disputed,
  complete,

  /// Entró menos de lo comprado, y ya se aclaró.
  closedShort,
}

PurchaseGoods purchaseGoods(PurchaseInvoice purchase) {
  if (!_posted(purchase)) return PurchaseGoods.none;
  final arrivals = purchaseArrivals(purchase);
  if (arrivals != null) {
    if (arrivals.unresolvedDifferenceQuantity > 0) {
      return PurchaseGoods.disputed;
    }
    if (arrivals.isClosedWithDifference) return PurchaseGoods.closedShort;
    if (arrivals.isComplete) return PurchaseGoods.complete;
    if (arrivals.isOpen) return PurchaseGoods.partial;
  }
  // Una que se paga después de recibir no llega a pagada sin su caja.
  if (purchase.status == PurchaseInvoiceStatus.paid &&
      !purchase.prepaymentModel) {
    return PurchaseGoods.complete;
  }
  return arrivals == null ? PurchaseGoods.unknown : PurchaseGoods.waiting;
}

// ───────────── Lo que se puede hacer ─────────────

enum PurchaseAction {
  send,
  confirm,
  pay,
  receive,
  resolve,
  edit,
  task,
  pdf,
  giveBack,
  creditNote,
  backToDraft,
  backToSent,
  backToConfirmed,
  backToPaid,
  undoPayment,
  undoReceipt,
  delete,
}

/// Una con relleno, la que la resuelve; el resto en «⋯», lo que borra al final.
class PurchaseActions {
  const PurchaseActions._({this.main, required this.menu});

  final PurchaseAction? main;
  final List<List<PurchaseAction>> menu;

  Iterable<PurchaseAction> get all =>
      [if (main != null) main!, ...menu.expand((group) => group)];

  /// [receives] y [credits]: si el taller tiene andando la recepción por líneas y
  /// las notas de crédito.
  factory PurchaseActions.of(
    PurchaseInvoice purchase, {
    bool receives = true,
    bool credits = true,
  }) {
    final status = purchase.status;
    final direct = purchase.sourceDocumentWorkflowKind == 'direct_purchase';
    final goods = purchaseGoods(purchase);
    final owes = purchaseOwes(purchase);
    final posted = _posted(purchase);
    final arrived =
        goods == PurchaseGoods.complete || goods == PurchaseGoods.closedShort;
    final entered = (purchaseArrivals(purchase)?.receiptCount ?? 0) > 0;
    final main = switch (status) {
      PurchaseInvoiceStatus.draft =>
        direct ? PurchaseAction.confirm : PurchaseAction.send,
      PurchaseInvoiceStatus.sent => PurchaseAction.confirm,
      PurchaseInvoiceStatus.cancelled => null,
      _ when goods == PurchaseGoods.disputed => PurchaseAction.resolve,
      _ when arrived => owes ? PurchaseAction.pay : null,
      // Lo que se paga antes no se recibe debiendo.
      _ when owes && purchase.prepaymentModel => PurchaseAction.pay,
      _ when goods == PurchaseGoods.unknown => null,
      _ => PurchaseAction.receive,
    };
    final undo = switch (status) {
      PurchaseInvoiceStatus.sent => PurchaseAction.backToDraft,
      // Con mercadería o pagos adentro ofrece sacarlos (`stepBackTakingGoodsOut`).
      PurchaseInvoiceStatus.confirmed =>
        direct ? PurchaseAction.backToDraft : PurchaseAction.backToSent,
      PurchaseInvoiceStatus.received => purchase.prepaymentModel && !owes
          ? PurchaseAction.backToPaid
          : PurchaseAction.backToConfirmed,
      PurchaseInvoiceStatus.paid => PurchaseAction.undoPayment,
      _ => null,
    };
    return PurchaseActions._(
      main: main,
      menu: [
        [
          // Un borrador y una enviada todavía son texto: nada se contabilizó.
          if (status == PurchaseInvoiceStatus.draft ||
              status == PurchaseInvoiceStatus.sent)
            PurchaseAction.edit,
          if (owes &&
              status == PurchaseInvoiceStatus.received &&
              main != PurchaseAction.pay)
            PurchaseAction.pay,
          PurchaseAction.task,
          PurchaseAction.pdf,
        ],
        [
          if (posted && receives) PurchaseAction.giveBack,
          if (posted && credits) PurchaseAction.creditNote,
        ],
        [
          if (undo != null) undo,
          // Pagada en parte: lo que ya se pagó también se puede deshacer.
          if (undo != PurchaseAction.undoPayment &&
              posted &&
              owes &&
              purchase.paidAmount >= 1)
            PurchaseAction.undoPayment,
          if (entered && receives) PurchaseAction.undoReceipt,
        ],
        [if (status == PurchaseInvoiceStatus.draft) PurchaseAction.delete],
      ],
    );
  }
}

String purchaseActionLabel(PurchaseAction action, PurchaseInvoice purchase,
        {int payments = 0}) =>
    switch (action) {
      // No manda nada: sólo cambia el estado.
      PurchaseAction.send => 'Marcar enviada',
      PurchaseAction.confirm =>
        purchase.sourceDocumentWorkflowKind == 'direct_purchase'
            ? 'Confirmar compra'
            : 'Confirmar',
      PurchaseAction.pay => 'Registrar pago ${jobStepMoney(purchase.owed)}',
      PurchaseAction.receive => purchaseGoods(purchase) == PurchaseGoods.partial
          ? 'Recibir lo que falta'
          : 'Recibir',
      PurchaseAction.resolve => 'Resolver diferencias',
      PurchaseAction.edit => 'Editar',
      PurchaseAction.task => 'Crear tarea',
      PurchaseAction.pdf => 'PDF',
      PurchaseAction.giveBack => 'Devolver al proveedor',
      PurchaseAction.creditNote => 'Nota de crédito',
      PurchaseAction.backToDraft => 'Volver a borrador',
      PurchaseAction.backToSent => 'Volver a enviada',
      PurchaseAction.backToConfirmed => 'Volver a confirmada',
      PurchaseAction.backToPaid => 'Volver a pagada',
      PurchaseAction.undoPayment =>
        payments > 1 ? 'Deshacer el último pago' : 'Deshacer pago',
      PurchaseAction.undoReceipt =>
        (purchaseArrivals(purchase)?.receiptCount ?? 0) > 1
            ? 'Anular la última recepción'
            : 'Anular recepción',
      PurchaseAction.delete => 'Eliminar borrador',
    };

// ───────────── En qué está, en palabras ─────────────

enum PurchaseTone { plain, quiet, pending, late, gone }

/// «Pagada», «Por pagar», «Pagada en parte», «Borrador».
({String text, PurchaseTone tone}) purchaseMoneyState(PurchaseInvoice purchase,
    {required DateTime now}) {
  switch (purchase.status) {
    case PurchaseInvoiceStatus.cancelled:
      return (text: 'Anulada', tone: PurchaseTone.gone);
    case PurchaseInvoiceStatus.draft:
      return (text: 'Borrador', tone: PurchaseTone.quiet);
    case PurchaseInvoiceStatus.sent:
      return (
        text: 'Enviada al proveedor, sin confirmar',
        tone: PurchaseTone.quiet
      );
    case PurchaseInvoiceStatus.confirmed:
    case PurchaseInvoiceStatus.received:
    case PurchaseInvoiceStatus.paid:
      break;
  }
  if (!purchaseOwes(purchase)) {
    return (text: 'Pagada', tone: PurchaseTone.plain);
  }
  final late = purchaseIsLate(purchase, now: now);
  if (purchase.paidAmount >= 1) {
    return (
      text: late ? 'Pagada en parte, vencida' : 'Pagada en parte',
      tone: late ? PurchaseTone.late : PurchaseTone.pending
    );
  }
  return late
      ? (text: 'Vencida', tone: PurchaseTone.late)
      : (text: 'Por pagar', tone: PurchaseTone.pending);
}

bool purchaseIsLate(PurchaseInvoice purchase, {required DateTime now}) =>
    purchaseOwes(purchase) && (purchase.dueDate?.isBefore(now) ?? false);

/// «Recibida», «Sin recibir», «Llegaron 8 de 12», «2 unidades por aclarar».
/// Nulo si todavía no hay caja que esperar, o si no se sabe.
({String text, PurchaseTone tone})? purchaseGoodsState(
    PurchaseInvoice purchase) {
  final arrivals =
      purchaseArrivals(purchase) ?? PurchaseReceiptFulfillment.none;
  return switch (purchaseGoods(purchase)) {
    PurchaseGoods.none || PurchaseGoods.unknown => null,
    PurchaseGoods.waiting => (text: 'Sin recibir', tone: PurchaseTone.pending),
    PurchaseGoods.partial => (
        text: 'Llegaron ${arrivals.acceptedQuantity} de '
            '${arrivals.expectedQuantity}',
        tone: PurchaseTone.pending
      ),
    PurchaseGoods.disputed => (
        text: '${purchaseUnits(arrivals.unresolvedDifferenceQuantity)} '
            'por aclarar',
        tone: PurchaseTone.pending
      ),
    PurchaseGoods.complete => (text: 'Recibida', tone: PurchaseTone.plain),
    PurchaseGoods.closedShort => (
        text: 'Recibida: ${arrivals.acceptedQuantity} de '
            '${arrivals.expectedQuantity}',
        tone: PurchaseTone.plain
      ),
  };
}

String purchaseUnits(int count) => count == 1 ? '1 unidad' : '$count unidades';

/// Lo que no es normal, para su fila. Una pagada y recibida no lleva marca.
List<({String text, PurchaseTone tone})> purchaseMarks(PurchaseInvoice purchase,
    {required DateTime now}) {
  final arrivals =
      purchaseArrivals(purchase) ?? PurchaseReceiptFulfillment.none;
  final late = purchaseIsLate(purchase, now: now);
  return [
    ...switch (purchase.status) {
      PurchaseInvoiceStatus.draft => [
          (text: 'Borrador', tone: PurchaseTone.quiet)
        ],
      PurchaseInvoiceStatus.sent => [
          (text: 'Enviada', tone: PurchaseTone.quiet)
        ],
      PurchaseInvoiceStatus.cancelled => [
          (text: 'Anulada', tone: PurchaseTone.quiet)
        ],
      _ => const [],
    },
    if (purchaseOwes(purchase))
      (
        text: [
          late ? 'Vencida' : 'Por pagar',
          // Si se debe entera, el total ya está en la fila.
          if ((purchase.total - purchase.owed).abs() >= 1)
            jobStepMoney(purchase.owed),
        ].join(' '),
        tone: late ? PurchaseTone.late : PurchaseTone.pending
      ),
    ...switch (purchaseGoods(purchase)) {
      PurchaseGoods.waiting => [
          (text: 'Sin recibir', tone: PurchaseTone.pending)
        ],
      PurchaseGoods.partial => [
          (
            text: 'Faltan ${arrivals.remainingQuantity}',
            tone: PurchaseTone.pending
          )
        ],
      PurchaseGoods.disputed => [
          (
            text: '${arrivals.unresolvedDifferenceQuantity} por aclarar',
            tone: PurchaseTone.pending
          )
        ],
      _ => const [],
    },
    if (purchase.supplierCreditBalance >= 1)
      (
        text: 'Nos debe ${jobStepMoney(purchase.supplierCreditBalance)}',
        tone: PurchaseTone.quiet
      ),
  ];
}

/// La boleta y el ticket se dicen; la factura es lo normal.
String purchaseDocumentName(PurchaseInvoice purchase) {
  final label = purchase.sourceDocumentKindLabel?.trim() ?? '';
  if (purchase.sourceDocumentKind == PurchaseSourceDocumentKind.defaultCode) {
    return 'Factura';
  }
  return label.isEmpty ? 'Documento' : label;
}

String purchaseSupplier(PurchaseInvoice purchase) {
  final name = purchase.supplierName?.trim() ?? '';
  return name.isEmpty ? 'Sin proveedor' : name;
}

// ───────────── Qué trajo ─────────────

final _blanks = RegExp(r'\s+');

/// Leído de una factura, un nombre trae a veces un salto de línea adentro.
String purchaseItemName(PurchaseInvoiceItem item) {
  for (final text in [item.productName, item.description]) {
    final name = text?.replaceAll(_blanks, ' ').trim() ?? '';
    if (name.isNotEmpty) return name;
  }
  return 'Sin nombre';
}

String purchaseQuantity(double quantity) => quantity % 1 == 0
    ? '${quantity.round()}'
    : quantity.toStringAsFixed(2).replaceAll('.', ',');

/// Lo que costó cada una, con el descuento de su línea.
double purchaseUnitCost(PurchaseInvoiceItem item) =>
    item.quantity > 0 ? item.netAmountClamped / item.quantity : item.unitCost;

typedef _Word = ({String text, bool isCode, RowSearch search});

/// Lo que se busca en una compra: de quién es, su número, quién la trajo y, línea
/// por línea, qué venía. Las palabras tienen que calzar en una misma línea:
/// «cámara 29» no es una compra con una cámara 26 y un neumático 29.
///
/// Un número corto es una medida, no un pedazo de otro: «29» no es la factura
/// 41297 ni un código de barras. Un número largo o un código calza por cualquier
/// parte, y uno corto, solo, por cómo empieza la factura.
class PurchaseSearch {
  PurchaseSearch(String text)
      : _words = [
          for (final word in foldSearchText(text).split(_blanks))
            if (word.isNotEmpty)
              (
                text: word.replaceAll(_around, ''),
                isCode: _isCode.hasMatch(word),
                search: RowSearch(word),
              ),
        ];

  final List<_Word> _words;

  bool get isEmpty => _words.isEmpty;

  /// Cuatro cifras, o cuatro letras y cifras con alguna letra.
  static final _isCode = RegExp(r'^(?:(?:[^0-9]*[0-9]){4}|(?=.*[a-z]).{4,}$)');
  static final _around =
      RegExp(r'^[^\p{L}\p{N}]+|[^\p{L}\p{N}]+$', unicode: true);

  bool _isIn(List<String?> names, List<String?> codes) => _words.every((word) =>
      word.search.matches(names) ||
      (word.isCode && word.search.matches(codes)));

  static List<String?> _names(PurchaseInvoice purchase) =>
      [purchase.supplierName, ...?purchase.transportCarriers];

  static List<String?> _numbers(PurchaseInvoice purchase) => [
        purchase.invoiceNumber,
        purchase.supplierInvoiceNumber,
        purchase.reference,
      ];

  bool _isPaper(PurchaseInvoice purchase) {
    final numbers = _numbers(purchase);
    if (_isIn(_names(purchase), [...numbers, purchase.supplierRut])) {
      return true;
    }
    final only = _words.length == 1 ? _words.single.text : '';
    return only.isNotEmpty &&
        numbers.any((number) => foldSearchText(number).startsWith(only));
  }

  /// Las líneas por las que se encontró. Vacío si fue por el proveedor o el
  /// número.
  List<PurchaseInvoiceItem> found(PurchaseInvoice purchase) {
    if (isEmpty || _isPaper(purchase)) return const [];
    final names = _names(purchase), numbers = _numbers(purchase);
    return [
      for (final item in purchase.items)
        if (_isIn([...names, item.productName, item.description],
            [...numbers, item.productSku]))
          item,
    ];
  }

  bool matches(PurchaseInvoice purchase) =>
      isEmpty || _isPaper(purchase) || found(purchase).isNotEmpty;

  /// Un pedido que llegó o que viene: de quién es, y su número.
  bool matchesOrder(String supplier, String? number) =>
      isEmpty || _isIn([supplier], [number]);
}

/// «Piñón de 8 v» y «y 3 más», aparte para que un nombre largo no se lo coma. Si
/// se buscó por algo que traía, eso y cuántas, y a cuánto salió cada una:
/// «12 × Cámara 29», «$2.230».
({String text, String more, String? cost}) purchaseContents(
    PurchaseInvoice purchase,
    {List<PurchaseInvoiceItem> found = const []}) {
  String more(int count) => count > 1 ? 'y ${count - 1} más' : '';
  if (found.isNotEmpty) {
    final first = found.first;
    return (
      text: '${purchaseQuantity(first.quantity)} × ${purchaseItemName(first)}',
      more: more(found.length),
      cost: jobStepMoney(purchaseUnitCost(first)),
    );
  }
  final items = purchase.items;
  return (
    text: items.isEmpty ? '' : purchaseItemName(items.first),
    more: more(items.length),
    cost: null
  );
}

/// A cuánto se compró lo mismo la vez anterior, si cambió: por producto. Con y sin
/// IVA no se comparan, porque uno viene neto y el otro no.
Map<String, double> purchaseCostsBefore(
    PurchaseInvoice purchase, Iterable<PurchaseInvoice> all) {
  final before = [
    for (final other in all)
      if (other.id != purchase.id &&
          _posted(other) &&
          other.date.isBefore(purchase.date) &&
          (other.ivaAmount > 0) == (purchase.ivaAmount > 0))
        other,
  ]..sort((a, b) => b.date.compareTo(a.date));
  final costs = <String, double>{};
  for (final item in purchase.items) {
    if (item.productId.isEmpty || costs.containsKey(item.productId)) continue;
    final now = purchaseUnitCost(item);
    search:
    for (final other in before) {
      for (final line in other.items) {
        if (line.productId != item.productId || line.quantity <= 0) continue;
        final then = purchaseUnitCost(line);
        // Menos de 2 % es redondeo o un descuento chico.
        if (then > 0 && now > 0 && (now - then).abs() / then >= .02) {
          costs[item.productId] = then;
        }
        break search;
      }
    }
  }
  return costs;
}

// ───────────── La lista ─────────────

enum PurchaseFilter {
  /// Lo que hay que resolver. Lo que falta por llegar no: sólo se espera, y va
  /// arriba de la lista.
  pending,
  receive,
  resolve,
  pay,
  inFavor,
  noTransport,
  draft,
  cancelled;

  /// Cómo se llama en «⋯» y en su filtro puesto.
  String get label => switch (this) {
        pending => 'Pendientes',
        receive => 'Sin recibir',
        resolve => 'Por aclarar',
        pay => 'Por pagar',
        inFavor => 'Nos deben',
        noTransport => 'Sin transporte',
        draft => 'Borradores',
        cancelled => 'Anuladas',
      };

  bool matches(PurchaseInvoice purchase) => switch (this) {
        pending => resolve.matches(purchase) || pay.matches(purchase),
        receive => const {PurchaseGoods.waiting, PurchaseGoods.partial}
            .contains(purchaseGoods(purchase)),
        resolve => purchaseGoods(purchase) == PurchaseGoods.disputed,
        pay => purchaseOwes(purchase),
        inFavor => purchase.supplierCreditBalance >= 1,
        noTransport => purchaseLacksTransport(purchase),
        draft => purchase.status == PurchaseInvoiceStatus.draft,
        cancelled => purchase.status == PurchaseInvoiceStatus.cancelled,
      };
}

/// Ya es una compra y no tiene ni el gasto de su despacho ni un flete adentro. Una
/// fila que no vino de la lista no se cuenta.
bool purchaseLacksTransport(PurchaseInvoice purchase) =>
    _posted(purchase) &&
    (purchase.transportCarriers?.isEmpty ?? false) &&
    purchase.freightInInvoice != true;

/// Quién la trajo: «Transportes del Sur», «En la factura» o nada.
String purchaseTransport(PurchaseInvoice purchase) {
  final carriers = purchase.transportCarriers ?? const [];
  if (carriers.isNotEmpty) return carriers.join(' · ');
  return purchase.freightInInvoice == true ? 'En la factura' : '';
}

enum PurchaseSort {
  newest('Más nuevas primero'),
  biggest('Mayor monto primero'),
  supplier('Por proveedor');

  const PurchaseSort(this.label);
  final String label;
}

/// Un mes de compras: lo que suma y cuántas son. Un borrador, una enviada y una
/// anulada se ven y no suman.
class PurchaseMonth {
  const PurchaseMonth(
      {required this.month, required this.count, required this.total});

  final DateTime month;
  final int count;
  final double total;
}

/// La lista ya filtrada, ordenada y con sus meses.
class PurchaseList {
  const PurchaseList._({
    required this.rows,
    required this.months,
    required this.counts,
    required this.all,
    required this.byMonth,
    required this.before,
    required this.coming,
  });

  final List<PurchaseInvoice> rows;

  /// Anotadas al pagarlas, a veces semanas antes de que llegue su caja. La que más
  /// espera, primero.
  final List<PurchaseInvoice> coming;
  final Map<DateTime, PurchaseMonth> months;

  /// Cuántas hay de cada una, de todas y no de lo filtrado.
  final Map<PurchaseFilter, int> counts;
  final int all;

  /// Va por mes con su total. Con otro orden o buscando, un total no diría lo que
  /// parece.
  final bool byMonth;

  /// Lo que iba el mes pasado a esta altura. Nulo si ya iba entero: es el total
  /// que se lee justo debajo.
  final double? before;

  static DateTime monthOf(DateTime date) {
    final day = shopTime(date);
    return DateTime(day.year, day.month);
  }

  static PurchaseList of(
    Iterable<PurchaseInvoice> all, {
    required DateTime now,
    String search = '',
    PurchaseFilter? filter,
    PurchaseSort sort = PurchaseSort.newest,
  }) {
    final words = PurchaseSearch(search);
    final rows = [
      for (final purchase in all)
        if ((filter?.matches(purchase) ?? true) && words.matches(purchase))
          purchase,
    ];
    int newest(PurchaseInvoice a, PurchaseInvoice b) =>
        b.date.compareTo(a.date);
    rows.sort(switch (sort) {
      PurchaseSort.newest => newest,
      PurchaseSort.biggest => (a, b) => b.total.compareTo(a.total),
      PurchaseSort.supplier => (a, b) {
          final name = foldSearchText(purchaseSupplier(a))
              .compareTo(foldSearchText(purchaseSupplier(b)));
          return name == 0 ? newest(a, b) : name;
        },
    });
    final sums = <DateTime, ({int count, double total})>{};
    for (final purchase in all) {
      if (!_posted(purchase)) continue;
      final month = monthOf(purchase.date);
      final sum = sums[month] ?? (count: 0, total: 0.0);
      sums[month] = (count: sum.count + 1, total: sum.total + purchase.total);
    }
    final today = shopTime(now);
    final last = DateTime(today.year, today.month - 1);
    var before = 0.0;
    for (final purchase in all) {
      if (_posted(purchase) &&
          monthOf(purchase.date) == last &&
          shopTime(purchase.date).day <= today.day) {
        before += purchase.total;
      }
    }
    return PurchaseList._(
      rows: rows,
      months: {
        for (final MapEntry(key: month, value: sum) in sums.entries)
          month:
              PurchaseMonth(month: month, count: sum.count, total: sum.total),
      },
      counts: {
        for (final filter in PurchaseFilter.values)
          filter: all.where(filter.matches).length,
      },
      all: all.length,
      byMonth: sort == PurchaseSort.newest && filter == null && words.isEmpty,
      before:
          before > 0 && (sums[last]!.total - before).abs() >= 1 ? before : null,
      coming: all.where(PurchaseFilter.receive.matches).toList()
        ..sort((a, b) => a.date.compareTo(b.date)),
    );
  }

  /// Lo que hay que resolver, con su nombre si es una sola clase: «1 por pagar».
  ({String text, PurchaseFilter filter})? get pending {
    final kinds = [
      for (final filter in const [PurchaseFilter.resolve, PurchaseFilter.pay])
        if (counts[filter]! > 0) filter,
    ];
    if (kinds.isEmpty) return null;
    if (kinds.length > 1) {
      return (
        text: '${counts[PurchaseFilter.pending]} pendientes',
        filter: PurchaseFilter.pending
      );
    }
    final only = kinds.single;
    return (
      text: '${counts[only]} ${only.label.toLowerCase()}',
      filter: only,
    );
  }
}
