import 'package:flutter/foundation.dart';

import '../../../shared/models/record_change.dart';
import '../../../shared/utils/row_search.dart' show foldSearchText;
import '../../accounting/models/cash_ahead.dart' show CashBill;
import '../../accounting/models/month_review.dart' show MonthMark;
import '../../bikeshop/models/job_next_step.dart';
import '../../bikeshop/models/job_parts.dart' show JobPart;
import '../../bikeshop/models/shop_manual.dart';
import '../../bikeshop/services/chat_review_service.dart' show ChatReviewLine;
import '../../inventory/models/stock_count.dart' show StockCountGroup;
import '../../purchases/models/ali_sale.dart';
import '../../purchases/models/stock_need.dart' show StockNeedState;
import '../../tasks/models/today_handoff.dart';
import 'agent_today_return.dart';
import 'agent_today_weight.dart';
import 'today_claude.dart';
import 'week_review.dart';

export 'agent_today_return.dart';
export 'agent_today_weight.dart';

// «Hoy» (`agent_today_v1`, 20261216150000): lo que toca hacer en el taller,
// en orden. La base lo calcula con reglas al leerlo, sin llamar a un modelo;
// Claude aporta lo que leyó en los chats. Qué dice cada fila lo arma
// `agent_today_copy.dart`; qué hace cada botón, `agent_today_runner.dart`.

/// Qué tan pronto hay que releer por un aviso de otro equipo.
enum AgentTodaySignal {
  /// Mueve la lista de a poco: el catálogo, las facturas, un cliente.
  regular,

  /// Alguien hizo algo de la lista, o llegó algo nuevo: se ve en segundos.
  soon,

  /// Alguien abrió una fila o decidió algo de ella. Se pregunta sólo eso: la
  /// lista se relee si hubo una decisión.
  mark,

  /// Los pedidos web pueden cambiar el siguiente paso de inmediato.
  webOrder,
}

/// En qué parte del día va una cosa.
enum AgentTodayGroup {
  /// Lo que no espera.
  first('first'),

  /// Contabilidad tiene su propio grupo debajo de lo urgente. El servidor
  /// lo entrega como «calm» para que no intervenga en el cierre del día.
  bank('bank'),

  /// Quién viene, o puede venir, a buscar lo suyo.
  pickup('pickup'),

  /// Lo que está en el taller, en el orden en que conviene tomarlo.
  workshop('workshop'),

  /// Sin apuro.
  calm('calm'),

  /// Cajas que vienen de los proveedores.
  coming('coming');

  const AgentTodayGroup(this.code);

  final String code;

  static AgentTodayGroup? fromCode(Object? code) {
    for (final group in values) {
      if (group.code == code) return group;
    }
    return null;
  }
}

enum AgentTodayKind {
  /// Un proveedor pidió el total de un pedido y nadie le mandó el comprobante.
  orderPay('order_pay'),

  /// Después de que pidió la plata salió una imagen por su chat: puede ser el
  /// comprobante, y nadie anotó la transferencia (20261231042000).
  orderNote('order_note'),

  /// El cliente acordó en el chat algo que el trabajo no tiene.
  jobLines('job_lines'),
  jobReply('job_reply'),
  chatReply('chat_reply'),
  notDelivered('not_delivered'),
  jobQuote('job_quote'),
  jobPickup('job_pickup'),

  /// Quien quedó de venir y no es por un trabajo que ya está en la lista.
  visit('visit'),
  jobWorkshop('job_workshop'),
  jobDiagnose('job_diagnose'),
  jobUnclaimed('job_unclaimed'),
  jobPaused('job_paused'),
  jobNoAnswer('job_no_answer'),
  jobOpenQuote('job_open_quote'),

  /// Lo que Claude leyó y no cuelga de un trabajo activo.
  ask('ask'),
  orderEnter('order_enter'),
  orderComing('order_coming'),

  /// El repuesto que le falta a un trabajo y nadie ha pedido.
  partBuy('part_buy'),

  /// Un trabajo en REPUESTOS que no dice cuál espera.
  partWhich('part_which'),
  webStock('web_stock'),
  webTransfer('web_transfer'),
  webReceipt('web_receipt'),
  webPrepare('web_prepare'),
  webPickup('web_pickup'),
  webQuote('web_quote'),
  task('task'),
  tasksOld('tasks_old'),

  /// Lo que el manual propone para hoy: va en su propia parte
  /// ([AgentToday.manual]), no entre las cosas por hacer.
  questions('questions'),

  /// Insumos que el ERP no descuenta: se miran una vez por semana.
  stockCheck('stock_check'),

  /// Lo que se está acabando, antes de prometerlo.
  stockShort('stock_short'),

  /// Lo que falta pedir a los proveedores.
  stockBuy('stock_buy'),

  /// Precios de servicios propuestos, para quien los decide.
  priceReview('price_review'),

  /// La semana que terminó contra lo normal, para quien manda.
  weekReview('week_review'),

  /// Alguien del equipo sigue un día entero en una versión anterior.
  appBehind('app_behind'),

  /// Contar la caja: a la semana del último conteo, desde la mañana.
  cashCount('cash_count'),

  /// Contar un grupo de la bodega: uno por día.
  stockCount('stock_count'),

  /// Un flete que se pagó al recibir y nadie anotó.
  freightPay('freight_pay'),

  /// Un pago que vence en estos días: el IVA, el arriendo, uno agregado.
  billDue('bill_due'),

  /// Uno que venció y no aparece pagado en ninguna parte.
  billUnclear('bill_unclear'),

  /// El mes que cerró: cuánto quedó.
  monthReview('month_review'),

  bankClosed('bank_closed'),
  bankQuestion('bank_question'),
  bankUnread('bank_unread'),
  bankCommission('bank_commission'),

  /// Lo anotó un aviso del banco y la cartola de ese día no lo trae.
  bankMissing('bank_missing'),

  /// Un banco avisó la transferencia de un cliente y nadie ha dicho de qué venta
  /// es (20261231420000). La contesta quien cobra.
  transferIn('transfer_in'),

  /// Una parte de la lista que no se pudo leer.
  sourceDown('source_down');

  const AgentTodayKind(this.code);

  final String code;

  bool get isPendingTransfer =>
      this == webStock || this == webTransfer || this == webReceipt;

  bool get isBank =>
      this == bankClosed ||
      this == bankQuestion ||
      this == bankUnread ||
      this == bankCommission ||
      this == bankMissing;

  static AgentTodayKind? fromCode(Object? code) {
    for (final kind in values) {
      if (kind.code == code) return kind;
    }
    return null;
  }
}

/// Lo que una persona hace con una fila (`agent_today_mark_v1`).
enum AgentTodayDecision {
  /// Usó su botón. No la saca: sale sola cuando la cosa cambia.
  acted('acted'),

  /// La abrió. Los demás ven quién la tiene por un rato; no decide nada.
  opened('opened'),
  done('done'),

  /// Hasta que abra el próximo día.
  later('later'),
  dismissed('dismissed'),

  /// Deshace «Después», «Ya está» o «No corresponde».
  back('back');

  const AgentTodayDecision(this.code);

  final String code;

  bool get hidesItem => this == done || this == later || this == dismissed;
}

@immutable
class AgentTodayJob {
  const AgentTodayJob({
    required this.id,
    this.number,
    this.bike,
    this.stage,
    this.status,
    this.statusName,
    this.step,
    this.total = 0,
    this.balance = 0,
    this.deadline,
    this.since,
  });

  final String id;
  final String? number;
  final String? bike;
  final String? stage;
  final String? status;

  /// Como se llama el estado en la tabla de este taller.
  final String? statusName;
  final JobStepCode? step;
  final double total;
  final double balance;
  final DateTime? deadline;

