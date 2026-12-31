import 'package:flutter/material.dart';

import '../../../shared/utils/shop_time.dart';
import '../../accounting/bank_reconciliation/services/bank_review_client.dart'
    show bankDisplayTitle, bankPeriod;
import '../../accounting/models/cash_ahead.dart' show CashBillKind;
import '../../accounting/models/cash_ahead_copy.dart'
    show aheadDay, aheadMonth, aheadShortDay, aheadWhen;
import '../../accounting/models/cash_count_copy.dart'
    show cashFirstName, cashMoney;
import '../../bikeshop/models/job_next_step.dart';
import '../../bikeshop/models/job_parts_copy.dart'
    show jobPartBuyDays, jobPartDay, jobPartDays, jobPartHeardTitle;
import '../../bikeshop/models/job_quote_adjust.dart' show jobQuoteWithout;
import '../../messaging/models/message_delivery_state.dart';
import '../../purchases/models/stock_need.dart' show StockNeedState;
import '../../purchases/models/stock_need_copy.dart' show aliSaleDays;
import 'agent_today.dart';
import 'agent_today_pay_copy.dart';
import 'today_claude_copy.dart';
import 'week_review.dart';

// Qué dice cada fila de «Hoy»: un título, sus datos, un monto y el botón. Son
// etiquetas, cifras y estados, nunca frases que narran. Una sola pieza para el
// panel, el teléfono y la tarjeta de arriba. Las horas son las del taller,
// esté donde esté quien mira.

/// Lo que hace un botón.
enum AgentTodayAction {
  /// El paso del trabajo, por su comando de siempre.
  jobStep,
  openJob,
  openCustomer,

  /// Las líneas que Claude leyó en el chat, listas para confirmar.
  addLines,

  /// Lo que quedó sin hacer, en el trabajo, listo para agregar.
  addPending,
  reply,
  call,

  /// El chat con el proveedor: ahí están sus datos para transferir.
  openSupplierChat,

  /// Compras › Llegó la caja, con ese pedido.
  enterOrder,

  /// Los repuestos de ese trabajo: pedirlo, o decir cuál falta.
  openParts,

  /// El taller le dijo al cliente que ya lo pidió: queda anotado ahí mismo, o
  /// vuelve a estar por pedir.
  confirmOrdered,
  notOrdered,
  openWebOrder,
  openWebQuote,
  completeTask,
  openTask,
  openTasks,

  /// Se abre ahí mismo, en la fila.
  openHere,

  /// Compras › Lo que no puede faltar, con el pedido armado.
  openStockNeeds,

  /// Servicios › Precios, con los propuestos listos para aprobar.
  openServicePrices,

  /// Un trabajo nuevo con el cliente ya puesto, y su bici si se sabe cuál es.
  receiveBike,

  /// Una tarea para quien está en ese equipo: sólo ahí se puede apretar.
  askUpdate,

  /// Contabilidad › Caja › Contar.
  countCash,

  /// Inventario › Contar, en ese grupo.
  countStock,

  /// El flete a su gasto, con su factura y enlazado a su compra.
  recordFreight,

  /// La transferencia de un cliente: de qué venta es, y anotarla.
  openTransferIn,

  /// Contabilidad › Disponible, con ese pago abierto.
  openBill,

  /// Contabilidad › Resultado del mes, en ese mes.
  openMonth,
  retry;

  /// Sólo lleva a otra parte: apretarlo no anota, no manda ni mueve nada. Llamar
  /// no cuenta: sale del programa.
  bool get onlyOpens => switch (this) {
        openJob ||
        openCustomer ||
        addLines ||
        addPending ||
        reply ||
        openSupplierChat ||
        enterOrder ||
        openParts ||
        openWebOrder ||
        openWebQuote ||
        openTask ||
        openTasks ||
        openStockNeeds ||
        openServicePrices ||
        receiveBike ||
        countCash ||
        countStock ||
        openTransferIn ||
        openBill ||
        openMonth =>
          true,
        jobStep ||
        confirmOrdered ||
        notOrdered ||
        call ||
        completeTask ||
        openHere ||
        askUpdate ||
        recordFreight ||
        retry =>
          false,
      };
}

@immutable
class AgentTodayButton {
  const AgentTodayButton(this.label, this.action,
      {this.step, this.looks = false});

  final String label;
  final AgentTodayAction action;
  final JobStepCode? step;

  /// Es para mirar, no para hacer algo. Tocar la fila hace lo mismo, así que en
  /// la lista va una flecha y no un botón.
  final bool looks;
}

/// Un dato del segundo renglón, en minúscula: quien lo dibuja pone la mayúscula
/// del primero. El que apura va con otro color y más peso.
@immutable
class AgentTodayFact {
  const AgentTodayFact(
    this.text, {
    this.step = false,
    this.urgent = false,
    this.money = false,
    this.inBody = false,
    this.good = false,
  });

  final String text;
  final bool urgent;

  /// Una razón para hacerlo ahora que no es un atraso: hay cupón.
  final bool good;

  /// El paso pendiente encabeza la fila y ya es el motivo en la tarjeta.
  final bool step;

  /// Es la plata de la fila ([AgentTodayLine.money] o [AgentTodayLine.change]):
  /// va primero y con más peso, y sobra donde el monto ya tiene su lugar.
  final bool money;

  /// Resume lo que la fila muestra entero al abrirla: abierta, sobra.
  final bool inBody;
}

/// Lo que cambia de plata un trabajo, acordado en el chat: qué, cuánto más, y
/// en cuánto queda.
@immutable
class AgentTodayChange {
  const AgentTodayChange({
    required this.name,
    this.amount,
    this.from,
    this.to,
    this.totalBefore,
    this.totalAfter,
  });

  final String name;

  /// Cuánto sube el trabajo. Nulo si no se sabe cuánto costaba la línea.
  final double? amount;

  /// El precio de antes y el nuevo, si es una línea que el trabajo ya tiene.
  final double? from;
  final double? to;

  /// El total del trabajo antes y después. Nulos si no se puede decir.
  final double? totalBefore;
  final double? totalAfter;
}

@immutable
class AgentTodayLine {
  const AgentTodayLine({
    required this.icon,
    required this.title,
    required this.label,
    this.heading,
    this.facts = const [],
    this.money,
    this.moneyNote,
    this.change,
    this.primary,
    this.secondary,
  });

  final IconData icon;
  final String title;

  /// El título grande, cuando la cosa es la que toca ahora.
  final String? heading;

  /// Por qué es la que toca ahora.
  final String label;

  final List<AgentTodayFact> facts;
  final double? money;

  /// De qué es el monto cuando no es lo que se paga: «neto».
  final String? moneyNote;

  /// Lo que cambia de plata el trabajo.
  final AgentTodayChange? change;
  final AgentTodayButton? primary;
  final AgentTodayButton? secondary;
}

const _openJob =
    AgentTodayButton('Abrir', AgentTodayAction.openJob, looks: true);
const _reply = AgentTodayButton('Responder', AgentTodayAction.reply);
const _write = AgentTodayButton('Escribirle', AgentTodayAction.reply);

/// Quiere hacer altiro lo que quedó sin hacer.
const agentTodayAddPending =
    AgentTodayButton('Agregar al trabajo', AgentTodayAction.addPending);

/// Lo mismo mientras todavía es un presupuesto.
const agentTodayAddToQuote =
    AgentTodayButton('Agregar al presupuesto', AgentTodayAction.addPending);

/// [inCard]: la fila va debajo de otra del mismo trabajo, que ya dice de quién
/// es.
AgentTodayLine agentTodayLine(
  AgentTodayItem item, {
  required DateTime now,
  bool inCard = false,
  bool closing = false,
}) =>
    todayClaudeLine(
        item, _line(item, now: now, inCard: inCard, closing: closing));

