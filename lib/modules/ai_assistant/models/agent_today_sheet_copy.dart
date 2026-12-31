import '../../../shared/utils/shop_time.dart';
import '../../bikeshop/models/job_next_step.dart'
    show JobStepCode, jobStepMoney;
import 'agent_today.dart';
import 'agent_today_copy.dart';
import 'agent_today_job_copy.dart';
import 'agent_today_pay_copy.dart';
import 'today_claude_copy.dart';

// Las opciones de una ficha de «Hoy»: para cuándo se deja y por qué no
// corresponde. Pocas, a la vista, y con palabras del taller.

/// La línea de una cosa como la dice la lista: antes de cerrar, algunas se dicen
/// distinto.
AgentTodayLine agentTodayShownLine(
  AgentTodayItem item,
  AgentToday? today, {
  required DateTime now,
}) {
  final closing = today?.closing;
  return agentTodayLine(
    item,
    now: now,
    closing: closing != null &&
        [...closing.waiting, ...closing.other]
            .any((row) => row.key == item.key),
  );
}

/// Tocar una fila abre su ficha si ahí hay algo que ayude a decidir y que la
/// fila no dice. Si no lo hay, hace lo de su botón, siempre que ése sólo abra
/// algo: lo que anota, manda o mueve se mira antes.
bool agentTodayTapOpensSheet(AgentTodayItem item, AgentTodayLine line) =>
    _saysMore(item) || !(line.primary?.action.onlyOpens ?? false);

bool _saysMore(AgentTodayItem item) =>
    AgentTodayJobView.of(item) != null ||
    agentTodayAnswersHere(item) ||
    agentTodayMessages(item).isNotEmpty ||
    agentTodayLack(item) != null ||
    item.ask?.detail != null ||
    item.task?.detail != null ||
    item.same.isNotEmpty ||
    item.week != null ||
    agentTodayAsksIfStands(item) ||
    item.kind == AgentTodayKind.stockCheck ||
    item.kind == AgentTodayKind.stockShort;

/// El encabezado de la ficha. A quién se le paga, o de quién es la bici, va solo
/// en su renglón: con el verbo adelante, su nombre se partía en el panel del
/// computador.
({String? over, String title}) agentTodaySheetHeading(
  AgentTodayItem item,
  AgentToday? today, {
  required DateTime now,
}) {
  if (todayClaudeHeading(item) case final heading?) return heading;
  if ((AgentTodayJobView.of(item), item.customerName?.trim())
      case (_?, final who?) when who.isNotEmpty) {
    return (
      over: item.kind == AgentTodayKind.jobQuote
          ? 'Presupuesto para'
          : agentTodayShownLine(item, today, now: now).label,
      title: who,
    );
  }
  if (agentTodayAnswersHere(item)) {
    return (
      over: 'Responder a',
      title: item.customerName?.trim() ?? 'Un cliente',
    );
  }
  if (agentTodayNotesBill(item) || agentTodayPaysWages(item)) {
    final line = agentTodayShownLine(item, today, now: now);
    return (
      over: line.label,
      // Dos semanas van juntas en la fila; la ficha paga una, la más vieja.
      title: agentTodayWagesTitle(item.bill!) ?? line.title,
    );
  }
  return switch ((item.kind, item.order?.supplier ?? item.turn?.supplier)) {
    (AgentTodayKind.orderPay, final supplier?) => (
        over: 'Transferir a',
        title: supplier
      ),
    (AgentTodayKind.orderNote, final supplier?) => (
        over: 'Transferencia a',
        title: supplier
      ),
    (AgentTodayKind.stockBuy, final supplier?) => (
        over: 'Pedir a',
        title: supplier
      ),
    _ => (over: null, title: agentTodayShownLine(item, today, now: now).title),
  };
}

/// El botón grande dice con cuánta plata sigue, y por dónde sale lo que se le
/// manda al cliente.
String agentTodaySheetActionLabel(
    AgentTodayItem item, AgentTodayButton button) {
  final owes = item.job?.balance ?? 0;
  return switch (button.step) {
    JobStepCode.collect when owes > 0 =>
      '${button.label} ${jobStepMoney(owes)}',
    JobStepCode.sendQuote ||
    JobStepCode.resendQuote =>
      '${button.label} por WhatsApp',
    _ => button.label,
  };
}