  /// Desde cuándo está como está.
  final DateTime? since;

  static AgentTodayJob? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = _text(raw['id']);
    if (id == null) return null;
    return AgentTodayJob(
      id: id,
      number: _text(raw['number']),
      bike: _text(raw['bike']),
      stage: _text(raw['stage']),
      status: _text(raw['status'])?.toUpperCase(),
      statusName: _text(raw['status_name']),
      step: JobStepCode.fromCode(raw['step']),
      total: _number(raw['total']) ?? 0,
      balance: _number(raw['balance']) ?? 0,
      deadline: _instant(raw['deadline']),
      since: _instant(raw['since']),
    );
  }
}

enum AgentTodayVisitPurpose {
  pickup('pickup'),
  dropoff('dropoff'),
  other('other');

  const AgentTodayVisitPurpose(this.code);

  final String code;

  static AgentTodayVisitPurpose fromCode(Object? code) => values.firstWhere(
        (purpose) => purpose.code == code,
        orElse: () => AgentTodayVisitPurpose.other,
      );
}

/// Cuándo dijo el cliente que viene.
@immutable
class AgentTodayVisit {
  const AgentTodayVisit({
    required this.from,
    required this.to,
    required this.purpose,
    this.said,
    this.saidAt,
  });

  final DateTime from;
  final DateTime to;
  final AgentTodayVisitPurpose purpose;

  /// Con qué palabras, y cuándo.
  final String? said;
  final DateTime? saidAt;

  /// Dijo una hora, o una franja corta: se puede esperar.
  bool get isPrecise => to.difference(from) <= const Duration(minutes: 90);

  static AgentTodayVisit? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final from = _instant(raw['from']);
    final to = _instant(raw['to']);
    if (from == null || to == null) return null;
    return AgentTodayVisit(
      from: from,
      to: to,
      purpose: AgentTodayVisitPurpose.fromCode(raw['purpose']),
      said: _text(raw['said']),
      saidAt: _instant(raw['said_at']),
    );
  }
}

/// El mensaje que explica la fila: el último de la conversación, o el que
/// espera respuesta.
@immutable
class AgentTodayChat {
  const AgentTodayChat({
    required this.at,
    this.text,
    this.fromCustomer = false,
    this.channel,
    this.promised = false,
  });

  final DateTime at;
  final String? text;
  final bool fromCustomer;
  final String? channel;

  /// Claude le dijo, con el taller cerrado, que el equipo le respondería.
  final bool promised;

  static AgentTodayChat? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final at = _instant(raw['at']);
    if (at == null) return null;
    return AgentTodayChat(
      at: at,
      text: _text(raw['text']),
      fromCustomer: raw['from_customer'] == true,
      channel: _text(raw['channel']),
      promised: raw['promised'] == true,
    );
  }
}

/// Un mensaje del chat con sus palabras, su hora y quién lo escribió.
@immutable
class AgentTodayMessage {
  const AgentTodayMessage({
    required this.text,
    this.at,
    this.by,
    this.fromCustomer = false,
  });

  final String text;
  final DateTime? at;

  /// Quién del taller lo escribió. Nulo si fue el cliente o salió solo.
  final String? by;
  final bool fromCustomer;

  static AgentTodayMessage? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final text = _text(raw['text']);
    if (text == null) return null;
    return AgentTodayMessage(
      text: text,
      at: _instant(raw['at']),
      by: _text(raw['by']),
      fromCustomer: raw['from_customer'] == true,
    );
  }
}

/// Lo que Claude leyó en el chat y dejó listo.
@immutable
class AgentTodayAsk {
  const AgentTodayAsk({
    required this.id,
    this.at,
    this.title,
    this.detail,
    this.type,
    this.due,
    this.lines = const [],
    this.changes = const [],
    this.leaves = const [],
    this.agreed = false,
    this.totalAfter,
    this.messages = const [],
  });

  final String id;

  /// Cuándo se detectó el acuerdo, independiente del día prometido.
  final DateTime? at;
  final String? title;
  final String? detail;

  /// «adicional», «cambio», «ajustar», «pago», «estado» u «otra».
  final String? type;

  /// El día que se prometió, sin hora.
  final DateTime? due;
  final List<ChatReviewLine> lines;

  /// Líneas que el trabajo ya tiene y cambian de precio (20261217040000).
  final List<ChatReviewLine> changes;

  /// Lo que quedaría para después, cuando el presupuesto le pareció caro: como
  /// se le dice al cliente (20261217200000).
  final List<String> leaves;

  /// Ya dijo que sí a lo demás.
  final bool agreed;

  /// En cuánto queda el trabajo. Nulo si su total no es la suma de sus líneas:
  /// con un descuento, sumar daría una cifra que nadie cobra.
  final double? totalAfter;

  /// Los mensajes que sostienen la lectura, en orden: lo que ofreció el taller y
  /// lo que contestó el cliente (20261217060000).
  final List<AgentTodayMessage> messages;

  double get linesTotal => lines.fold(
        0,
        (sum, line) => sum + line.quantity * line.unitPrice,
      );

  /// Cuánto sube el trabajo: lo que se agrega, o la diferencia de lo que cambia
  /// de precio. Nulo si no hay líneas o no se sabe cuánto costaba una.
  double? get delta {
    if (lines.isNotEmpty) return linesTotal;
    if (changes.isEmpty) return null;
    var sum = 0.0;
    for (final change in changes) {
      final before = change.previousPrice;
      if (before == null) return null;
      sum += change.quantity * (change.unitPrice - before);
    }
    return sum;
  }

  static AgentTodayAsk? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = _text(raw['id']);
    if (id == null) return null;
    List<ChatReviewLine> parsed(Object? value) => [
          if (value is List)
            for (final entry in value)
              if (ChatReviewLine.fromMap(entry) case final line?) line,
        ];
    return AgentTodayAsk(
      id: id,
      at: _instant(raw['at']),
      title: _text(raw['title']),
      detail: _text(raw['detail']),
      type: _text(raw['type']),
      due: DateTime.tryParse(_text(raw['due']) ?? ''),
      lines: parsed(raw['lines']),
      changes: parsed(raw['changes']),
      leaves: [
        if (raw['leaves'] case final List list)
          for (final entry in list)
            if (entry is Map && _text(entry['name']) != null)
              _text(entry['name'])!,
      ],
      agreed: raw['agreed'] == true,
      totalAfter: _number(raw['total_after']),
      messages: [
        if (raw['messages'] case final List list)
          for (final entry in list)
            if (AgentTodayMessage.fromMap(entry) case final message?) message,
      ],
    );
  }
}

/// El chat va más adelante que la tabla: el taller escribió que terminó, o el
/// cliente que no lo hace, y el trabajo sigue donde estaba (20261217040000).
@immutable
class AgentTodaySaid {
  const AgentTodaySaid({
    required this.step,
    this.text,
    this.by,
    this.at,
    this.fromCustomer = false,
    this.after,
  });

  /// El paso que falta marcar en la tabla.
  final JobStepCode step;
  final String? text;

  /// Quién lo escribió, si fue del taller.
  final String? by;
  final DateTime? at;
  final bool fromCustomer;

  /// Lo último que escribió el cliente después de que Claude lo leyó: puede
  /// cambiarlo (20261231127000).
  final AgentTodayMessage? after;

  static AgentTodaySaid? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final step = JobStepCode.fromCode(raw['step']);
    if (step == null) return null;
    return AgentTodaySaid(
      step: step,
      text: _text(raw['text']),
      by: _text(raw['by']),
      at: _instant(raw['at']),
      fromCustomer: raw['from_customer'] == true,
      after: AgentTodayMessage.fromMap(raw['after']),
    );
  }
}