AgentTodayLine _line(
  AgentTodayItem item, {
  required DateTime now,
  required bool inCard,
  required bool closing,
}) {
  final job = item.job;
  final who = item.customerFirstName;
  final bike = job?.bike;
  final person = _join([who, bike], fallback: job?.number ?? 'Trabajo');
  final canReply = item.conversationId != null;
  final said = item.said;

  // La promesa del chat es un día sin hora. Si el cierre trajo el trabajo
  // por su propio plazo, sí importa la hora del compromiso.
  AgentTodayFact? dueFact() {
    if (item.ask?.due case final due?) {
      return AgentTodayFact(_dueDay(due, now), urgent: true);
    }
    final deadline = job?.deadline;
    if (closing && deadline != null) {
      return AgentTodayFact(_lower(_deadline(deadline, now)), urgent: true);
    }
    return null;
  }

  if (item.loose case final loose?) {
    return _looseLine(item, loose: loose, now: now, inCard: inCard);
  }

  // Le pareció caro: ajustarlo es contestarle. Una cotización que ya salió de
  // la tabla llega sólo con lo que leyó Claude, sin `said`.
  if (job != null &&
      (said?.step == JobStepCode.adjustQuote || item.ask?.type == 'ajustar')) {
    switch (item.kind) {
      case AgentTodayKind.jobReply || AgentTodayKind.ask:
        return _adjustLine(item, said: said, job: job, now: now);
      default:
    }
  }

  switch (item.kind) {
    // El chat va más adelante que la tabla: manda lo que falta marcar.
    case AgentTodayKind.jobWorkshop ||
            AgentTodayKind.jobDiagnose ||
            AgentTodayKind.jobPickup ||
            AgentTodayKind.jobPaused ||
            AgentTodayKind.visit ||
            AgentTodayKind.ask
        when said != null && job != null:
      return _saidLine(item, said: said, job: job, person: person, now: now);

    case AgentTodayKind.orderPay:
      final order = item.order;
      final asked = item.chat?.at;
      return AgentTodayLine(
        icon: Icons.account_balance_outlined,
        title: 'Transferir a ${order?.supplier ?? 'el proveedor'}',
        label: 'Por transferir',
        facts: [
          // Lo que pide entero: descontar lo que nos debe se decide en la ficha.
          if (order?.total case final total?)
            AgentTodayFact(jobStepMoney(total), money: true),
          if ((order?.lacks ?? 0) > 0)
            AgentTodayFact(
                '${order!.lacks} de ${order.asked} '
                '${order.lacks == 1 ? 'incompleto' : 'incompletos'}',
                urgent: true),
          if (order?.owes case final owes? when owes > 0)
            AgentTodayFact('nos debe ${jobStepMoney(owes)}'),
          if (asked != null)
            AgentTodayFact('lo pidió ${agentTodayWhen(asked, now: now)}'),
        ],
        money: order?.total,
        primary:
            const AgentTodayButton('Transferir', AgentTodayAction.openHere),
      );

    case AgentTodayKind.orderNote:
      final order = item.order;
      return AgentTodayLine(
        icon: Icons.fact_check_outlined,
        title: 'Anotar transferencia a ${order?.supplier ?? 'el proveedor'}',
        label: 'Transferencia sin anotar',
        facts: [
          if (order?.total case final total?)
            AgentTodayFact(jobStepMoney(total), money: true),
          if (item.proofAt case final at?)
            AgentTodayFact('imagen enviada ${agentTodayWhen(at, now: now)}'),
        ],
        money: order?.total,
        primary: const AgentTodayButton('Anotar', AgentTodayAction.openHere),
      );

    case AgentTodayKind.jobLines:
      final ask = item.ask;
      final visit = item.visit;
      final change =
          ask == null || ask.lines.isNotEmpty ? null : ask.changes.firstOrNull;
      final total = ask?.linesTotal ?? 0;
      return AgentTodayLine(
        icon: change == null ? Icons.playlist_add : Icons.sell_outlined,
        title: _askTitle(item) ??
            (change == null ? 'Agregar a $person' : 'Cambiar ${change.name}'),
        label: visit == null
            ? 'Acordado en el chat'
            : agentTodayVisitLabel(visit, now: now),
        facts: [
          if (visit != null && _isToday(visit, now))
            AgentTodayFact(_lower(agentTodayVisitLabel(visit, now: now)),
                urgent: true),
          if (closing)
            if (dueFact() case final due?) due,
          AgentTodayFact(person),
          if (total > 0)
            AgentTodayFact('${jobStepMoney(total)}\u00A0más', money: true),
          if (change != null)
            AgentTodayFact(
                change.previousPrice == null
                    ? jobStepMoney(change.unitPrice)
                    : '${jobStepMoney(change.previousPrice!)} → '
                        '${jobStepMoney(change.unitPrice)}',
                money: true),
          if (ask?.totalAfter case final after?)
            AgentTodayFact('queda en ${jobStepMoney(after)}', money: true),
          if (said != null) AgentTodayFact(_saidFact(said, now)),
        ],
        money: total > 0 ? total : null,
        change: _change(item),
        primary: AgentTodayButton(
            change == null ? 'Agregar' : 'Cambiar', AgentTodayAction.addLines),
        secondary: canReply
            ? const AgentTodayButton('Ver el chat', AgentTodayAction.reply)
            : null,
      );

    case AgentTodayKind.notDelivered:
      final failure = item.delivery;
      final issue = MessageDeliveryState.whatsAppError(failure?.code);
      final call = issue?.call == true && failure?.phone != null;
      final at = failure?.at ?? item.since;
      final what = switch (failure?.what) {
        'ready' => 'Bici lista',
        'quote' => 'Presupuesto',
        _ => 'Mensaje',
      };
      final object = failure?.what == 'ready' ? 'aviso' : what.toLowerCase();
      return AgentTodayLine(
        icon: Icons.sms_failed_outlined,
        title: who == null
            ? 'No llegó el $object'
            : 'A $who no le llegó el $object',
        label: 'No llegó',
        facts: [
          AgentTodayFact(at == null
              ? what
              : '$what desde ${agentTodayWhen(at, now: now, clock: false)}'),
          if (issue != null) AgentTodayFact(issue.label),
        ],
        primary: call
            ? const AgentTodayButton('Llamar', AgentTodayAction.call)
            : canReply
                ? _write
                : job != null
                    ? _openJob
                    : null,
        secondary: call && canReply
            ? _write
            : job != null && canReply
                ? _openJob
                : null,
      );

    case AgentTodayKind.jobReply:
    case AgentTodayKind.chatReply:
      final chat = item.chat;
      final since = chat == null
          ? null
          : 'sin respuesta desde ${agentTodayWhen(chat.at, now: now)}';
      return AgentTodayLine(
        icon: Icons.chat_bubble_outline,
        title: _askTitle(item) ?? 'Responder a ${who ?? 'un cliente'}',
        label: since == null ? 'Espera respuesta' : agentTodaySentence(since),
        facts: [
          if (chat != null)
            AgentTodayFact(agentTodayWhen(chat.at, now: now), urgent: true),
          if (_replyWindow(chat, now) case final left?) AgentTodayFact(left),
          if (chat?.channel == 'instagram') const AgentTodayFact('Instagram'),
          if (chat?.channel == 'facebook_messenger')
            const AgentTodayFact('Messenger'),
          if (chat?.channel == 'website_portal') const AgentTodayFact('Web'),
          if (bike != null) AgentTodayFact(bike),
          if (said != null) AgentTodayFact(_saidFact(said, now)),
        ],
        primary: agentTodayAnswersHere(item)
            ? const AgentTodayButton('Responder', AgentTodayAction.openHere)
            : _reply,
        secondary: job == null ? null : _openJob,
      );

    case AgentTodayKind.jobQuote:
      final step = job?.step;
      final sends =
          step == JobStepCode.sendQuote || step == JobStepCode.resendQuote;
      // Ya salió, sin algo que pide el diagnóstico.
      final sentAt = item.missing?.sentAt;
      return AgentTodayLine(
        icon: Icons.description_outlined,
        title: 'Presupuesto para ${who ?? person}',
        heading: 'Presupuesto para ${who ?? person}',
        label: sentAt != null
            ? 'Salió incompleto'
            : switch (step) {
                JobStepCode.sendQuote => 'Falta enviarlo',
                JobStepCode.resendQuote => 'Falta reenviarlo',
                _ => 'Falta armarlo',
              },
        facts: [
          if (item.missing case final missing?) _missingFact(missing),
          if (bike != null) AgentTodayFact(bike),
          if ((job?.total ?? 0) > 0)
            AgentTodayFact(jobStepMoney(job!.total), money: true),
          if (sentAt != null)
            AgentTodayFact('enviado ${agentTodayWhen(sentAt, now: now)}')
          else if (item.weight?[AgentTodayReasonCode.waits]?.at case final at?)
            AgentTodayFact('espera ${agentTodaySince(at, now: now)}',
                urgent: _daysBetween(shopTime(at), shopTime(now)) > 0)
          else if (item.weight?[AgentTodayReasonCode.inside]?.at case final at?)
            AgentTodayFact(_arrived(at, now)),
          if (dueFact() case final due?) due,
        ],
        money: (job?.total ?? 0) > 0 ? job!.total : null,
        primary: sentAt != null
            ? const AgentTodayButton('Completar', AgentTodayAction.addPending)
            : _jobStep(sends ? step! : JobStepCode.prepareQuote),
        secondary: sentAt != null && canReply ? _write : _openJob,
      );

    case AgentTodayKind.visit
        when closing &&
            item.visit?.purpose == AgentTodayVisitPurpose.pickup &&
            job?.stage == 'para_retirar':
    case AgentTodayKind.jobPickup:
      if (_paidAt(item) case final paidAt?) {
        return _takenLine(item, person: person, paidAt: paidAt, now: now);
      }
      final visit = item.visit;
      final owes = (job?.balance ?? 0) > 0;
      final missed = closing && visit != null && !now.isBefore(visit.to);
      final handoff = owes
          ? const AgentTodayButton('Cobrar', AgentTodayAction.jobStep,
              step: JobStepCode.collect)
          : const AgentTodayButton('Entregar', AgentTodayAction.jobStep,
              step: JobStepCode.deliver);
      return AgentTodayLine(
        icon: Icons.pedal_bike_outlined,
        title: missed ? '${who ?? 'Un cliente'} no vino por su bici' : person,
        heading: _join([who, 'retira su ${bike ?? 'bicicleta'}'],
            gap: ' ', fallback: person),
        label: visit == null
            ? 'Para retirar'
            : agentTodayVisitLabel(visit, now: now),
        facts: [
          if (visit != null)
            AgentTodayFact(
                _lower(agentTodayVisitLabel(visit, now: now, missed: missed)),
                urgent: missed || _visitIsNow(visit, now)),
          if (owes) AgentTodayFact(jobStepMoney(job!.balance), money: true),
          // Antes que «lista desde ayer»: en el teléfono el final se corta.
          if (item.pending case final pending?)
            AgentTodayFact(agentTodayPendingFact(pending), inBody: true),
          if (job?.since != null)
            AgentTodayFact('lista ${agentTodaySince(job!.since!, now: now)}'),
          if (job?.since == null && visit == null)
            const AgentTodayFact('para retirar'),
        ],
        money: owes ? job!.balance : null,
        primary: missed && canReply ? _write : handoff,
        secondary: missed && canReply
            ? handoff
            : canReply
                ? _write
                : _openJob,
      );

    case AgentTodayKind.visit:
      final visit = item.visit;
      final drops = visit?.purpose == AgentTodayVisitPurpose.dropoff;
      final missed = closing && visit != null && !now.isBefore(visit.to);
      final contact = switch (item) {
        _ when canReply => _write,
        _ when !closing => null,
        _ when job != null => _openJob,
        _ when item.customerId != null =>
          const AgentTodayButton('Ficha', AgentTodayAction.openCustomer),
        _ => null,
      };
      return AgentTodayLine(
        icon: drops ? Icons.move_to_inbox_outlined : Icons.storefront_outlined,
        title: missed
            ? '${who ?? 'Un cliente'} no vino${visit.purpose == AgentTodayVisitPurpose.pickup ? ' por su bici' : ''}'
            : drops
                ? '${who ?? 'Un cliente'} trae su bicicleta'
                : 'Viene ${who ?? 'un cliente'}',
        label:
            visit == null ? 'Viene hoy' : agentTodayVisitLabel(visit, now: now),
        facts: [
          if (visit != null)
            AgentTodayFact(
                _lower(agentTodayVisitLabel(visit, now: now, missed: missed)),
                urgent: missed || _visitIsNow(visit, now)),
        ],
        primary: drops && (!missed || !canReply)
            ? const AgentTodayButton('Recibir', AgentTodayAction.receiveBike)
            : contact,
        secondary: drops
            ? missed && canReply
                ? const AgentTodayButton(
                    'Recibir', AgentTodayAction.receiveBike)
                : contact
            : null,
      );

    case AgentTodayKind.jobWorkshop:
    case AgentTodayKind.jobDiagnose:
    case AgentTodayKind.jobPaused:
      final visit = item.visit;
      final deadline = job?.deadline;
      final diagnose = item.kind == AgentTodayKind.jobDiagnose;
      final paused = item.kind == AgentTodayKind.jobPaused;
      // La tabla y el asistente usan el primer paso del plan. El estado por
      // sí solo no dice qué falta, ni desde cuándo falta ese paso.
      final step = job?.step;
      final pending = step == null ? null : _pendingStep(step);
      final reception = diagnose || job?.stage == 'recepcion';
      final status =
          diagnose ? 'Por diagnosticar' : _workshopStatus(job?.status);
      final since = job?.since;
      final primary = _workshopButton(job);
      return AgentTodayLine(
        icon: Icons.build_outlined,
        title: person,
        heading: _join([bike, if (who != null) 'de $who'],
            gap: ' ', fallback: person),
        label: pending ??
            (visit != null
                ? agentTodayVisitLabel(visit, now: now)
                : deadline != null
                    ? _deadline(deadline, now)
                    : status),
        facts: [
          if (pending != null) AgentTodayFact(_lower(pending), step: true),
          if (visit != null)
            AgentTodayFact(_lower(agentTodayVisitLabel(visit, now: now)),
                urgent: true),
          if (deadline != null)
            AgentTodayFact(_lower(_deadline(deadline, now)),
                urgent: deadline.isBefore(now.add(const Duration(hours: 12)))),
          if (_startBy(item, now) case final by?)
            AgentTodayFact('empezar antes de las ${agentTodayClock(by)}',
                urgent: true),
          if (!reception && since != null)
            AgentTodayFact(
                '${_lower(status)} ${agentTodaySince(since, now: now)}',
                urgent: paused)
          else if (pending == null)
            AgentTodayFact(_lower(status)),
          if (item.missing case final missing?) _missingFact(missing),
          if (reception && since != null) AgentTodayFact(_arrived(since, now)),
          if ((job?.total ?? 0) > 0)
            AgentTodayFact(jobStepMoney(job!.total), money: true),
        ],
        money: (job?.total ?? 0) > 0 ? job!.total : null,
        primary: primary ?? _openJob,
        secondary: primary == null ? null : _openJob,
      );

    case AgentTodayKind.jobUnclaimed:
      if (_paidAt(item) case final paidAt?) {
        return _takenLine(item, person: person, paidAt: paidAt, now: now);
      }
      return AgentTodayLine(
        icon: Icons.pedal_bike_outlined,
        title: person,
        label: 'Sin retirar',
        facts: [
          if (job?.since != null)
            AgentTodayFact('lista ${agentTodaySince(job!.since!, now: now)}'),
          if ((job?.balance ?? 0) > 0)
            AgentTodayFact('debe ${jobStepMoney(job!.balance)}', money: true),
          if (item.pending case final pending?)
            AgentTodayFact(agentTodayPendingFact(pending), inBody: true),
        ],
        money: (job?.balance ?? 0) > 0 ? job!.balance : null,
        moneyNote: 'debe',
        primary: canReply ? _write : _openJob,
        secondary: canReply ? _openJob : null,
      );

    case AgentTodayKind.jobNoAnswer:
      return AgentTodayLine(
        icon: Icons.schedule_send_outlined,
        title: person,
        label: 'Presupuesto sin respuesta',
        facts: [
          AgentTodayFact(job?.since == null
              ? 'presupuesto sin respuesta'
              : 'sin respuesta ${agentTodaySince(job!.since!, now: now)}'),
          if (item.missing case final missing?) _missingFact(missing),
          if ((job?.total ?? 0) > 0)
            AgentTodayFact(jobStepMoney(job!.total), money: true),
        ],
        money: (job?.total ?? 0) > 0 ? job!.total : null,
        primary: canReply ? _write : _openJob,
        secondary: canReply ? _openJob : null,
      );

    case AgentTodayKind.jobOpenQuote:
      return AgentTodayLine(
        icon: Icons.description_outlined,
        title: person,
        label: 'Cotización sin cerrar',
        facts: [
          AgentTodayFact(job?.since == null
              ? 'cotización sin cerrar'
              : 'cotización abierta ${agentTodaySince(job!.since!, now: now)}'),
          if (item.missing case final missing?) _missingFact(missing),
        ],
        primary: _openJob,
      );

    case AgentTodayKind.ask:
      final title = _askTitle(item) ?? 'Revisar un chat';
      return AgentTodayLine(
        icon: Icons.auto_awesome_outlined,
        title: title,
        label: 'Leído en el chat',
        facts: [
          if (who != null && !inCard && !_names(title, who))
            AgentTodayFact(who),
          if (dueFact() case final due?) due,
        ],
        primary: canReply ? _write : (job == null ? null : _openJob),
        secondary: canReply && job != null ? _openJob : null,
      );

    case AgentTodayKind.orderEnter:
      final order = item.order;
      return AgentTodayLine(
        icon: Icons.inventory_2_outlined,
        title: 'Caja de ${order?.supplier ?? 'un proveedor'}',
        heading: 'Ingresar la caja de ${order?.supplier ?? 'un proveedor'}',
        label: order?.arrivedAt == null
            ? 'En el local'
            : 'Llegó ${agentTodayWhen(order!.arrivedAt!, now: now)}',
        facts: [
          if (order?.arrivedAt != null)
            AgentTodayFact(_arrived(order!.arrivedAt!, now)),
          if (_waiting(order) case final waiting?) waiting,
          if ((order?.lines ?? 0) > 0) AgentTodayFact(_products(order!.lines)),
          if (order?.total != null)
            AgentTodayFact(jobStepMoney(order!.total!), money: true),
        ],
        money: order?.total,
        primary:
            const AgentTodayButton('Ingresar', AgentTodayAction.enterOrder),
      );

    case AgentTodayKind.orderComing:
      final order = item.order;
      return AgentTodayLine(
        icon: Icons.local_shipping_outlined,
        title: order?.supplier ?? 'Un proveedor',
        label: 'En camino',
        facts: [
          if ((order?.lateDays ?? 0) > 0)
            AgentTodayFact(
              order!.lateDays == 1
                  ? 'atrasado 1 día'
                  : 'atrasado ${order.lateDays} días',
              urgent: true,
            )
          else if (order?.on case final on?)
            AgentTodayFact('llega ${jobPartDay(on, now: now)}'),
          if (_waiting(order) case final waiting?) waiting,
          AgentTodayFact(order?.shippedAt != null
              ? _join([
                  order?.carrier,
                  'salió ${agentTodayWhen(order!.shippedAt!, now: now, clock: false)}'
                ], gap: ', ')
              : 'pedido ${agentTodayWhen(order?.orderedAt ?? now, now: now, clock: false)}'),
          if ((order?.lines ?? 0) > 0) AgentTodayFact(_products(order!.lines)),
          if ((order?.due ?? 0) > 0)
            AgentTodayFact('flete ${jobStepMoney(order!.due!)}', money: true),
        ],
        money: (order?.due ?? 0) > 0 ? order!.due : null,
        moneyNote: 'flete',
        // No todo transporte avisa que entregó.
        primary: const AgentTodayButton('Llegó', AgentTodayAction.enterOrder),
      );

    case AgentTodayKind.partBuy:
      final part = item.part;
      final days = part == null ? 0 : jobPartDays(part.since, now: now);
      final name = part == null ? 'Repuesto' : part.label;
      final buy = part?.buy;
      if (part?.heard case final heard?) {
        return AgentTodayLine(
          icon: Icons.inventory_2_outlined,
          title: _join([name, who ?? job?.number]),
          label: 'Pedido por confirmar',
          facts: [
            const AgentTodayFact('por confirmar', urgent: true),
            if (jobPartHeardTitle(heard, now: now) case final said?)
              AgentTodayFact(_lower(said)),
            // Se confirma con lo que se dijo a la vista.
            AgentTodayFact('«${_brief(heard.text, 56)}»', inBody: true),
          ],
          primary: const AgentTodayButton(
              'Ya se pidió', AgentTodayAction.confirmOrdered),
          secondary:
              const AgentTodayButton('Repuestos', AgentTodayAction.openParts),
        );
      }
      return AgentTodayLine(
        icon: Icons.inventory_2_outlined,
        title: _join([name, who ?? job?.number]),
        heading: 'Pedir ${_lower(name)}${who == null ? '' : ', de $who'}',
        label: 'Falta un repuesto',
        facts: [
          AgentTodayFact(
            switch (days) {
              <= 0 => 'por pedir',
              1 => '1 día sin pedir',
              _ => '$days días sin pedir',
            },
            urgent: days > 0,
          ),
          if (buy != null) AgentTodayFact(buy.supplier),
          if (buy != null)
            if (jobPartBuyDays(buy) case final lasts?)
              AgentTodayFact(_lower(lasts)),
        ],
        primary: const AgentTodayButton('Pedir', AgentTodayAction.openParts),
        secondary: _openJob,
      );

    case AgentTodayKind.partWhich:
      return AgentTodayLine(
        icon: Icons.inventory_2_outlined,
        title: _join(['Repuesto sin anotar', who ?? job?.number]),
        label: 'Qué espera',
        facts: [
          AgentTodayFact(
            job?.since == null
                ? 'en REPUESTOS'
                : 'en REPUESTOS ${agentTodaySince(job!.since!, now: now)}',
            urgent: job?.since != null &&
                now.difference(job!.since!) > const Duration(days: 1),
          ),
        ],
        primary: const AgentTodayButton('Anotar', AgentTodayAction.openParts),
        secondary: _openJob,
      );

    case AgentTodayKind.webStock:
    case AgentTodayKind.webTransfer:
    case AgentTodayKind.webReceipt:
      final web = item.web;
      final (step, icon) = switch (item.kind) {
        AgentTodayKind.webStock => (
            'Confirmar stock',
            Icons.inventory_2_outlined
          ),
        AgentTodayKind.webReceipt => (
            'Revisar comprobante',
            Icons.mark_email_unread_outlined
          ),
        _ => ('Transferencia sin llegar', Icons.account_balance_outlined),
      };
      return AgentTodayLine(
        icon: icon,
        title: 'Pedido web · ${step[0].toLowerCase()}${step.substring(1)}',
        heading: step,
        label: 'Pedido web de ${who ?? 'un cliente'}',
        facts: [
          if (web?.total case final total?)
            AgentTodayFact(jobStepMoney(total), money: true),
          if (web?.what case final what?) AgentTodayFact(what),
          if (web?.at case final at?)
            AgentTodayFact(
              'desde ${agentTodayWhen(at, now: now, clock: false)} ${agentTodayClock(at)}',
              urgent: item.kind != AgentTodayKind.webStock,
            ),
          if (web?.number != null || who != null)
            AgentTodayFact(_join([web?.number, who])),
        ],
        money: web?.total,
        primary: web == null
            ? null
            : const AgentTodayButton(
                'Ver pedido', AgentTodayAction.openWebOrder,
                looks: true),
      );

    case AgentTodayKind.webPrepare:
    case AgentTodayKind.webPickup:
      final web = item.web;
      final prepare = item.kind == AgentTodayKind.webPrepare;
      return AgentTodayLine(
        icon: Icons.shopping_bag_outlined,
        title: prepare
            ? 'Pedido web de ${who ?? 'un cliente'}'
            : '${who ?? 'Un cliente'} retira su pedido web',
        label: prepare ? 'Pagado en la web' : 'Para retirar',
        facts: [
          AgentTodayFact(web?.delivery == 'shipping'
              ? _join(['envío', web?.city], gap: ' a ')
              : 'retira en el local'),
          if (web?.what case final what?)
            AgentTodayFact(what)
          else if ((web?.lines ?? 0) > 0)
            AgentTodayFact(_products(web!.lines)),
          if (prepare && web?.at != null)
            AgentTodayFact('pagado ${agentTodayWhen(web!.at!, now: now)}',
                urgent: now.difference(web.at!) > const Duration(hours: 24)),
        ],
        money: web?.total,
        primary: AgentTodayButton(
            prepare ? 'Preparar' : 'Entregar', AgentTodayAction.openWebOrder),
      );

    case AgentTodayKind.webQuote:
      final web = item.web;
      return AgentTodayLine(
        icon: Icons.request_quote_outlined,
        title: 'Precio para ${who ?? 'un cliente'}',
        heading: 'Confirmarle el precio a ${who ?? 'un cliente'}',
        label: 'Pedido en la web',
        facts: [
          if (item.same.isNotEmpty)
            AgentTodayFact('${item.same.length + 1} cotizaciones')
          else if (web?.number != null)
            AgentTodayFact(web!.number!),
          if (web?.at != null)
            AgentTodayFact('espera ${agentTodaySince(web!.at!, now: now)}',
                urgent: true),
        ],
        primary:
            const AgentTodayButton('Cotizar', AgentTodayAction.openWebQuote),
        secondary: canReply ? _write : null,
      );

    case AgentTodayKind.task:
      final task = item.task;
      final due = task?.due;
      final late = due != null && due.isBefore(now);
      if (task?.seenProof case final proof?) {
        final seems = task!.seenGone ? 'Parece que ya no va' : 'Parece hecha';
        return AgentTodayLine(
          icon: Icons.check_circle_outline,
          title: task.title,
          label: seems,
          facts: [
            AgentTodayFact(_lower(seems)),
            AgentTodayFact(proof),
            if (task.seenAt case final at?)
              AgentTodayFact(agentTodayWhen(at, now: now, clock: false)),
          ],
          primary:
              const AgentTodayButton('Listo', AgentTodayAction.completeTask),
          secondary: const AgentTodayButton('Abrir', AgentTodayAction.openTask),
        );
      }
      return AgentTodayLine(
        icon: Icons.check_circle_outline,
        title: task?.title ?? 'Tarea',
        label: due == null ? 'Tarea' : agentTodaySentence(_dueMoment(due, now)),
        facts: [
          if (due != null) AgentTodayFact(_dueMoment(due, now), urgent: late),
          if (job?.number != null && !inCard) AgentTodayFact(job!.number!),
          if (due == null) const AgentTodayFact('sin fecha'),
        ],
        primary: const AgentTodayButton('Listo', AgentTodayAction.completeTask),
        secondary: const AgentTodayButton('Abrir', AgentTodayAction.openTask),
      );

    case AgentTodayKind.tasksOld:
      final since = item.since;
      return AgentTodayLine(
        icon: Icons.checklist,
        title: item.count == 1
            ? '1 tarea antigua'
            : '${item.count} tareas antiguas',
        label: 'Tareas antiguas',
        facts: [
          if (since != null)
            AgentTodayFact('la primera, ${agentTodaySince(since, now: now)}'),
        ],
        primary: const AgentTodayButton('Revisar', AgentTodayAction.openTasks,
            looks: true),
      );

    // Va en su propia parte, con su texto entero (`agent_today_manual.dart`).
    case AgentTodayKind.questions:
      return AgentTodayLine(
        icon: Icons.menu_book_outlined,
        title: item.manual?.title ?? 'Manual del taller',
        label: 'Manual del taller',
      );

    case AgentTodayKind.stockCheck:
      return AgentTodayLine(
        icon: Icons.checklist,
        title:
            item.count == 1 ? 'Mirar 1 insumo' : 'Mirar ${item.count} insumos',
        label: 'En el estante',
        facts: const [AgentTodayFact('en el estante, una vez por semana')],
        primary: const AgentTodayButton('Mirar', AgentTodayAction.openHere,
            looks: true),
      );

    case AgentTodayKind.stockShort:
      final gone = [
        for (final need in item.needs)
          if (need.state == StockNeedState.none) need.label,
      ];
      return AgentTodayLine(
        icon: Icons.production_quantity_limits,
        title: item.count == 1 ? 'Se acaba 1 cosa' : 'Se acaban ${item.count}',
        label: 'Se acaba',
        facts: [
          if (gone.isNotEmpty)
            // Los nombres traen coma propia: «cámara 27.5, válvula auto».
            AgentTodayFact('no queda: ${gone.map(_lower).join(' · ')}',
                urgent: true, inBody: true)
          else if (item.needs.isNotEmpty)
            AgentTodayFact('queda poco: ${_lower(item.needs.first.label)}',
                inBody: true),
        ],
        primary: const AgentTodayButton('Ver', AgentTodayAction.openHere,
            looks: true),
      );

    case AgentTodayKind.stockBuy:
      if (item.turn case final turn?) {
        return AgentTodayLine(
          icon: Icons.shopping_cart_outlined,
          title: 'Pedir a ${turn.supplier}',
          label: 'Carro listo',
          facts: [
            AgentTodayFact(item.count == 1 ? '1 cosa' : '${item.count} cosas'),
            if (turn.gone > 0)
              AgentTodayFact(
                  turn.gone == 1 ? '1 agotada' : '${turn.gone} agotadas',
                  urgent: true),
            if (item.payable case final double paid)
              AgentTodayFact(jobStepMoney(paid), money: true),
            if (turn.days case final days?)
              AgentTodayFact('última compra hace $days días'),
            if (turn.sale case final sale?)
              AgentTodayFact(
                  '${sale.expected ? 'campaña esperada' : 'con cupón'} '
                  '${aliSaleDays(sale, short: true)}',
                  good: true),
          ],
          money: item.payable,
          primary: const AgentTodayButton(
              'Ver pedido', AgentTodayAction.openHere,
              looks: true),
        );
      }
      // Una base anterior al 2026-12-29 junta a todos en una fila.
      final suppliers = <String>{
        for (final need in item.needs)
          if (need.supplier case final String name) name,
      };
      final named = suppliers.take(2).join(', ');
      final gone =
          item.needs.where((need) => need.state == StockNeedState.none).length;
      return AgentTodayLine(
        icon: Icons.shopping_cart_outlined,
        title: item.count == 1 ? 'Pedir 1 cosa' : 'Pedir ${item.count} cosas',
        label: 'Falta pedir',
        facts: [
          if (gone > 0)
            AgentTodayFact(gone == 1 ? '1 agotada' : '$gone agotadas',
                urgent: true),
          if (item.payable case final double paid)
            AgentTodayFact(jobStepMoney(paid), money: true)
          else if ((item.net ?? 0) > 0)
            AgentTodayFact('${jobStepMoney(item.net!)} neto', money: true),
          if (suppliers.isNotEmpty)
            AgentTodayFact(suppliers.length > 2
                ? '$named y ${suppliers.length - 2} más'
                : named),
        ],
        money: item.payable ?? item.net,
        moneyNote: item.payable == null ? 'neto' : null,
        primary: const AgentTodayButton(
            'Ver pedido', AgentTodayAction.openStockNeeds,
            looks: true),
      );

    case AgentTodayKind.priceReview:
      final gain = item.gain ?? 0;
      return AgentTodayLine(
        icon: Icons.sell_outlined,
        title: item.count == 1
            ? '1 precio de servicio'
            : '${item.count} precios de servicios',
        label: 'Precios por aprobar',
        facts: [
          const AgentTodayFact('por aprobar'),
          if (gain > 0) AgentTodayFact('+${jobStepMoney(gain)} al mes'),
        ],
        primary: const AgentTodayButton(
            'Ver precios', AgentTodayAction.openServicePrices,
            looks: true),
      );

    case AgentTodayKind.weekReview:
      final collected = item.week?.of(WeekMeasure.collected);
      final gap = collected == null ? null : weekGap(collected);
      return AgentTodayLine(
        icon: Icons.insights_outlined,
        title: 'La semana pasada',
        label: 'La semana pasada',
        facts: [
          if (collected != null) AgentTodayFact('${collected.figure} cobrado'),
          if (gap != null) AgentTodayFact(gap),
        ],
        primary: const AgentTodayButton('Ver', AgentTodayAction.openHere,
            looks: true),
      );

    case AgentTodayKind.appBehind:
      final app = item.app;
      final waiting = switch (app?.waiting) {
        'unsaved' || 'saving' => 'algo sin guardar',
        'in_use' => 'siempre en uso',
        'failed' || 'tried' => 'falló al instalarse',
        'off' || 'tap' => 'se instala a mano',
        _ => null,
      };
      return AgentTodayLine(
        icon: Icons.system_update_alt_rounded,
        title: app == null
            ? 'Programa atrasado'
            : 'El ${app.onPhone ? 'celular' : 'programa'} de ${app.person} '
                'sigue en la ${app.version}',
        label: 'Programa atrasado',
        facts: [
          if (app?.since case final since?)
            AgentTodayFact('atrasado ${agentTodaySince(since, now: now)}'),
          if (app != null) AgentTodayFact('ya está la ${app.latest}'),
          if (waiting != null) AgentTodayFact(waiting),
        ],
        primary: app == null
            ? null
            : const AgentTodayButton('Pedírselo', AgentTodayAction.askUpdate),
      );

    case AgentTodayKind.cashCount:
      final cash = item.cash;
      return AgentTodayLine(
        icon: Icons.payments_outlined,
        title: 'Contar la caja',
        label: switch (cash?.days) {
          final days? => 'Van $days días',
          null when item.group == AgentTodayGroup.first => 'Al cerrar',
          null => 'Sin contar',
        },
        facts: [
          if (cash?.days != null) ...[
            AgentTodayFact(
              'sin contar desde ${agentTodayWhen(cash!.lastAt, now: now, clock: false)}',
              urgent: true,
            ),
            AgentTodayFact('había ${jobStepMoney(cash.last)}'),
          ] else if (cash != null) ...[
            AgentTodayFact(
                'la última, ${agentTodayWhen(cash.lastAt, now: now, clock: false)}'),
            AgentTodayFact(jobStepMoney(cash.last)),
          ],
        ],
        primary: const AgentTodayButton('Contar', AgentTodayAction.countCash),
      );

    case AgentTodayKind.stockCount:
      return AgentTodayLine(
        icon: Icons.inventory_2_outlined,
        title: switch (item.shelf) {
          final shelf? => 'Contar ${_lower(shelf.label)}',
          null => 'Contar la bodega',
        },
        label: 'En la bodega',
        facts: [
          if (item.count > 0)
            AgentTodayFact(
                item.count == 1 ? '1 producto' : '${item.count} productos'),
        ],
        primary: const AgentTodayButton('Contar', AgentTodayAction.countStock),
      );

    case AgentTodayKind.freightPay:
      final freight = item.freight;
      final receivedBy = cashFirstName(freight?.receivedBy);
      return AgentTodayLine(
        icon: Icons.inventory_2_outlined,
        title: 'Flete de ${freight?.supplier ?? 'un pedido'}',
        label: 'Sin anotar',
        facts: [
          if (freight != null)
            AgentTodayFact(jobStepMoney(freight.amount), money: true),
          if (freight?.carrier case final carrier?) AgentTodayFact(carrier),
          if (receivedBy != null) AgentTodayFact('lo recibió $receivedBy'),
          if (freight?.at case final at?)
            AgentTodayFact(agentTodayWhen(at, now: now)),
        ],
        money: freight?.amount,
        primary:
            const AgentTodayButton('Anotar', AgentTodayAction.recordFreight),
      );

    case AgentTodayKind.transferIn:
      final transfer = item.transferIn;
      return AgentTodayLine(
        icon: Icons.account_balance_outlined,
        title: 'Transferencia de ${transfer?.payer ?? 'un cliente'}',
        label: 'Por confirmar',
        facts: [
          if (transfer != null)
            AgentTodayFact(jobStepMoney(transfer.amount), money: true),
          if (transfer?.words case final words?) AgentTodayFact(words),
          if (transfer?.at case final at?)
            AgentTodayFact(agentTodayWhen(at, now: now)),
        ],
        money: transfer?.amount,
        primary: transfer == null
            ? null
            : const AgentTodayButton(
                'Revisar', AgentTodayAction.openTransferIn),
      );

    case AgentTodayKind.billDue:
    case AgentTodayKind.billUnclear:
      final bill = item.bill;
      final clock = shopTime(now);
      final today = DateTime.utc(clock.year, clock.month, clock.day);
      final when = bill == null ? null : aheadWhen(bill.on, today: today);
      final wages = bill?.kind == CashBillKind.wages;
      // Vencido hace días y a la vista: lo más probable es que falte anotarlo.
      // Un sueldo no: ése se debe hasta que alguien lo paga.
      final unclear = item.kind == AgentTodayKind.billUnclear ||
          (!wages && item.doubt?.what == AgentTodayDoubtKind.paid);
      // Nóminas deja pagar desde el último día de la semana, el de antes.
      final payable = wages && bill!.on.difference(today).inDays <= 1;
      // El banco ya dijo que no está: se paga, o salió de otra parte.
      final missing = bill?.missing;
      return AgentTodayLine(
        icon: wages ? Icons.person_outline : Icons.receipt_long_outlined,
        title: switch (bill) {
          null => 'Un pago',
          // Dos semanas sin pagar van en una sola fila, con su cuenta.
          _ when item.same.isNotEmpty => bill.title,
          _ => agentTodayWagesTitle(bill) ?? bill.title,
        },
        label: unclear ? 'No aparece pagado' : 'Por pagar',
        facts: [
          if (bill != null) ...[
            AgentTodayFact(cashMoney(bill.amount), money: true),
            if (missing != null)
              AgentTodayFact(
                  'no está en la cartola al ${aheadShortDay(missing)}',
                  urgent: true),
            if (bill.estimated) const AgentTodayFact('estimado'),
            if (bill.on.isBefore(today))
              AgentTodayFact('venció el ${aheadDay(bill.on, today: today)}')
            else
              AgentTodayFact(
                when == 'hoy' || when == 'mañana'
                    ? 'vence $when'
                    : 'vence el $when',
                urgent: bill.on.difference(today).inDays <= 1,
              ),
          ],
        ],
        money: bill?.amount.toDouble(),
        primary: AgentTodayButton(
          payable
              ? 'Pagar'
              : unclear || missing != null
                  ? 'Ya se pagó'
                  : 'Ver',
          // Se anota en su ficha. Lo demás se resuelve donde se paga.
          agentTodayNotesBill(item) || agentTodayPaysWages(item)
              ? AgentTodayAction.openHere
              : AgentTodayAction.openBill,
          looks: !payable && !unclear && missing == null,
        ),
      );

    case AgentTodayKind.monthReview:
      final month = item.month;
      if (month == null) {
        return const AgentTodayLine(
          icon: Icons.event_available_outlined,
          title: 'El mes cerró',
          label: 'Resultado del mes',
          primary:
              AgentTodayButton('Ver', AgentTodayAction.openMonth, looks: true),
        );
      }
      final on = month.mark.month;
      final name = aheadMonth(on, today: on);
      final last = DateTime.utc(on.year, on.month - 1);
      final result = month.mark.result;
      String left(int amount) => amount < 0 ? 'faltaron' : 'quedaron';
      return AgentTodayLine(
        icon: Icons.event_available_outlined,
        title: '${name[0].toUpperCase()}${name.substring(1)} cerró',
        label: 'Resultado del mes',
        facts: [
          AgentTodayFact('${left(result)} ${cashMoney(result.abs())}'),
          if (month.before case final before?)
            AgentTodayFact([
              'en ${aheadMonth(last, today: last)}',
              // Con el mismo signo, el verbo ya está dicho.
              if ((before < 0) != (result < 0)) left(before),
              cashMoney(before.abs()),
            ].join(' ')),
        ],
        primary: const AgentTodayButton('Ver', AgentTodayAction.openMonth,
            looks: true),
      );

    case AgentTodayKind.bankQuestion ||
          AgentTodayKind.bankClosed ||
          AgentTodayKind.bankCommission ||
          AgentTodayKind.bankMissing ||
          AgentTodayKind.bankUnread:
      final data = item.bank;
      final period =
          bankPeriod(data['from']?.toString(), data['to']?.toString());
      return AgentTodayLine(
        icon: item.kind == AgentTodayKind.bankUnread
            ? Icons.picture_as_pdf_outlined
            : Icons.account_balance_outlined,
        title: switch (item.kind) {
          AgentTodayKind.bankUnread => 'Cartola sin leer',
          AgentTodayKind.bankClosed =>
            period.isEmpty ? 'Banco' : 'Banco · $period',
          _ => bankDisplayTitle(data['title']?.toString() ?? 'Banco'),
        },
        label: data['detail']?.toString() ?? 'Banco',
      );
    case AgentTodayKind.sourceDown:
      return AgentTodayLine(
        icon: Icons.cloud_off_outlined,
        title: switch (item.source) {
          'work' => 'Trabajos y chats no cargaron',
          'bikes' => 'Las bicis sin trabajo no cargaron',
          'orders' => 'Pedidos y compras no cargaron',
          'transfers' => 'Los pedidos por transferencia no cargaron',
          'tasks' => 'Las tareas no cargaron',
          'stock' => 'El stock no cargó',
          'prices' => 'Los precios no cargaron',
          'week' => 'La semana no cargó',
          'apps' => 'Las versiones no cargaron',
          'cash' => 'La caja no cargó',
          'bills' => 'Los pagos no cargaron',
          'month' => 'El mes no cargó',
          'bank' => 'El banco no cargó',
          _ => 'Una parte no cargó',
        },
        label: 'Sin datos',
        primary: const AgentTodayButton('Reintentar', AgentTodayAction.retry),
      );
  }
}