/// Por qué va donde va, con lo que la fila todavía no dice: «detiene 2
/// trabajos», «ya pagó». El puntaje no se muestra.
List<String> agentTodayReasons(
  AgentTodayItem item,
  AgentTodayLine line, {
  required DateTime now,
}) {
  final said = [
    line.title,
    line.label,
    for (final fact in line.facts) fact.text,
  ].join(' ').toLowerCase();
  return [
    for (final reason in item.weight?.why ?? const <AgentTodayReason>[])
      if (_reasonText(reason, now) case final text?)
        if (!said.contains(text) &&
            // La fila y la ficha ya dicen cuántos días lleva.
            !(reason.code == AgentTodayReasonCode.untouched &&
                agentTodayAsksIfStands(item)) &&
            !(reason.code == AgentTodayReasonCode.promised &&
                said.contains('prometi')) &&
            // «Llegó ayer · su bici está aquí desde ayer» es lo mismo dos veces.
            !(reason.code == AgentTodayReasonCode.inside &&
                said.contains(agentTodaySince(reason.at!, now: now)
                    .replaceFirst('desde ', ''))))
          text,
  ];
}

String? _reasonText(AgentTodayReason reason, DateTime now) {
  final number = reason.number?.round() ?? 0;
  final at = reason.at;
  return switch (reason.code) {
    AgentTodayReasonCode.blocks when number > 0 =>
      number == 1 ? 'detiene 1 trabajo' : 'detiene $number trabajos',
    AgentTodayReasonCode.paid => 'ya pagó',
    AgentTodayReasonCode.claim => 'es un reclamo',
    AgentTodayReasonCode.promised => 'se le prometió',
    AgentTodayReasonCode.inside when at != null =>
      'su bici está aquí ${agentTodaySince(at, now: now)}',
    AgentTodayReasonCode.late when at != null =>
      'ya no alcanza para ${agentTodayWhen(at, now: now)}',
    AgentTodayReasonCode.left => 'quedó de otro turno',
    AgentTodayReasonCode.untouched when number > 1 =>
      agentTodayStillText(number),
    // La hora, la plata y desde cuándo espera ya están en la fila; quién la
    // dejó, arriba.
    _ => null,
  };
}

/// Lleva días a la vista y nadie la ha tocado: quizás ya no va.
bool agentTodayAsksIfStands(AgentTodayItem item) =>
    item.doubt?.what == AgentTodayDoubtKind.stale;

/// Cuántos días lleva a la vista sin que nadie la abra ni la mueva.
String agentTodayStillText(int? days) =>
    days == null || days < 2 ? 'sin movimiento' : '$days días sin movimiento';

/// `Ana la abrió hace 2 min`: quien mira lo sabe antes de hacer lo mismo.
String agentTodayDoingText(AgentTodayDoing doing, {required DateTime now}) {
  final minutes = now.difference(doing.since).inMinutes;
  return '${doing.name ?? 'Alguien'} la abrió '
      '${minutes < 1 ? 'recién' : 'hace $minutes min'}';
}

/// Una hora para volver a mostrarla. Sin hora, vuelve cuando abra el próximo
/// día: eso lo sabe la base.
typedef AgentTodayLater = ({String label, String said, DateTime? until});

List<AgentTodayLater> agentTodayLaterOptions(
  AgentToday? today, {
  required DateTime now,
}) {
  final closes = today?.closesAt ?? today?.closing?.closesAt;
  final soon = now.add(const Duration(hours: 2));
  final week = shopTime(now).add(const Duration(days: 7));
  return [
    // Dos horas más ya no es hoy si el taller cierra antes.
    if (closes == null || soon.isBefore(closes))
      (label: 'En 2 horas', said: 'Vuelve en 2 horas', until: soon.toUtc()),
    (label: 'Próximo día', said: 'Para el próximo día', until: null),
    (
      label: 'En una semana',
      said: 'Vuelve en una semana',
      // Temprano, para que esté al abrir.
      until: shopClockToUtc(week.year, week.month, week.day, 8),
    ),
  ];
}

/// La cotización de un proveedor que no se va a comprar: además de salir de la
/// lista, se descarta en su chat.
const agentTodayNotBuying = 'No lo vamos a comprar';

/// Una cuenta que no hay que pagar: además de salir de la lista, deja de
/// contarse por pagar en «Disponible».
const agentTodayNotOwed = 'No se debe';