/// Una bici que salió de un trabajo con algo pedido y no está en ninguno: sigue en
/// el taller y la tabla no la muestra (20261220081507).
@immutable
class AgentTodayLooseBike {
  const AgentTodayLooseBike({
    required this.bikeId,
    required this.bike,
    this.leftAt,
    this.asks = const [],
    this.total,
    this.conversationId,
  });

  final String bikeId;
  final String bike;

  /// Cuándo salió del trabajo.
  final DateTime? leftAt;

  /// Lo que se le había ofrecido, o lo que pidió el cliente.
  final List<String> asks;

  /// Cuánto suma lo ofrecido. Nulo si nadie le puso precio.
  final double? total;
  final String? conversationId;

  static AgentTodayLooseBike? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final bikeId = _text(raw['bike_id']);
    final bike = _text(raw['bike']);
    if (bikeId == null || bike == null) return null;
    final total = _number(raw['total']);
    return AgentTodayLooseBike(
      bikeId: bikeId,
      bike: bike,
      leftAt: _instant(raw['left_at']),
      asks: [
        if (raw['asks'] case final List list)
          for (final entry in list)
            if (_text(entry) case final name?) name,
      ],
      total: total != null && total > 0 ? total : null,
      conversationId: _text(raw['conversation_id']),
    );
  }
}

/// Algo que le falta a la bicicleta.
@immutable
class AgentTodayPendingLine {
  const AgentTodayPendingLine({
    required this.name,
    this.quantity = 1,
    this.total,
    this.reason,
    this.detail,
    this.told = true,
  });

  final String name;
  final double quantity;

  /// Nulo en lo que pide el diagnóstico: no tiene precio hasta que alguien
  /// elige con qué se resuelve.
  final double? total;

  /// Lo que marcó el taller en el diagnóstico: `Gastada`.
  final String? reason;

  /// De qué lado: `Adelante y atrás`.
  final String? detail;

  /// Iba en el presupuesto. En falso, nadie se lo ofreció.
  final bool told;

  /// [asked]: lo pide el diagnóstico y nadie lo puso ni lo ofreció.
  static AgentTodayPendingLine? fromMap(Object? raw, {bool asked = false}) {
    if (raw is! Map) return null;
    final name = _text(raw['name']);
    if (name == null) return null;
    return AgentTodayPendingLine(
      name: name,
      // Los dos frenos ya los dice el detalle.
      quantity: asked ? 1 : _number(raw['quantity']) ?? 1,
      total: asked ? null : _number(raw['total']),
      reason: _text(raw['reason']),
      detail: _text(raw['detail']),
      told: !asked && raw['told'] != false,
    );
  }
}

/// Lo que le falta a la bicicleta: al retirarla, lo que quedó sin hacer
/// (20261217120000); antes, lo que pide el diagnóstico y el presupuesto no
/// trae (20261217160000). Lo que pide el diagnóstico va primero, y después lo
/// que tiene un motivo anotado.
@immutable
class AgentTodayPending {
  const AgentTodayPending(this.lines, {this.sentAt});

  final List<AgentTodayPendingLine> lines;

  /// El presupuesto salió así, sin eso.
  final DateTime? sentAt;

  double get total => lines.fold(0, (sum, line) => sum + (line.total ?? 0));

  /// Nada de esto se le ofreció.
  bool get untold => lines.every((line) => !line.told);

  static AgentTodayPending? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final lines = [
      if (raw['asks'] case final List list)
        for (final entry in list)
          if (AgentTodayPendingLine.fromMap(entry, asked: true)
              case final line?)
            line,
      if (raw['lines'] case final List list)
        for (final entry in list)
          if (AgentTodayPendingLine.fromMap(entry) case final line?) line,
    ];
    return lines.isEmpty
        ? null
        : AgentTodayPending(lines, sentAt: _instant(raw['sent']));
  }
}

/// Un pedido a un proveedor.
@immutable
class AgentTodayOrder {
  const AgentTodayOrder({
    required this.id,
    this.supplier,
    this.ref,
    this.state,
    this.orderedAt,
    this.shippedAt,
    this.arrivedAt,
    this.total,
    this.carrier,
    this.due,
    this.lines = 0,
    this.purchaseId,
    this.waiting = const [],
    this.on,
    this.lateDays = 0,
    this.supplierId,
    this.owes,
    this.asked = 0,
    this.lacks = 0,
  });

  final String id;
  final String? supplier;
  final String? ref;
  final String? state;
  final DateTime? orderedAt;
  final DateTime? shippedAt;
  final DateTime? arrivedAt;
  final double? total;
  final String? carrier;

  /// El flete que se paga al recibir.
  final double? due;
  final int lines;

  /// La compra, si ya está en el ERP.
  final String? purchaseId;

  /// De quién son los trabajos que esperan algo de ahí.
  final List<String> waiting;

  /// Cuándo debiera llegar, si alguien lo espera, y cuánto lleva atrasado.
  final DateTime? on;
  final int lateDays;

  /// De lo que hay que transferir: a quién, cuánto nos debe de antes y cuántas
  /// de las cosas pedidas no vienen (20261231040000).
  final String? supplierId;
  final double? owes;
  final int asked;
  final int lacks;

  static AgentTodayOrder? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = _text(raw['id']);
    if (id == null) return null;
    return AgentTodayOrder(
      id: id,
      supplier: _text(raw['supplier']),
      ref: _text(raw['ref']),
      state: _text(raw['state']),
      orderedAt: _instant(raw['ordered_at']),
      shippedAt: _instant(raw['shipped_at']),
      arrivedAt: _instant(raw['arrived_at']),
      total: _number(raw['total']),
      carrier: _text(raw['carrier']),
      due: _number(raw['due']),
      lines: _number(raw['lines'])?.toInt() ?? 0,
      purchaseId: _text(raw['purchase_id']),
      waiting: [
        if (raw['waiting'] case final List list)
          for (final entry in list)
            if (entry is Map)
              if (_text(entry['who']) ?? _text(entry['number']) case final who?)
                who,
      ],
      on: _day(raw['on']),
      lateDays: _number(raw['late_days'])?.round() ?? 0,
      supplierId: _text(raw['supplier_id']),
      owes: _number(raw['owes']),
      asked: _number(raw['asked'])?.round() ?? 0,
      lacks: _number(raw['lacks'])?.round() ?? 0,
    );
  }
}

/// Un equipo que se quedó en una versión anterior del programa.
@immutable
class AgentTodayApp {
  const AgentTodayApp({
    required this.userId,
    required this.person,
    required this.version,
    required this.latest,
    this.onPhone = false,
    this.since,
    this.waiting,
  });

  final String userId;
  final String person;

  /// Es el celular y no el computador de esa persona.
  final bool onPhone;
  final String version;
  final String latest;

  /// Desde cuándo hay una más nueva que la suya.
  final DateTime? since;

  /// Qué la detiene, si el equipo lo dijo (`AutoUpdateWait.code`).
  final String? waiting;

  static AgentTodayApp? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final userId = _text(raw['user_id']);
    final person = _text(raw['person']);
    final version = _text(raw['version']);
    final latest = _text(raw['latest']);
    if (userId == null || person == null || version == null || latest == null) {
      return null;
    }
    return AgentTodayApp(
      userId: userId,
      person: person,
      version: version,
      latest: latest,
      onPhone: raw['device'] == 'phone',
      since: _instant(raw['since']),
      waiting: _text(raw['waiting']),
    );
  }
}

/// La última vez que se contó la caja.
@immutable
class AgentTodayCash {
  const AgentTodayCash({
    required this.lastAt,
    required this.last,
    this.days,
    this.closing = false,
  });