/// Si [title] ya nombra a esa persona: no se repite debajo.
bool _names(String title, String who) => title
    .toLowerCase()
    .split(RegExp(r'[^\p{L}\p{N}]+', unicode: true))
    .contains(who.toLowerCase().split(' ').first);

/// El chat ya lo dijo y la tabla no lo muestra: los dos datos juntos, y el
/// botón que la pone al día. Nadie la mueve solo.
/// Cuándo pagó una bici que sigue en «Terminado». Casi siempre se la llevó en
/// ese momento y nadie lo marcó (medido 2026-12-29: 128 de 148).
DateTime? _paidAt(AgentTodayItem item) => switch (item.doubt) {
      AgentTodayDoubt(what: AgentTodayDoubtKind.delivered, :final at?) => at,
      _ => null,
    };

AgentTodayLine _takenLine(
  AgentTodayItem item, {
  required String person,
  required DateTime paidAt,
  required DateTime now,
}) =>
    AgentTodayLine(
      icon: Icons.pedal_bike_outlined,
      title: person,
      label: 'Sin entregar',
      facts: [
        AgentTodayFact('pagó ${agentTodayWhen(paidAt, now: now)}',
            urgent: true),
        const AgentTodayFact('sin entregar'),
      ],
      primary: const AgentTodayButton('Se la llevó', AgentTodayAction.jobStep,
          step: JobStepCode.deliver),
      secondary: item.conversationId != null ? _write : _openJob,
    );