/// La imagen que se le mandó a un proveedor era otra cosa. La base la descarta
/// por estas mismas palabras y vuelve «Transferir a …»
/// (`supplier_proof_internal`, 20261231042000).
const agentTodayNotProof = 'No es el comprobante';

/// Por qué algo no corresponde. Lo que se elige queda escrito con la decisión
/// (`agent_today_marks.note`): con eso la lista aprende qué no traer.
List<String> agentTodayDismissReasons(AgentTodayItem item) =>
    switch (item.kind) {
      // Lo que ya se pagó, o fue por otro monto, se anota con su fecha: no es
      // una razón para sacarlo de la lista.
      AgentTodayKind.orderPay => const [
          agentTodayNotBuying,
          'Se paga después',
          'Se leyó mal',
        ],
      // «No es el comprobante» va junto a la imagen, no aquí.
      AgentTodayKind.orderNote => const [
          'Ya está anotada',
          'Se leyó mal',
        ],
      AgentTodayKind.stockBuy || AgentTodayKind.stockShort => const [
          'Ya lo pedí',
          'Ahora no compramos',
          'Todavía hay',
        ],
      // Que ya se pagó, o fue por otro monto, se anota: no es una razón para
      // sacarlo de la lista.
      AgentTodayKind.billDue ||
      AgentTodayKind.billUnclear =>
        agentTodayPaysWages(item)
            ? const ['La semana está mal', 'Se paga en otro momento']
            : const [agentTodayNotOwed, 'Está mal calculado'],
      AgentTodayKind.freightPay => const [
          'Ya estaba pagado',
          'El monto es otro',
          'No se debe'
        ],
      // «No es de una venta» se contesta en su página: ahí se le dice a todos.
      AgentTodayKind.transferIn => const [
          'Ya está anotada',
          'Se revisa después',
        ],
      AgentTodayKind.jobReply ||
      AgentTodayKind.chatReply ||
      AgentTodayKind.jobNoAnswer ||
      AgentTodayKind.notDelivered =>
        const [
          'No hay que contestar',
          'Hablamos por teléfono',
          'Vino al local'
        ],
      AgentTodayKind.jobQuote || AgentTodayKind.jobOpenQuote => const [
          'Se lo dijimos en el mesón',
          'Falta algo por revisar',
          'No lo quiere',
        ],
      AgentTodayKind.jobPickup ||
      AgentTodayKind.jobUnclaimed
          when item.doubt?.what == AgentTodayDoubtKind.delivered =>
        const ['Sigue aquí', 'La viene a buscar otro día'],
      AgentTodayKind.jobPickup || AgentTodayKind.jobUnclaimed => const [
          'Ya se la llevó',
          'Quedó en avisar',
          'Todavía no está lista',
        ],
      AgentTodayKind.visit => const ['Ya vino', 'No viene', 'Se leyó mal'],
      AgentTodayKind.jobLines || AgentTodayKind.ask => const [
          'Ya está puesto',
          'Se leyó mal',
          'El cliente cambió de idea',
        ],
      AgentTodayKind.jobWorkshop ||
      AgentTodayKind.jobDiagnose ||
      AgentTodayKind.jobPaused =>
        const ['Ya está hecho', 'Espera al cliente', 'Espera un repuesto'],
      // Que ya se pidió, o que todavía no, tiene su botón.
      AgentTodayKind.partBuy when item.part?.heard != null => const [
          'Ya lo tenemos',
          'No se necesita',
        ],
      AgentTodayKind.partBuy || AgentTodayKind.partWhich => const [
          'Ya lo tenemos',
          'Ya está pedido',
          'No se necesita',
        ],
      AgentTodayKind.orderEnter || AgentTodayKind.orderComing => const [
          'Ya está ingresado',
          'No ha llegado',
          'No es nuestro',
        ],
      AgentTodayKind.webStock ||
      AgentTodayKind.webTransfer ||
      AgentTodayKind.webReceipt ||
      AgentTodayKind.webPrepare ||
      AgentTodayKind.webPickup ||
      AgentTodayKind.webQuote =>
        const ['Ya se resolvió', 'El cliente no sigue', 'Es una prueba'],
      AgentTodayKind.priceReview => const ['Los precios están bien'],
      AgentTodayKind.appBehind => const ['Ese equipo ya no se usa'],
      _ => const ['Ya está hecho', 'No es para nosotros'],
    };