  final DateTime lastAt;
  final double last;

  /// Los días que lleva sin contarse, si ya tocaba (20261230130000).
  final int? days;

  /// Falta poco para cerrar: ahí va antes que todo lo demás.
  final bool closing;

  static AgentTodayCash? fromMap(Object? raw, {bool closing = false}) {
    if (raw is! Map) return null;
    final at = _instant(raw['last_at']);
    final last = _number(raw['last']);
    if (at == null || last == null) return null;
    return AgentTodayCash(
      lastAt: at,
      last: last,
      days: _number(raw['days'])?.toInt(),
      closing: closing,
    );
  }
}

/// Un flete que el taller pagó en efectivo al recibir la caja: lo prueba la
/// factura de la empresa (`freight_to_record_internal`, 20261218008000).
@immutable
class AgentTodayFreight {
  const AgentTodayFreight({
    required this.order,
    required this.amount,
    this.carrier,
    this.supplier,
    this.receivedBy,
    this.at,
  });

  /// El número de la orden de flete.
  final String order;
  final double amount;
  final String? carrier;
  final String? supplier;
  final String? receivedBy;
  final DateTime? at;

  static AgentTodayFreight? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final order = _text(raw['order']);
    final amount = _number(raw['amount']);
    if (order == null || amount == null) return null;
    return AgentTodayFreight(
      order: order,
      amount: amount,
      carrier: _text(raw['carrier']),
      supplier: _text(raw['supplier']),
      receivedBy: _text(raw['received_by']),
      at: _instant(raw['at']),
    );
  }
}

/// La transferencia de un cliente que avisó un banco.
@immutable
class AgentTodayTransferIn {
  const AgentTodayTransferIn({
    required this.id,
    required this.amount,
    this.payer,
    this.words,
    this.at,
  });

  final String id;
  final double amount;
  final String? payer;

  /// De qué venta es, o por qué no se sabe.
  final String? words;
  final DateTime? at;

  static AgentTodayTransferIn? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = _text(raw['id']);
    final amount = _number(raw['amount']);
    if (id == null || amount == null) return null;
    return AgentTodayTransferIn(
      id: id,
      amount: amount,
      payer: _text(raw['payer']),
      words: _text(raw['words']),
      at: _instant(raw['at']),
    );
  }
}

/// El mes que cerró, con lo que había quedado el anterior.
@immutable
class AgentTodayMonth {
  const AgentTodayMonth({required this.mark, this.before});

  final MonthMark mark;
  final int? before;

  static AgentTodayMonth? fromMap(Object? raw) {
    final mark = MonthMark.fromMap(raw);
    if (mark == null || raw is! Map) return null;
    return AgentTodayMonth(
      mark: mark,
      before: _number(raw['before'])?.round(),
    );
  }
}

/// Un pedido de la tienda, o un precio que alguien pidió ahí.
@immutable
class AgentTodayWeb {
  const AgentTodayWeb({
    required this.id,
    this.number,
    this.delivery,
    this.city,
    this.total,
    this.at,
    this.lines = 0,
    this.what,
  });

  final String id;
  final String? number;

  /// Lo que hay que ir a buscar: «Cadena 9v + 2 × Cámara 29».
  final String? what;

  /// `pickup` o `shipping`.
  final String? delivery;
  final String? city;
  final double? total;
  final DateTime? at;
  final int lines;

  static AgentTodayWeb? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = _text(raw['id']);
    if (id == null) return null;
    return AgentTodayWeb(
      id: id,
      number: _text(raw['number']),
      what: _text(raw['what']),
      delivery: _text(raw['delivery']),
      city: _text(raw['city']),
      total: _number(raw['total']),
      at: _instant(raw['since']) ??
          _instant(raw['ready_at']) ??
          _instant(raw['paid_at']),
      lines: _number(raw['lines'])?.toInt() ?? 0,
    );
  }
}

@immutable
class AgentTodayTask {
  const AgentTodayTask({
    required this.id,
    required this.title,
    this.detail,
    this.due,
    this.version,
    this.mine = false,
    this.seenProof,
    this.seenAt,
    this.seenGone = false,
  });

  final String id;
  final String title;
  final String? detail;
  final DateTime? due;
  final int? version;
  final bool mine;

  /// El dato del ERP que muestra que ya está, y de cuándo es. La escribió una
  /// persona, así que Claude no la cierra (20261217050000).
  final String? seenProof;
  final DateTime? seenAt;

  /// No se hizo: ya no corresponde.
  final bool seenGone;

  static AgentTodayTask? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = _text(raw['id']);
    final title = _text(raw['title']);
    if (id == null || title == null) return null;
    final seen = raw['seen'];
    return AgentTodayTask(
      id: id,
      title: title,
      detail: _text(raw['detail']),
      due: _instant(raw['due']),
      version: _number(raw['version'])?.toInt(),
      mine: raw['mine'] == true,
      seenProof: seen is Map ? _text(seen['proof']) : null,
      seenAt: seen is Map ? _instant(seen['at']) : null,
      seenGone: seen is Map && seen['verdict'] == 'gone',
    );
  }
}

/// Algo que no puede faltar (`stock_needs_now_internal`, 20261216190000).
@immutable
class AgentTodayNeed {
  const AgentTodayNeed({
    required this.key,
    required this.label,
    this.state = StockNeedState.ok,
    this.have = 0,
    this.coming = 0,
    this.suggest = 0,
    this.supplier,
  });

  final String key;
  final String label;
  final StockNeedState state;
  final int have;
  final int coming;
  final int suggest;
  final String? supplier;

  static AgentTodayNeed? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final key = _text(raw['key']);
    final label = _text(raw['label']);
    if (key == null || label == null) return null;
    return AgentTodayNeed(
      key: key,
      label: label,
      state: StockNeedState.fromCode(raw['state']),
      have: _number(raw['have'])?.toInt() ?? 0,
      coming: _number(raw['coming'])?.toInt() ?? 0,
      suggest: _number(raw['suggest'])?.toInt() ?? 0,
      supplier: _text(raw['supplier']),
    );
  }
}

/// El proveedor al que le toca pedido (20261229170000): pasó lo que suele pasar
/// entre una compra y la otra, o ya se juntó lo de siempre.
@immutable
class AgentTodayTurn {
  const AgentTodayTurn({
    required this.supplierId,
    required this.supplier,
    this.gone = 0,
    this.days,
    this.sale,
  });

  final String supplierId;
  final String supplier;

  /// Cuántas de las que siempre se usan ya no quedan.
  final int gone;

  /// Hace cuánto fue la última compra.
  final int? days;

  /// La campaña de cupones que está abierta, si se le compra con cupón.
  final AliSale? sale;

  static AgentTodayTurn? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = _text(raw['supplier_id']), name = _text(raw['supplier']);
    if (id == null || name == null) return null;
    return AgentTodayTurn(
      supplierId: id,
      supplier: name,
      gone: _number(raw['gone'])?.toInt() ?? 0,
      days: _number(raw['days'])?.toInt(),
      // Sólo llega mientras está abierta.
      sale: raw['sale'] is Map
          ? AliSale.fromMap({...raw['sale'] as Map, 'open': true})
          : null,
    );
  }
}

/// Un intento de contacto que todavía hay que resolver.
@immutable
class AgentTodayDelivery {
  const AgentTodayDelivery({this.at, this.what, this.code, this.phone});

  final DateTime? at;
  final String? what;
  final int? code;
  final String? phone;

  static AgentTodayDelivery? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final phone = _text(raw['phone'])?.replaceAll(RegExp(r'[ ().-]'), '');
    return AgentTodayDelivery(
      at: _instant(raw['at']),
      what: _text(raw['what']),
      code: _number(raw['code'])?.toInt(),
      phone: phone != null && RegExp(r'^\+?[0-9]{7,15}$').hasMatch(phone)
          ? phone
          : null,
    );
  }
}