AgentTodayLine _saidLine(
  AgentTodayItem item, {
  required AgentTodaySaid said,
  required AgentTodayJob job,
  required String person,
  required DateTime now,
}) {
  final visit = item.visit;
  final owes = job.balance > 0;
  // Se la llevó y debe: primero el pago, que ofrece la entrega.
  final step = said.step == JobStepCode.deliver && owes
      ? JobStepCode.collect
      : said.step;
  final money = switch (said.step) {
    // Quien no acepta no paga el presupuesto.
    JobStepCode.decline => 0.0,
    _ => owes ? job.balance : job.total,
  };
  // Escribió después de lo que leyó Claude: ya no es un hecho, queda por
  // confirmar. El 29-12-2026 un cliente aceptó otro arreglo y la fila seguía
  // pidiendo terminar la bici.
  final after = said.after;
  final unsure = after == null
      ? null
      : switch (said.step) {
          JobStepCode.finish => 'lista',
          JobStepCode.decline => 'no acepta',
          JobStepCode.approve => 'aprobado',
          JobStepCode.deliver => 'retirada',
          _ => null,
        };
  return AgentTodayLine(
    icon: switch (said.step) {
      JobStepCode.finish => Icons.check_circle_outline,
      JobStepCode.decline => Icons.do_not_disturb_on_outlined,
      JobStepCode.approve => Icons.thumb_up_outlined,
      JobStepCode.deliver => Icons.pedal_bike_outlined,
      JobStepCode.start => Icons.play_circle_outline,
      _ => Icons.pause_circle_outline,
    },
    title: person,
    heading: unsure == null ? null : '$person, $unsure',
    label: visit != null
        ? agentTodayVisitLabel(visit, now: now)
        : after == null
            ? 'Falta en la tabla'
            : 'Por confirmar',
    facts: [
      if (visit != null)
        AgentTodayFact(_lower(agentTodayVisitLabel(visit, now: now)),
            urgent: _isToday(visit, now)),
      // Con visita, la etiqueta es la hora en que viene.
      if (visit != null && unsure != null)
        const AgentTodayFact('por confirmar'),
      if (after?.at case final at?)
        AgentTodayFact('escribió ${agentTodayWhen(at, now: now)}',
            urgent: true),
      AgentTodayFact(_saidFact(said, now)),
      if (job.statusName case final name?) AgentTodayFact('Tabla: $name'),
      if (money > 0) AgentTodayFact(jobStepMoney(money), money: true),
    ],
    money: money > 0 ? money : null,
    primary: _jobStep(step),
    secondary: item.conversationId == null
        ? _openJob
        : const AgentTodayButton('Ver el chat', AgentTodayAction.reply),
  );
}