/// Una cosa por hacer.
@immutable
class AgentTodayItem {
  const AgentTodayItem({
    required this.key,
    required this.kind,
    required this.group,
    this.forOwner = false,
    this.job,
    this.customerId,
    this.customerName,
    this.isNamesake = false,
    this.conversationId,
    this.visit,
    this.chat,
    this.delivery,
    this.said,
    this.ask,
    this.pending,
    this.missing,
    this.loose,
    this.part,
    this.order,
    this.proofAt,
    this.web,
    this.task,
    this.beforeKeys = const [],
    this.afterKeys = const [],
    this.needs = const [],
    this.turn,
    this.manual,
    this.net,
    this.payable,
    this.gain,
    this.week,
    this.app,
    this.cash,
    this.freight,
    this.transferIn,
    this.bill,
    this.month,
    this.shelf,
    this.bank = const {},
    this.count = 0,
    this.since,
    this.source,
    this.weight,
    this.isTop = false,
    this.doing,
    this.doubt,
    this.same = const [],
    this.thing,
    this.assignee,
    this.ways = const [],
    this.wait,
    this.returned,
    this.leftBy,
    this.claude,
  });

  /// La identidad de la cosa en la base. Un mensaje más del mismo cliente es
  /// la misma; otro estado del trabajo, otra.
  final String key;
  final AgentTodayKind kind;
  final AgentTodayGroup group;

  /// Sólo del dueño (transferirle a un proveedor).
  final bool forOwner;
  final AgentTodayJob? job;
  final String? customerId;
  final String? customerName;

  /// Se llama igual que alguien del taller.
  final bool isNamesake;
  final String? conversationId;
  final AgentTodayVisit? visit;
  final AgentTodayChat? chat;
  final AgentTodayDelivery? delivery;
  final AgentTodaySaid? said;
  final AgentTodayAsk? ask;

  /// Lo que le falta a la bicicleta que se retira.
  final AgentTodayPending? pending;

  /// Lo que pide el diagnóstico de un trabajo en curso y nadie puso.
  final AgentTodayPending? missing;

  /// La bici que quedó sin trabajo. [job] es el que dejó.
  final AgentTodayLooseBike? loose;

  /// El repuesto que hay que pedir.
  final JobPart? part;
  final AgentTodayOrder? order;

  /// Cuándo salió la imagen que podría ser el comprobante de lo que pidió el
  /// proveedor ([AgentTodayKind.orderNote]).
  final DateTime? proofAt;
  final AgentTodayWeb? web;
  final AgentTodayTask? task;

  /// Las filas de este mismo trabajo: sus tareas, que se hacen antes que su
  /// paso (20261217040000), y lo demás que Claude leyó de él (20261217060000).
  /// Cada una está también en la lista; [AgentToday.cards] las junta.
  final List<String> beforeKeys;
  final List<String> afterKeys;

  /// Lo que falta, lo que se acaba o lo que hay que mirar.
  final List<AgentTodayNeed> needs;

  /// A quién le toca pedido, con su carro ya armado.
  final AgentTodayTurn? turn;

  /// La regla del manual que toca confirmar, o la pregunta.
  final ShopManualAsk? manual;

  /// Cuánto suma, neto, lo que falta pedir.
  final double? net;

  /// Lo que se paga por eso, como lo suma «Lo que no puede faltar». Nulo si a
  /// algo le falta el costo, o con una base anterior al 2026-12-28.
  final double? payable;

  /// Cuánto más entraría al mes con los precios propuestos.
  final double? gain;

  /// La semana que terminó.
  final WeekReview? week;
  final AgentTodayApp? app;
  final AgentTodayCash? cash;
  final AgentTodayFreight? freight;
  final AgentTodayTransferIn? transferIn;

  /// Un pago que viene, o uno que no aparece pagado.
  final CashBill? bill;
  final AgentTodayMonth? month;

  /// Lo que toca contar en la bodega.
  final StockCountGroup? shelf;

  /// Los campos públicos de la pregunta, con su versión y sus opciones.
  /// Se entregan intactos al mismo control que usa Conciliación.
  final Map<String, dynamic> bank;

  /// Cuántas junta la fila (tareas viejas).
  final int count;
  final DateTime? since;

  /// Qué parte de la lista no se pudo leer.
  final String? source;

  /// Cuánto pesa y por qué. Nulo con una base anterior o con el peso apagado.
  final AgentTodayWeight? weight;

  /// Una de las cinco primeras, para quien ya ve la lista por peso.
  final bool isTop;

  /// Otra persona la tiene abierta.
  final AgentTodayDoing? doing;

  /// Quizás ya está hecha: la fila lo pregunta.
  final AgentTodayDoubt? doubt;

  /// Las que son la misma cosa y quedaron dentro de ésta.
  final List<AgentTodaySame> same;

  /// Qué cosa es y qué hay que hacerle, aunque su llave cambie.
  final TodayThing? thing;

  /// Quién la tiene durante este turno, o el responsable de una tarea.
  final TodayHolder? assignee;

  /// Qué puede esperar para volver sola, lo más probable primero. Vacío mientras
  /// esté apagado.
  final List<AgentTodayWait> ways;

  /// Qué espera ahora, y qué pasó para que volviera.
  final AgentTodayWait? wait;
  final AgentTodayReturned? returned;

  /// De quién quedó: terminó su turno sin alcanzar a hacerla.
  final TodayHolder? leftBy;

  /// Lo que Claude tiene de ella, y en qué va.
  final TodayClaudeWork? claude;

  /// La llave de ésta y las de las que lleva dentro: lo que se decide de una
  /// vale para todas.
  List<String> get allKeys => [key, for (final other in same) other.key];

  /// Con su apellido si alguien del taller se llama igual: «Presupuesto para
  /// Vicente» se lee como algo que tiene que hacer él.
  String? get customerFirstName {
    final words = (customerName?.trim() ?? '').split(RegExp(r'\s+'));
    if (words.first.isEmpty) return null;
    if (!isNamesake) return words.first;
    return words.length > 1
        ? words.take(2).join(' ')
        : '${words.first} (cliente)';
  }

  static String _firstName(String? name) =>
      foldSearchText(name).trim().split(' ').first;

  /// [byWeight]: la base ya decidió la parte de cada una. [team]: los del
  /// taller.
  static AgentTodayItem? fromMap(
    Object? raw, {
    bool byWeight = false,
    Map<String, TodayClaudeWork>? claude,
    TodayTeam? team,
  }) {
    if (raw is! Map) return null;
    final key = _text(raw['key']);
    final kind = AgentTodayKind.fromCode(raw['kind']);
    final group = AgentTodayGroup.fromCode(raw['group']);
    // Una base más nueva puede traer cosas que esta versión no conoce.
    if (key == null || kind == null || group == null) return null;
    final cash = AgentTodayCash.fromMap(raw['cash'],
        closing: group == AgentTodayGroup.first);
    final customer = raw['customer'];
    final customerName = customer is Map ? _text(customer['name']) : null;
    final count = _number(raw['count'])?.toInt() ?? 0;
    final isManual = kind == AgentTodayKind.questions;
    final loose = AgentTodayLooseBike.fromMap(raw['loose']);
    List<String> keys(Object? value) => [
          if (value is List)
            for (final entry in value)
              if (entry is Map)
                if (_text(entry['key']) case final key?) key,
        ];
    return AgentTodayItem(
      key: key,
      kind: kind,
      // La caja que ya tocaba contar no espera: la base la manda «calm» para las
      // versiones que la pondrían de portada todo el día. Por peso, manda la base.
      group: kind.isBank
          ? AgentTodayGroup.bank
          : !byWeight && cash?.days != null
              ? AgentTodayGroup.first
              : group,
      bank: kind.isBank ? Map<String, dynamic>.unmodifiable(raw) : const {},
      forOwner: raw['audience'] == 'owner',
      job: AgentTodayJob.fromMap(raw['job']),
      customerId: customer is Map ? _text(customer['id']) : null,
      customerName: customerName,
      isNamesake: customerName != null &&
          (team?.people ?? const <TodayPerson>[]).any(
              (person) => _firstName(person.name) == _firstName(customerName)),
      conversationId: _text(raw['conversation_id']) ?? loose?.conversationId,
      visit: AgentTodayVisit.fromMap(raw['visit']),
      chat: AgentTodayChat.fromMap(raw['chat']),
      delivery: AgentTodayDelivery.fromMap(raw['delivery']),
      said: AgentTodaySaid.fromMap(raw['said']),
      ask: isManual ? null : AgentTodayAsk.fromMap(raw['ask']),
      pending: AgentTodayPending.fromMap(raw['pending']),
      missing: AgentTodayPending.fromMap(raw['missing']),
      loose: loose,
      part: JobPart.fromMap(raw['part']),
      order: AgentTodayOrder.fromMap(raw['order']),
      proofAt: switch (raw['proof']) {
        final Map proof => _instant(proof['at']),
        _ => null,
      },
      web: AgentTodayWeb.fromMap(raw['web']),
      task: AgentTodayTask.fromMap(raw['task']),
      beforeKeys: keys(raw['tasks']),
      afterKeys: keys(raw['asks']),
      needs: [
        if (raw['needs'] case final List list)
          for (final entry in list)
            if (AgentTodayNeed.fromMap(entry) case final need?) need,
      ],
      turn: AgentTodayTurn.fromMap(raw['turn']),
      manual: isManual ? ShopManualAsk.fromMap(raw['ask'], left: count) : null,
      net: _number(raw['net']),
      payable: _number(raw['payable']),
      gain: _number(raw['gain']),
      week: WeekReview.fromMap(raw['week']),
      app: AgentTodayApp.fromMap(raw['app']),
      cash: cash,
      freight: AgentTodayFreight.fromMap(raw['freight']),
      transferIn: AgentTodayTransferIn.fromMap(raw['transfer']),
      bill: CashBill.fromMap(raw['bill']),
      month: AgentTodayMonth.fromMap(raw['month']),
      shelf: StockCountGroup.fromMap(raw['shelf']),
      count: count,
      since: _instant(raw['since']),
      source: _text(raw['source']),
      weight: AgentTodayWeight.fromMap(raw['weight']),
      isTop: raw['top'] == true,
      doing: AgentTodayDoing.fromMap(raw['doing']),
      doubt: AgentTodayDoubt.fromMap(raw['doubt']),
      same: [
        if (raw['same'] case final List list)
          for (final entry in list)
            if (AgentTodaySame.fromMap(entry) case final other?) other,
      ],
      thing: TodayThing.fromMap(raw['thing']),
      assignee: TodayHolder.fromMap(raw['assignee']),
      ways: AgentTodayWait.listFrom(raw['ways']),
      wait: AgentTodayWait.fromMap(raw['wait']),
      returned: AgentTodayReturned.fromMap(raw['returned']),
      leftBy: TodayHolder.fromMap(raw['left']),
      claude: claude?[key],
    );
  }
}

/// Una cosa por hacer como se dibuja: un trabajo es una sola tarjeta, con lo
/// demás que hay que hacer de él adentro (dueño, 2026-12-16).
@immutable
class AgentTodayCard {
  const AgentTodayCard(
    this.item, {
    this.before = const [],
    this.after = const [],
  });

  /// La fila del trabajo, o la cosa suelta.
  final AgentTodayItem item;

  /// Sus tareas: se hacen antes que el paso del trabajo, sin detenerlo.
  final List<AgentTodayItem> before;

  /// Lo demás que Claude leyó de él en el chat.
  final List<AgentTodayItem> after;

  String get key => item.key;
  AgentTodayGroup get group => item.group;

  /// Todo lo de la tarjeta, en el orden en que se hace.
  List<AgentTodayItem> get items => [...before, item, ...after];

  /// Dónde nombra [text] algo de la tarjeta: su folio, el proveedor o la
  /// persona. Nulo si no la nombra.
  int? citedAt(String text) {
    int? first;
    for (final item in items) {
      for (final name in [
        item.job?.number,
        item.web?.number,
        item.order?.ref,
        item.order?.supplier ?? item.turn?.supplier,
        item.customerFirstName,
      ]) {
        if (name == null || name.length < 3) continue;
        final at = text.indexOf(RegExp(
          '(?<![\\p{L}\\d])${RegExp.escape(name)}(?![\\p{L}\\d])',
          unicode: true,
        ));
        if (at >= 0 && (first == null || at < first)) first = at;
      }
    }
    return first;
  }
}

/// Algo que estaba hoy en la lista y ya se hizo.
@immutable
class AgentTodayDone {
  const AgentTodayDone({
    required this.key,
    required this.title,
    required this.at,
    this.kind,
    this.group,
    this.jobId,
    this.proof,
    this.proofAt,
    this.reopenId,
    this.actor,
    this.actedAt,
  });

  final String key;
  final String title;
  final DateTime at;
  final AgentTodayKind? kind;
  final AgentTodayGroup? group;
  final String? jobId;

  /// Con qué dato se dio por hecho solo, y de cuándo es (20261217020000).
  final String? proof;
  final DateTime? proofAt;

  /// Para volver a abrirlo si no estaba hecho (`agent_open_reopen_v1`).
  final String? reopenId;

  /// Quién lo hizo, y a qué hora (20261231190000). [at] es cuando salió de la
  /// lista.
  final ChangeActor? actor;
  final DateTime? actedAt;

  static AgentTodayDone? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final key = _text(raw['key']);
    final title = _text(raw['title']);
    final at = _instant(raw['at']);
    if (key == null || title == null || at == null) return null;
    return AgentTodayDone(
      key: key,
      title: title,
      at: at,
      kind: AgentTodayKind.fromCode(raw['kind']),
      group: AgentTodayGroup.fromCode(raw['group']),
      jobId: _text(raw['job_id']),
      proof: _text(raw['proof']),
      proofAt: _instant(raw['proof_at']),
      reopenId: _text(raw['reopen_id']),
      actor: ChangeActor.fromMap(raw['actor']),
      actedAt: _instant((raw['actor'] as Map?)?['at']),
    );
  }
}

/// Lo que se hizo solo en las últimas 24 horas: un aviso al cliente, una
/// respuesta de Claude con el taller cerrado, algo que registró en un chat.
@immutable
class AgentTodayEvent {
  const AgentTodayEvent({
    required this.what,
    required this.at,
    this.kind,
    this.customerName,
    this.title,
    this.text,
    this.jobId,
    this.conversationId,
    this.type,
    this.quote,
    this.undoId,
  });

  /// `notice`, `reply` o `chat`.
  final String what;
  final DateTime at;
  final String? kind;

  /// De lo que se registró en un chat: qué tipo de cosa fue, la frase que lo
  /// prueba y cómo se deshace (20261231120500).
  final String? type;
  final String? quote;
  final String? undoId;
  final String? customerName;
  final String? title;
  final String? text;
  final String? jobId;
  final String? conversationId;