/// La bici que salió de un trabajo y no está en ninguno. «Recibir» abre uno
/// nuevo con ella y su cliente puestos; lo que se le había ofrecido la espera ahí.
AgentTodayLine _looseLine(
  AgentTodayItem item, {
  required AgentTodayLooseBike loose,
  required DateTime now,
  required bool inCard,
}) {
  final number = item.job?.number;
  final left = loose.leftAt;
  return AgentTodayLine(
    icon: Icons.pedal_bike_outlined,
    title: _join([if (!inCard) item.customerFirstName, loose.bike]),
    label: 'Sin trabajo',
    facts: [
      const AgentTodayFact('sin trabajo', urgent: true),
      if (loose.total case final total?)
        AgentTodayFact(jobStepMoney(total), money: true),
      if (loose.asks.isNotEmpty)
        AgentTodayFact(loose.asks.map(_lower).join(', '), inBody: true),
      if (number != null)
        AgentTodayFact(
          _join([
            'salió de $number',
            if (left != null) agentTodayWhen(left, now: now, clock: false),
          ], gap: ' '),
          inBody: true,
        ),
    ],
    money: loose.total,
    primary: const AgentTodayButton('Recibir', AgentTodayAction.receiveBike),
    secondary: item.conversationId != null
        ? _write
        : item.job == null
            ? null
            : _openJob,
  );
}