  static AgentTodayEvent? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final what = _text(raw['what']);
    final at = _instant(raw['at']);
    if (what == null || at == null) return null;
    return AgentTodayEvent(
      what: what,
      at: at,
      kind: _text(raw['kind']),
      customerName: _text(raw['customer']),
      title: _text(raw['title']),
      text: _text(raw['text']),
      jobId: _text(raw['job_id']),
      conversationId: _text(raw['conversation_id']),
      type: _text(raw['type']),
      quote: _text(raw['quote']),
      undoId: _text(raw['undo_id']),
    );
  }

  /// Quién: Claude lo leyó o lo contestó; un aviso salió solo; y lo que movió
  /// una regla dice qué la movió.
  ChangeActor get actor => switch (what) {
        'reply' => const ChangeActor(
            kind: ChangeActorKind.claude,
            source: 'after_hours',
          ),
        'chat' when kind != 'move' => const ChangeActor(
            kind: ChangeActorKind.claude,
            source: 'chat',
          ),
        'chat' when type == 'approved' => const ChangeActor(
            kind: ChangeActorKind.system,
            source: 'rule',
            cause: ChangeActor(
              kind: ChangeActorKind.customer,
              source: 'whatsapp',
            ),
          ),
        _ => const ChangeActor(kind: ChangeActorKind.system, source: 'rule'),
      };
}

/// Las claves las elige la base. Dos trabajos pueden apuntar a la misma
/// conversación: se responde una sola vez y se aplazan todas sus claves.
@immutable
class AgentTodayClosing {
  const AgentTodayClosing({
    required this.closesAt,
    required this.nextDay,
    required this.nextOpensAt,
    required this.waiting,
    required this.other,
  });

  final DateTime closesAt;
  final DateTime? nextDay;
  final DateTime? nextOpensAt;
  final List<AgentTodayItem> waiting;
  final List<AgentTodayItem> other;

  bool get isEmpty => waiting.isEmpty && other.isEmpty;

  /// Una fila por chat, en orden de espera.
  List<AgentTodayItem> get conversations {
    final seen = <String>{};
    return [
      for (final row in waiting)
        if (seen.add(row.conversationId!)) row,
    ];
  }

  AgentTodayClosing without(String key) => AgentTodayClosing(
        closesAt: closesAt,
        nextDay: nextDay,
        nextOpensAt: nextOpensAt,
        waiting: [
          for (final item in waiting)
            if (item.key != key) item
        ],
        other: [
          for (final item in other)
            if (item.key != key) item
        ],
      );

  static AgentTodayClosing? fromMap(
    Object? raw,
    List<AgentTodayItem> items, {
    Map<String, TodayClaudeWork>? claude,
  }) {
    if (raw is! Map) return null;
    final closes = _instant(raw['closes_at']);
    if (closes == null) return null;
    final rows = {
      if (raw['extras'] case final List extras)
        for (final extra in extras)
          if (AgentTodayItem.fromMap(extra, claude: claude) case final item?)
            item.key: item,
      for (final item in items) item.key: item,
    };
    List<AgentTodayItem> read(String key) => [
          if (raw[key] case final List keys)
            for (final k in keys.toSet())
              if (rows[k] case final item?) item,
        ];
    final waiting = read('waiting_keys')
      ..removeWhere((r) => r.conversationId == null);
    DateTime stamp(AgentTodayItem row) => row.chat?.at ?? row.since ?? closes;
    waiting.sort((a, b) {
      final order = stamp(a).compareTo(stamp(b));
      return order != 0 ? order : a.key.compareTo(b.key);
    });
    final waitingKeys = waiting.map((r) => r.key).toSet();
    final next = _instant(raw['next_opens_at']);
    return AgentTodayClosing(
      closesAt: closes,
      nextDay: _day(raw['next_day']),
      nextOpensAt: next,
      waiting: waiting,
      other: read('other_keys')
        ..removeWhere((r) => waitingKeys.contains(r.key)),
    );
  }
}

/// Los pagos que la próxima cartola va a contestar: no se preguntan ni cuentan
/// en el número, y se pueden contestar a mano (`20261231020000`).
@immutable
class AgentTodayStatementWait {
  const AgentTodayStatementWait({required this.items, this.through});

  final List<AgentTodayItem> items;

  /// Hasta qué día llega la última cartola leída.
  final DateTime? through;

  int get total => items.fold(0, (sum, item) => sum + (item.bill?.amount ?? 0));

  AgentTodayStatementWait? without(String key) {
    final left = [
      for (final item in items)
        if (item.key != key) item
    ];
    return left.isEmpty
        ? null
        : AgentTodayStatementWait(items: left, through: through);
  }

  static AgentTodayStatementWait? fromMap(Object? raw) {
    if (raw is! Map || raw['items'] is! List) return null;
    final items = [
      for (final entry in raw['items'] as List)
        if (AgentTodayItem.fromMap(entry) case final item?)
          if (item.bill != null) item,
    ];
    if (items.isEmpty) return null;
    final day = _day(raw['through']);
    return AgentTodayStatementWait(
      items: items,
      // Como las fechas de [CashBill], para compararlas y escribirlas igual.
      through: day == null ? null : DateTime.utc(day.year, day.month, day.day),
    );
  }
}

/// Cuántas fotos quedan por sacar hoy, y cuántos productos con stock no tienen.
typedef AgentTodayPhotos = ({int left, int waiting});

/// El día, como lo leyó la base.
@immutable
class AgentToday {
  const AgentToday({
    required this.day,
    required this.readAt,
    this.isOwner = false,
    this.opensAt,
    this.closesAt,
    this.transferActive = false,
    this.byWeight = false,
    this.nextTransferAt,
    this.closing,
    this.quietUntil,
    this.busiest,
    this.items = const [],
    this.statement,
    this.later = 0,
    this.returns,
    this.done = const [],
    this.events = const [],
    this.team,
    this.hasClaude = false,
    this.photos,
  });

  /// El día del taller, sin hora.
  final DateTime day;
  final DateTime readAt;
  final bool isOwner;

  /// Nulos si hoy no abre.
  final DateTime? opensAt;
  final DateTime? closesAt;
  final AgentTodayClosing? closing;

  /// Próximo pedido por transferencia que cumple las 24 h, aunque aún no
  /// tenga una fila en la lista. Sólo la base evalúa si corresponde mostrarlo.
  final DateTime? nextTransferAt;
  final bool transferActive;

  /// La lista viene ordenada por lo que pesa cada cosa: las cinco primeras
  /// marcadas ([AgentTodayItem.isTop]) y cada una en su parte.
  final bool byWeight;

  /// Hasta qué hora casi no llega nadie, medido en las entregas del taller.
  final int? quietUntil;

  /// A qué hora se retira más.
  final int? busiest;
  final List<AgentTodayItem> items;

  /// Lo que espera la cartola, en una línea aparte. Nulo si no hay nada.
  final AgentTodayStatementWait? statement;

  /// Cuántas dejó el equipo para después.
  final int later;

  /// Las que se dejaron y vuelven solas, con lo que espera cada una. Nulo
  /// mientras esté apagado: ahí sólo se cuentan.
  final List<AgentTodayItem>? returns;
  final List<AgentTodayDone> done;
  final List<AgentTodayEvent> events;

  /// Quién está y quién sigue. Nulo mientras repartir esté apagado.
  final TodayTeam? team;

  /// Se le puede pasar algo a Claude.
  final bool hasClaude;

  /// Las fotos que le faltan a la tienda, para quien trabaja en el local
  /// (20261231610000). No son filas: van en una línea al final. Nulo si hoy ya se
  /// sacaron.
  final AgentTodayPhotos? photos;

  List<AgentTodayItem> of(AgentTodayGroup group) => [
        for (final item in items)
          if (item.group == group) item
      ];