/// El presupuesto que le pareció caro al cliente, con lo que quedaría para
/// después y en cuánto. El botón abre la hoja con eso ya apagado.
AgentTodayLine _adjustLine(
  AgentTodayItem item, {
  required AgentTodaySaid? said,
  required AgentTodayJob job,
  required DateTime now,
}) {
  final ask = item.ask;
  final visit = item.visit;
  final who = item.customerFirstName;
  final after = ask?.totalAfter;
  final without = jobQuoteWithout(ask?.leaves ?? const []);
  return AgentTodayLine(
    icon: Icons.tune_rounded,
    title: _askTitle(item) ??
        'Ajustar el presupuesto de ${who ?? job.number ?? 'un cliente'}',
    label: visit != null
        ? agentTodayVisitLabel(visit, now: now)
        : ask?.agreed ?? false
            ? 'Aprobó una parte'
            : 'Le pareció caro',
    facts: [
      if (visit != null && _isToday(visit, now))
        AgentTodayFact(_lower(agentTodayVisitLabel(visit, now: now)),
            urgent: true),
      if (job.total > 0)
        AgentTodayFact(
          after == null
              ? jobStepMoney(job.total)
              : '${jobStepMoney(job.total)} → ${jobStepMoney(after)}',
          money: true,
        ),
      if (said != null)
        AgentTodayFact(_saidFact(said, now, agreed: ask?.agreed ?? false)),
      if (without != null) AgentTodayFact(without),
    ],
    money: job.total > 0 ? job.total : null,
    change: without == null || after == null
        ? null
        : AgentTodayChange(
            name: agentTodaySentence(without),
            amount: after - job.total,
            totalBefore: job.total,
            totalAfter: after,
          ),
    primary: _jobStep(JobStepCode.adjustQuote),
    secondary: item.conversationId == null
        ? _openJob
        : const AgentTodayButton('Ver el chat', AgentTodayAction.reply),
  );
}

/// Lo acordado en el chat con líneas: las que el trabajo no tiene, o las que
/// cambian de precio. Con varias, el nombre es el de la primera y cuántas más.
AgentTodayChange? _change(AgentTodayItem item) {
  final ask = item.ask;
  if (ask == null) return null;
  final adds = ask.lines.isNotEmpty;
  final lines = adds ? ask.lines : ask.changes;
  if (lines.isEmpty) return null;
  final first = lines.first;
  final only = lines.length == 1;
  final quantity = first.quantity == first.quantity.roundToDouble()
      ? '${first.quantity.round()}'
      : '${first.quantity}';
  final after = ask.totalAfter;
  final before = item.job?.total ?? 0;
  return AgentTodayChange(
    name: _join([
      only && first.quantity != 1 ? '$quantity × ${first.name}' : first.name,
      if (!only) 'y ${lines.length - 1} más',
    ], gap: ' '),
    amount: ask.delta,
    from: !adds && only ? first.previousPrice : null,
    to: !adds && only ? first.unitPrice : null,
    // Un trabajo que todavía no tiene precio no «sube» de cero.
    totalBefore: after == null || before <= 0 ? null : before,
    totalAfter: after,
  );
}

/// `sin hacer: cadena y 2 más`. Nunca «pendiente» con su monto: al lado de lo
/// que se cobra se lee como deuda.
String agentTodayPendingFact(AgentTodayPending pending) =>
    _named(pending.untold ? 'sin ofrecer:' : 'sin hacer:', pending);

/// `falta: patines de freno`: lo pide el diagnóstico y nadie lo puso. Abierta,
/// la fila lo muestra entero.
AgentTodayFact _missingFact(AgentTodayPending missing) =>
    AgentTodayFact(_named('falta:', missing), urgent: true, inBody: true);

String _named(String lead, AgentTodayPending pending) {
  final rest = pending.lines.length - 1;
  return _join([
    lead,
    _lower(pending.lines.first.name),
    if (rest > 0) 'y $rest más',
  ], gap: ' ');
}

/// El encabezado de lo que quedó sin hacer: si nadie se lo ofreció, se dice una
/// vez ahí y no en cada línea.
String agentTodayPendingTitle(AgentTodayPending pending) =>
    pending.untold ? 'Quedó sin hacer y no se le ofreció' : 'Quedó sin hacer';

/// `2 × Centrado de rueda`.
String agentTodayPendingName(AgentTodayPendingLine line) {
  final quantity = line.quantity;
  if (quantity == 1) return line.name;
  final count = quantity == quantity.roundToDouble()
      ? '${quantity.round()}'
      : '$quantity';
  return '$count × ${line.name}';
}

/// Por qué, y si nadie se lo ofreció: `gastada · no se le ofreció`,
/// `gastados adelante y atrás`.
String agentTodayPendingDetail(
  AgentTodayPending pending,
  AgentTodayPendingLine line,
) =>
    _join([
      if (line.reason case final reason?)
        _join([
          _lower(reason),
          if (line.detail case final detail?) _lower(detail),
        ], gap: ' '),
      if (!line.told && !pending.untold) 'no se le ofreció',
    ]);

/// Lo que le falta a la bici de una fila, con su encabezado y su enlace.
@immutable
class AgentTodayLack {
  const AgentTodayLack(this.lines, {required this.title, this.add});

  final AgentTodayPending lines;
  final String title;

  /// Nulo si el botón de la fila ya lleva a agregarlo.
  final AgentTodayButton? add;
}

/// Al retirar, lo que quedó sin hacer: quien ya se la llevó no está en el
/// mesón. Antes, lo que pide el diagnóstico y nadie puso.
AgentTodayLack? agentTodayLack(AgentTodayItem item) {
  // A quien le pareció caro no se le suma.
  if (item.said?.step == JobStepCode.adjustQuote) return null;
  if (item.missing case final missing?) {
    final stage = item.job?.stage;
    return AgentTodayLack(
      missing,
      title: 'El diagnóstico pide, y no está',
      add: item.kind == AgentTodayKind.jobQuote && missing.sentAt != null
          ? null
          : stage == 'recepcion' || stage == 'con_cliente'
              ? agentTodayAddToQuote
              : agentTodayAddPending,
    );
  }
  final pending = item.pending;
  if (pending == null || item.said?.step == JobStepCode.deliver) return null;
  return AgentTodayLack(
    pending,
    title: agentTodayPendingTitle(pending),
    add: agentTodayAddPending,
  );
}

/// Lo que se dijo en el chat, para leerlo antes de apretar: los mensajes que
/// sostienen lo que leyó Claude; si no leyó nada, lo que escribió quien viene o
/// quien espera respuesta.
List<AgentTodayMessage> agentTodayMessages(AgentTodayItem item) {
  final read = item.ask?.messages ?? const <AgentTodayMessage>[];
  if (read.isNotEmpty) return read;
  final said = item.said;
  if (said?.text case final text?) {
    return [
      AgentTodayMessage(
        text: text,
        at: said!.at,
        by: said.by,
        fromCustomer: said.fromCustomer,
      ),
    ];
  }
  final visit = item.visit;
  if (visit?.said case final text?) {
    return [
      AgentTodayMessage(text: text, at: visit!.saidAt, fromCustomer: true),
    ];
  }
  if (item.part?.heard case final heard?) {
    return [AgentTodayMessage(text: heard.text, at: heard.at, by: heard.by)];
  }
  final chat = item.chat;
  final waits = item.kind == AgentTodayKind.jobReply ||
      item.kind == AgentTodayKind.chatReply;
  if (chat?.text case final text? when waits) {
    return [
      AgentTodayMessage(
        text: text,
        at: chat!.at,
        fromCustomer: chat.fromCustomer,
      ),
    ];
  }
  return const [];
}

/// Quién lo escribió y cuándo: `Ana · el lunes 18:56`, `Taller · hoy 14:31`.
String agentTodayMessageLabel(
  AgentTodayMessage message,
  AgentTodayItem item, {
  required DateTime now,
}) {
  final at = message.at;
  return _join([
    message.fromCustomer
        ? item.customerFirstName ?? 'Cliente'
        : message.by ?? 'Taller',
    if (at != null)
      '${agentTodayWhen(at, now: now, clock: false)} ${agentTodayClock(at)}',
  ]);
}