  /// Lo del manual que toca ahora, de a una.
  ShopManualAsk? get manual {
    for (final item in items) {
      if (item.manual case final ask?) return ask;
    }
    return null;
  }

  // Las visitas cuya hora ya pasó pueden haber salido de la lista normal.
  // Una clave de cierre nueva participa también en el progreso y el número.
  Iterable<AgentTodayItem> get _visibleItems {
    final block = closing;
    if (block == null) return items;
    return {
      for (final row in [...items, ...block.waiting, ...block.other])
        row.key: row,
    }.values;
  }

  /// Todo lo que se puede abrir: también lo que sólo trae el cierre y lo que
  /// espera la cartola.
  Iterable<AgentTodayItem> get everything =>
      [..._visibleItems, ...?statement?.items, ...?returns];

  /// ¿Lo va a contestar la cartola? No se deja para después: ya espera.
  bool waitsStatement(String key) =>
      statement?.items.any((item) => item.key == key) ?? false;

  /// La lista como se dibuja. Una fila va dentro de la de su trabajo sólo si
  /// las dos están: al sacar una, lo que queda sigue a la vista. El manual no
  /// es algo por hacer: va aparte.
  List<AgentTodayCard> get cards => cardsFor(_visibleItems);

  /// Al separar una tarea para el cierre, su trabajo sigue en su lugar.
  /// Si se separa el trabajo sus otras tareas siguen como filas sueltas.
  List<AgentTodayCard> get afterClosingCards {
    final block = closing;
    if (block == null) return cards;
    final moved = {
      for (final row in [...block.waiting, ...block.other]) row.key
    };
    return cardsFor(items.where((row) => !moved.contains(row.key)));
  }

  static List<AgentTodayCard> cardsFor(Iterable<AgentTodayItem> items) {
    final byKey = {for (final item in items) item.key: item};
    final inside = {
      for (final item in items) ...item.beforeKeys,
      for (final item in items) ...item.afterKeys,
    };
    List<AgentTodayItem> rows(List<String> keys) => [
          for (final key in keys)
            if (byKey[key] case final row?) row,
        ];
    return [
      for (final item in items)
        if (!inside.contains(item.key) && item.kind != AgentTodayKind.questions)
          AgentTodayCard(
            item,
            before: rows(item.beforeKeys),
            after: rows(item.afterKeys),
          ),
    ];
  }

  List<AgentTodayCard> cardsOf(AgentTodayGroup group) => [
        for (final card in cards)
          if (card.group == group) card
      ];

  /// Las que esperan, cada trabajo una sola vez.
  List<AgentTodayCard> get returnCards => cardsFor(returns ?? const []);

  static bool _counts(AgentTodayGroup? group) =>
      group == AgentTodayGroup.first ||
      group == AgentTodayGroup.pickup ||
      group == AgentTodayGroup.workshop;

  /// Lo que queda del día. Lo «Con calma» y lo que viene en camino no cuentan:
  /// no terminarlos no deja el día a medias.
  int get remaining =>
      _visibleItems.where((item) => _counts(item.group)).length;

  int get doneCount => done.where((item) => _counts(item.group)).length;

  /// El número del ícono: lo que no espera, con cada trabajo una sola vez.
  int get urgent => cardsOf(AgentTodayGroup.first).length;

  AgentToday without(String key, {String? reconciledImport}) => AgentToday(
        day: day,
        readAt: readAt,
        isOwner: isOwner,
        opensAt: opensAt,
        closesAt: closesAt,
        closing: closing?.without(key),
        transferActive: transferActive,
        byWeight: byWeight,
        nextTransferAt: nextTransferAt,
        quietUntil: quietUntil,
        busiest: busiest,
        items: [
          for (final item in items)
            if (item.key != key)
              if (reconciledImport != null &&
                  item.kind == AgentTodayKind.bankClosed &&
                  item.bank['import_id'] == reconciledImport)
                _oneReconciled(item)
              else
                item,
        ],
        statement: statement?.without(key),
        later: later,
        returns: returns == null
            ? null
            : [
                for (final item in returns!)
                  if (item.key != key) item,
              ],
        done: done,
        events: events,
        team: team,
        hasClaude: hasClaude,
        photos: photos,
      );

  /// Sólo se adelanta el contador tras recibir el comprobante. Esperar una
  /// compra o una semana de Nómina no concilia el movimiento.
  static AgentTodayItem _oneReconciled(AgentTodayItem item) {
    final pending = _number(item.bank['pending'])?.toInt() ?? 0;
    if (pending <= 0) return item;
    final closed = item.bank['closed'];
    final people = closed is Map ? _number(closed['person'])?.toInt() ?? 0 : 0;
    return AgentTodayItem(
      key: item.key,
      kind: item.kind,
      group: item.group,
      forOwner: item.forOwner,
      bank: {
        ...item.bank,
        'pending': pending - 1,
        'closed': {if (closed is Map) ...closed, 'person': people + 1},
      },
    );
  }

  static AgentToday? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final day = DateTime.tryParse(_text(raw['day']) ?? '');
    final readAt = _instant(raw['now']);
    if (day == null || readAt == null) return null;
    final hours = raw['hours'];
    final rhythm = raw['rhythm'];
    List<T> list<T>(Object? value, T? Function(Object?) parse) => [
          if (value is List)
            for (final entry in value)
              if (parse(entry) case final T parsed) parsed,
        ];
    final byWeight = raw['by_weight'] == true;
    final claude = TodayClaudeWork.byKey(raw['taken']);
    final team = TodayTeam.fromMap(raw['team']);
    final items = list(
        raw['items'],
        (item) => AgentTodayItem.fromMap(item,
            byWeight: byWeight, claude: claude, team: team));
    return AgentToday(
      day: day,
      readAt: readAt,
      isOwner: raw['is_owner'] == true,
      transferActive: raw['transfer_active'] == true,
      byWeight: byWeight,
      nextTransferAt: _instant(raw['next_transfer_at']),
      opensAt: hours is Map ? _instant(hours['opens_at']) : null,
      closesAt: hours is Map ? _instant(hours['closes_at']) : null,
      quietUntil:
          rhythm is Map ? _number(rhythm['quiet_until'])?.toInt() : null,
      busiest: rhythm is Map ? _number(rhythm['busiest'])?.toInt() : null,
      items: items,
      closing: AgentTodayClosing.fromMap(raw['closing'], items, claude: claude),
      statement: AgentTodayStatementWait.fromMap(raw['waiting']),
      later: _number(raw['later'])?.toInt() ?? 0,
      returns: raw['returns'] is List
          ? list(
              raw['returns'],
              (item) =>
                  AgentTodayItem.fromMap(item, byWeight: byWeight, team: team))
          : null,
      done: list(raw['done'], AgentTodayDone.fromMap),
      events: list(raw['claude'], AgentTodayEvent.fromMap),
      team: team,
      hasClaude: claude != null,
      photos: switch (raw['photos']) {
        final Map photos when (_number(photos['left']) ?? 0) >= 1 => (
            left: _number(photos['left'])!.toInt(),
            waiting: _number(photos['waiting'])?.toInt() ?? 0,
          ),
        _ => null,
      },
    );
  }
}

String? _text(Object? value) {
  final text = value?.toString().trim();
  return text == null || text.isEmpty ? null : text;
}

double? _number(Object? value) =>
    value is num ? value.toDouble() : double.tryParse(value?.toString() ?? '');

DateTime? _instant(Object? value) =>
    DateTime.tryParse(value?.toString() ?? '')?.toUtc();

/// Una fecha sin hora es un día del taller: pasarla a UTC la corre al día
/// anterior en un equipo al este de Chile («llega el dom 20» por «lun 21»).
DateTime? _day(Object? value) => DateTime.tryParse(value?.toString() ?? '');