/// Lo que toca ahora. Quien dijo una hora exacta y está por llegar pasa
/// adelante; una franja («en la mañana») no, porque taparía la lista hasta que
/// llegue.
///
/// Cuando la base ya la ordenó por lo que pesa, es la primera de las cinco.
AgentTodayCard? agentTodayLead(AgentToday today, {required DateTime now}) {
  final cards = today.cards;
  if (today.byWeight) {
    return cards.where((card) => card.item.isTop).firstOrNull;
  }
  for (final card in cards) {
    if (agentTodayIsDueNow(card.item, now: now)) return card;
  }
  // Cerca del cierre manda la caja: lo que sigue esperando puede ser mañana.
  for (final card in cards) {
    if (card.item.kind == AgentTodayKind.cashCount &&
        card.group == AgentTodayGroup.first &&
        (card.item.cash?.closing ?? true)) {
      return card;
    }
  }
  for (final card in cards) {
    if (card.item.kind == AgentTodayKind.sourceDown ||
        card.item.kind == AgentTodayKind.cashCount) {
      continue;
    }
    if (card.group == AgentTodayGroup.first ||
        card.group == AgentTodayGroup.workshop) {
      return card;
    }
  }
  return null;
}

/// Lo que va a la derecha del título de cada parte: cuántas son, cuánto se
/// cobra a quienes vienen, o el flete de lo que está en camino.
String agentTodayGroupCount(
  AgentTodayGroup group,
  List<AgentTodayCard> cards, {
  required DateTime now,
}) {
  final total = switch (group) {
    AgentTodayGroup.pickup || AgentTodayGroup.coming => cards.fold<double>(
        0,
        (sum, card) => sum + (agentTodayLine(card.item, now: now).money ?? 0),
      ),
    _ => 0.0,
  };
  if (total <= 0) return '${cards.length}';
  return group == AgentTodayGroup.coming
      ? 'Flete ${jobStepMoney(total)}'
      : '${cards.length} · ${jobStepMoney(total)}';
}

/// `Chat: terminada 14:30`.
String _saidFact(AgentTodaySaid said, DateTime now, {bool agreed = false}) {
  final at = said.at;
  final when = at == null
      ? null
      : _sameDay(shopTime(at), shopTime(now))
          ? agentTodayClock(at)
          : agentTodayWhen(at, now: now);
  return _join([
    'Chat:',
    switch (said.step) {
      JobStepCode.finish => 'terminada',
      JobStepCode.decline => 'no acepta',
      JobStepCode.approve => 'aprobado',
      JobStepCode.deliver => 'entregada',
      JobStepCode.start => 'empezada',
      JobStepCode.missingPart => 'falta un repuesto',
      JobStepCode.pause => 'en pausa',
      JobStepCode.adjustQuote => agreed ? 'aprobó lo demás' : 'le pareció caro',
      _ => said.step.label.toLowerCase(),
    },
    when,
  ], gap: ' ');
}

/// El encabezado de cada parte del día. Las horas salen de la historia del
/// taller: hasta cuándo casi no llega nadie y a qué hora se retira más.
String agentTodayGroupTitle(
  AgentTodayGroup group,
  AgentToday today, {
  required DateTime now,
}) {
  final clock = shopTime(now);
  final sameDay = _sameDay(clock, today.day);
  bool ahead(int? hour) => sameDay && hour != null && clock.hour < hour;
  switch (group) {
    case AgentTodayGroup.first:
      return ahead(today.quietUntil)
          ? 'Antes de las ${today.quietUntil}'
          : 'Ahora';
    case AgentTodayGroup.pickup:
      // Con uno que viene otro día, o que no ha dicho cuándo, el título y su
      // monto dirían algo que no es.
      final items = today.of(group);
      final dated = items.isNotEmpty &&
          items.every((item) =>
              item.visit != null &&
              _sameDay(shopTime(item.visit!.from), clock));
      return dated ? 'Vienen hoy' : 'Para retirar';
    case AgentTodayGroup.workshop:
      if (ahead(today.busiest)) {
        return 'En el taller, antes de las ${today.busiest}';
      }
      return today.closesAt != null && now.isBefore(today.closesAt!) && sameDay
          ? 'En el taller, antes de cerrar'
          : 'En el taller';
    case AgentTodayGroup.bank:
      return 'Banco';
    case AgentTodayGroup.calm:
      return 'Con calma';
    case AgentTodayGroup.coming:
      return 'En camino';
  }
}

/// Lo que se hizo solo, en una línea.
String agentTodayEventText(AgentTodayEvent event) {
  final who = event.customerName?.trim().split(RegExp(r'\s+')).first;
  final to = who == null || who.isEmpty ? '' : ' a $who';
  return switch (event.what) {
    'reply' => 'Claude respondió$to',
    'chat' => event.title ?? 'Claude registró un chat',
    _ => switch (event.kind) {
        'received' => 'Aviso de recepción$to',
        'quote' || 'quote_ready' || 'quote_sent' => 'Presupuesto$to',
        'ready' => 'Aviso de retiro$to',
        'delivered' => 'Aviso de entrega$to',
        'review' || 'review_request' => 'Pedido de reseña$to',
        'document' => 'Documento$to',
        _ => 'Aviso$to',
      },
  };
}

/// Qué se hizo: de lo de un cliente o un proveedor, la base guarda sólo de quién
/// era («Ana · Trek 820»).
String agentTodayDoneText(AgentTodayDone done) {
  final title = done.title;
  final supplier = switch (done.kind) {
    AgentTodayKind.orderEnter => 'Caja de',
    AgentTodayKind.orderPay || AgentTodayKind.orderNote => 'Transferencia a',
    _ => null,
  };
  if (supplier != null) return '$supplier $title';
  final customer = switch (done.kind) {
    AgentTodayKind.jobReply || AgentTodayKind.chatReply => 'Respuesta a',
    AgentTodayKind.jobQuote ||
    AgentTodayKind.jobNoAnswer ||
    AgentTodayKind.jobOpenQuote ||
    AgentTodayKind.webQuote =>
      'Presupuesto de',
    AgentTodayKind.jobDiagnose => 'Diagnóstico de',
    AgentTodayKind.jobWorkshop || AgentTodayKind.jobPaused => 'Reparación de',
    AgentTodayKind.jobPickup ||
    AgentTodayKind.jobUnclaimed ||
    AgentTodayKind.webPickup =>
      'Retiro de',
    AgentTodayKind.visit => 'Visita de',
    AgentTodayKind.webStock ||
    AgentTodayKind.webTransfer ||
    AgentTodayKind.webReceipt ||
    AgentTodayKind.webPrepare =>
      'Pedido web de',
    AgentTodayKind.partWhich => 'Repuesto de',
    AgentTodayKind.transferIn => 'Transferencia de',
    _ => null,
  };
  // De una persona va sólo su primer nombre. Con más palabras ya es una frase:
  // «Marcar entregada la Trek 820».
  return customer == null || title.split(' · ').first.contains(' ')
      ? title
      : '$customer $title';
}

/// Los pagos que va a contestar la próxima cartola, en su línea.
String agentTodayStatementTitle(AgentTodayStatementWait waiting) =>
    waiting.items.length == 1
        ? '1 espera la cartola'
        : '${waiting.items.length} esperan la cartola';

String agentTodayStatementTotal(AgentTodayStatementWait waiting) =>
    cashMoney(waiting.total);

/// Hasta dónde se sabe del banco: `Cartola hasta el 16 dic`.
String? agentTodayStatementThrough(AgentTodayStatementWait waiting) =>
    switch (waiting.through) {
      final day? => 'Cartola hasta el ${aheadShortDay(day)}',
      null => null,
    };

/// Con qué dato se dio por hecho, y de cuándo: «La ficha dice Trek Marlin 5
/// · hoy 11:20».
String? agentTodayProof(AgentTodayDone done, {required DateTime now}) {
  final proof = done.proof;
  if (proof == null) return null;
  final at = done.proofAt;
  return _join([proof, if (at != null) agentTodayWhen(at, now: now)]);
}

/// Llegar ocurre una vez: «llegó ayer», no «llegó desde ayer».
String _arrived(DateTime at, DateTime now) =>
    'llegó ${agentTodaySince(at, now: now).replaceFirst('desde ', '')}';

/// `hoy 13:55`, `ayer 13:55`, `el lunes`, `el 26 nov`.
String agentTodayWhen(DateTime at, {required DateTime now, bool clock = true}) {
  final local = shopTime(at);
  final days = _daysBetween(local, shopTime(now));
  final hour = clock ? ' ${agentTodayClock(at)}' : '';
  return switch (days) {
    0 => 'hoy$hour',
    1 => 'ayer$hour',
    > 1 && < 7 => 'el ${_weekdays[local.weekday - 1]}',
    _ => 'el ${local.day} ${_months[local.month - 1]}',
  };
}

/// `hoy`, `desde ayer`, `hace 3 días`, `hace 2 semanas`, `hace 4 meses`.
String agentTodaySince(DateTime at, {required DateTime now}) {
  final days = _daysBetween(shopTime(at), shopTime(now));
  if (days <= 0) return 'hoy';
  if (days == 1) return 'desde ayer';
  if (days < 14) return 'hace $days días';
  if (days < 60) return 'hace ${days ~/ 7} semanas';
  if (days < 365) return 'hace ${days ~/ 30} meses';
  final years = days ~/ 365;
  return years == 1 ? 'hace más de un año' : 'hace más de $years años';
}

/// `Viene a las 17:00`, `Viene en la mañana`, `Viene mañana en la tarde`, o
/// `Quedó de venir a las 17:00` cuando la hora ya pasó. Con «voy en camino» la
/// franja parte cuando lo escribió, que no es una hora que haya dicho: `Viene
/// antes de las 19:00`.
String agentTodayVisitLabel(AgentTodayVisit visit,
    {required DateTime now, bool missed = false}) {
  final from = shopTime(visit.from);
  final to = shopTime(visit.to);
  final days = -_daysBetween(from, shopTime(now));
  final length = visit.to.difference(visit.from);
  final day = switch (days) {
    <= 0 => '',
    1 => 'mañana',
    < 7 => 'el ${_weekdays[from.weekday - 1]}',
    _ => 'el ${from.day} ${_months[from.month - 1]}',
  };
  final saidAt = visit.saidAt;
  final String part;
  if (length == Duration.zero) {
    part = 'a las ${agentTodayClock(visit.from)}';
  } else if (length < const Duration(hours: 6) &&
      saidAt != null &&
      visit.from.difference(saidAt).abs() <= const Duration(minutes: 5)) {
    part = 'antes de las ${agentTodayClock(visit.to)}';
  } else if (visit.isPrecise) {
    part =
        'entre ${agentTodayClock(visit.from)} y ${agentTodayClock(visit.to)}';
  } else if (length >= const Duration(hours: 6)) {
    part = day.isEmpty ? 'hoy' : '';
  } else if (to.hour <= 13) {
    part = 'en la mañana';
  } else if (from.hour >= 14) {
    part = 'en la tarde';
  } else {
    part =
        'entre ${agentTodayClock(visit.from)} y ${agentTodayClock(visit.to)}';
  }
  if (missed) return _join(['Quedó', part], gap: ' ');
  final passed = now.isAfter(visit.to.add(const Duration(minutes: 15)));
  return _join([passed ? 'Quedó de venir' : 'Viene', day, part], gap: ' ');
}

String agentTodayClock(DateTime at) {
  final local = shopTime(at);
  return '${local.hour}:${local.minute.toString().padLeft(2, '0')}';
}

/// El día de apertura es una fecha civil del taller, no del dispositivo.
String agentTodayDeferLabel(DateTime day, DateTime? nextDay) {
  if (nextDay == null) return 'Dejar para después';
  final days = _daysBetween(day, nextDay);
  if (days == 1) return 'Dejar para mañana';
  if (days > 1 && days < 7) {
    return 'Dejar para el ${_weekdays[nextDay.weekday - 1]}';
  }
  return 'Dejar para el ${nextDay.day} ${_months[nextDay.month - 1]}';
}

/// `miércoles 16 de diciembre`.
String agentTodayDate(DateTime day) =>
    '${_weekdays[day.weekday - 1]} ${day.day} de ${_monthsLong[day.month - 1]}';

String agentTodayGreeting(DateTime now) {
  final hour = shopTime(now).hour;
  if (hour < 12) return 'Buenos días';
  if (hour < 20) return 'Buenas tardes';
  return 'Buenas noches';
}

/// Quien viene a una hora exacta ya está por llegar, o no llegó.
bool agentTodayIsDueNow(AgentTodayItem item, {required DateTime now}) {
  final visit = item.visit;
  return visit != null && visit.isPrecise && _visitIsNow(visit, now);
}

bool _isToday(AgentTodayVisit visit, DateTime now) =>
    _sameDay(shopTime(visit.from), shopTime(now));

bool _visitIsNow(AgentTodayVisit visit, DateTime now) =>
    _isToday(visit, now) &&
    (visit.isPrecise
        ? now.isAfter(visit.from.subtract(const Duration(minutes: 45)))
        : now.isAfter(visit.to));

/// WhatsApp deja escribir libre hasta 24 horas después del último mensaje del
/// cliente; después sólo salen plantillas.
String? _replyWindow(AgentTodayChat? chat, DateTime now) {
  if (chat == null || chat.channel != 'whatsapp') return null;
  final left = chat.at.add(const Duration(hours: 24)).difference(now);
  if (left.isNegative) return 'sólo con plantilla';
  if (left.inMinutes < 60) return 'quedan ${left.inMinutes} min';
  return 'quedan ${left.inHours} h';
}

/// Alguien espera que le contesten: se hace en su ficha, sin salir de «Hoy».
bool agentTodayAnswersHere(AgentTodayItem item) =>
    (item.kind == AgentTodayKind.jobReply ||
        item.kind == AgentTodayKind.chatReply) &&
    item.conversationId != null;

/// `Para el lunes`, `Era para ayer`.
String agentTodayDeadline(DateTime deadline, {required DateTime now}) =>
    _deadline(deadline, now);

/// Lo que Claude entendió que hay que contestar.
String? agentTodayAskTitle(AgentTodayItem item) => _askTitle(item);

/// El título que Claude escribió, sin el número del trabajo: en la fila ya se
/// ve de quién es.
String? _askTitle(AgentTodayItem item) {
  final title = item.ask?.title;
  if (title == null) return null;
  final clean = title
      .replaceAll(
          RegExp(
              r'\s*\(?\b(?:a|al|en|del|de|para)?\s*(?:trabajo\s+)?[A-Z]{2}-\d+\)?'),
          '')
      .trim();
  return clean.isEmpty ? title : clean;
}

String _workshopStatus(String? code) => switch (code) {
      'COMENZAR' => 'En la cola',
      'EN_CURSO' => 'En curso',
      'EN_PAUSA' => 'En pausa',
      'ESPERANDO_REPUESTOS' => 'Esperando repuestos',
      'CONTACTAR' => 'Por contactar',
      'DIAGNOSTICO' => 'En diagnóstico',
      'PENDIENTE' => 'Recibida',
      _ => 'En el taller',
    };

AgentTodayButton _jobStep(JobStepCode step) =>
    AgentTodayButton(agentTodayStepLabel(step), AgentTodayAction.jobStep,
        step: step);

String _pendingStep(JobStepCode step) => switch (step) {
      JobStepCode.diagnose => 'Por diagnosticar',
      JobStepCode.prepareQuote => 'Falta el presupuesto',
      JobStepCode.sendQuote => 'Presupuesto por enviar',
      JobStepCode.resendQuote => 'Presupuesto por reenviar',
      JobStepCode.approve => 'Aprobación pendiente',
      JobStepCode.approveChange => 'Cambio por aprobar',
      JobStepCode.askChange => 'Cambio por consultar',
      JobStepCode.notifyChange => 'Cambio por avisar',
      JobStepCode.release || JobStepCode.pickedUp => 'Por retirar',
      JobStepCode.decline => 'Rechazo por registrar',
      JobStepCode.start => 'Por comenzar',
      JobStepCode.finish => 'Por terminar',
      JobStepCode.resume => 'Por reanudar',
      JobStepCode.partArrived => 'Repuesto pendiente',
      JobStepCode.contacted => 'Contacto pendiente',
      JobStepCode.collect => 'Por cobrar',
      JobStepCode.deliver => 'Por entregar',
      _ => step.label,
    };

AgentTodayButton? _workshopButton(AgentTodayJob? job) {
  if (job == null) return null;
  // Compatibilidad con filas sin plan. El comando siempre vuelve a leerlo.
  final step = job.step ??
      switch (job.status) {
        'COMENZAR' => JobStepCode.start,
        'EN_CURSO' => JobStepCode.finish,
        'EN_PAUSA' => JobStepCode.resume,
        'ESPERANDO_REPUESTOS' => JobStepCode.partArrived,
        _ => null,
      };
  return switch (step) {
    null => null,
    JobStepCode.approve ||
    JobStepCode.approveChange =>
      AgentTodayButton('Registrar', AgentTodayAction.jobStep, step: step),
    _ => _jobStep(step),
  };
}

/// Un paso del taller con un nombre que cabe en la columna de botones y se
/// entiende sin la fase al lado.
String agentTodayStepLabel(JobStepCode step) => switch (step) {
      JobStepCode.prepareQuote => 'Presupuestar',
      JobStepCode.approve => 'Aprobó',
      JobStepCode.undoApproval => 'Deshacer',
      _ => step.label,
    };

String _deadline(DateTime deadline, DateTime now) {
  final local = shopTime(deadline);
  final days = -_daysBetween(local, shopTime(now));
  // Las 0:00 son un día sin hora: vence cuando ese día termina.
  final dayOnly = local.hour == 0 && local.minute == 0;
  final clock = dayOnly ? '' : ' ${agentTodayClock(deadline)}';
  if (dayOnly ? days < 0 : deadline.isBefore(now)) {
    return 'Era para ${agentTodayWhen(deadline, now: now, clock: !dayOnly)}';
  }
  return switch (days) {
    0 => 'Para hoy$clock',
    1 => 'Para mañana$clock',
    < 7 => 'Para el ${_weekdays[local.weekday - 1]}$clock',
    _ => 'Para el ${local.day} ${_months[local.month - 1]}',
  };
}

/// Hasta qué hora se puede empezar hoy y llegar a tiempo, si no se ha empezado.
DateTime? _startBy(AgentTodayItem item, DateTime now) {
  if (item.job?.status == 'EN_CURSO') return null;
  for (final reason in item.weight?.why ?? const <AgentTodayReason>[]) {
    final by = reason.by;
    if (by != null &&
        by.isAfter(now) &&
        _sameDay(shopTime(by), shopTime(now))) {
      return by;
    }
  }
  return null;
}

/// Un día sin hora: lo que Claude leyó que se prometió.
String _dueDay(DateTime day, DateTime now) {
  final today = shopTime(now);
  final difference = DateTime(day.year, day.month, day.day)
      .difference(DateTime(today.year, today.month, today.day))
      .inDays;
  return switch (difference) {
    0 => 'para hoy',
    1 => 'para mañana',
    -1 => 'prometido para ayer',
    < 0 => 'prometido para el ${day.day} ${_months[day.month - 1]}',
    _ => 'para el ${day.day} ${_months[day.month - 1]}',
  };
}

String _dueMoment(DateTime due, DateTime now) {
  final days = _daysBetween(shopTime(due), shopTime(now));
  if (due.isBefore(now)) return 'venció ${agentTodayWhen(due, now: now)}';
  return switch (days) {
    0 => 'vence hoy ${agentTodayClock(due)}',
    -1 => 'vence mañana',
    _ => 'vence el ${shopTime(due).day} ${_months[shopTime(due).month - 1]}',
  };
}

/// `para Héctor y Martín`: quién espera algo de ese pedido.
AgentTodayFact? _waiting(AgentTodayOrder? order) {
  final names = order?.waiting ?? const <String>[];
  if (names.isEmpty) return null;
  final who = names.length == 1
      ? names.single
      : names.length > 3
          ? '${names.length} trabajos'
          : '${names.sublist(0, names.length - 1).join(', ')} y ${names.last}';
  return AgentTodayFact('para $who', urgent: true);
}

String _products(int count) => count == 1 ? '1 producto' : '$count productos';

String _join(List<String?> parts, {String gap = ' · ', String fallback = ''}) {
  final present = [
    for (final part in parts)
      if (part != null && part.trim().isNotEmpty) part.trim(),
  ];
  return present.isEmpty ? fallback : present.join(gap);
}

/// Con mayúscula al comienzo, como parte un renglón.
String agentTodaySentence(String text) =>
    text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);

String _lower(String text) =>
    text.isEmpty ? text : text[0].toLowerCase() + text.substring(1);

/// El comienzo de [text], sin partir una palabra: `ya está pedido, llega…`.
String _brief(String text, int length) {
  if (text.length <= length) return text;
  final cut = text.lastIndexOf(' ', length);
  return '${text.substring(0, cut > 0 ? cut : length)}…';
}

/// Días de calendario desde [from] hasta [to]: positivo si [from] ya pasó.
int _daysBetween(DateTime from, DateTime to) =>
    DateTime.utc(to.year, to.month, to.day)
        .difference(DateTime.utc(from.year, from.month, from.day))
        .inDays;

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

const _weekdays = [
  'lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado', 'domingo', //
];
const _months = [
  'ene', 'feb', 'mar', 'abr', 'may', 'jun', //
  'jul', 'ago', 'sep', 'oct', 'nov', 'dic',
];
const _monthsLong = [
  'enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', //
  'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre',
];
