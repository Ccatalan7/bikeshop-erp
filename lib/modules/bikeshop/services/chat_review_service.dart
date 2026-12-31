import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/services/tenant_service.dart';
import '../models/job_next_step.dart' show JobStepCode;
import 'job_approval_service.dart' show JobApprovalChannel;

/// Cómo trabaja Claude en los chats de WhatsApp de un taller
/// (`company_settings.chat_review_mode`, 20261203010000).
enum ChatReviewMode {
  /// Registra solo lo que quedó claro; lo dudoso lo deja «Por revisar».
  act('act', 'Actúa solo'),

  /// Sólo propone: una persona aplica o descarta.
  shadow('shadow', 'Sólo propone'),

  /// No lee los chats.
  off('off', 'Apagado');

  const ChatReviewMode(this.code, this.label);

  final String code;
  final String label;

  static ChatReviewMode fromCode(Object? code) => values.firstWhere(
        (mode) => mode.code == code,
        orElse: () => ChatReviewMode.off,
      );
}

/// Lo que Claude puede hacer solo, de a un tipo (`claude_act_<tipo>`,
/// 20261231120000): quién hace qué en el chat, y en qué queda el trabajo.
enum ClaudeActType {
  approval('approval', 'El cliente aprueba por escrito', 'Comenzar'),
  deadline('deadline', 'El taller acuerda la entrega', 'Plazo'),
  start('start', 'El taller escribe «la estoy reparando»', 'En curso'),
  finish('finish', 'El taller escribe «ya está lista»', 'Terminado',
      issues: 'factura'),
  readyButton('ready_button', 'El taller toca «Lista para retiro»', 'Terminado',
      issues: 'factura'),
  paidGone('paid_gone', 'Paga en el local una bici lista', 'Entregada',
      issues: 'comprobante'),
  deliver('deliver', 'El cliente dice que ya la tiene, pagada', 'Entregada',
      issues: 'comprobante');

  const ClaudeActType(this.code, this.label, this.leaves, {this.issues});

  final String code;

  /// Quién hace qué en el chat.
  final String label;

  /// Su clave en los ajustes del taller.
  String get setting => 'claude_act_$code';

  /// En qué queda el trabajo.
  final String leaves;

  /// El documento que sale con ese cambio.
  final String? issues;

  static ClaudeActType? fromCode(Object? code) {
    for (final type in values) {
      if (type.code == code) return type;
    }
    return null;
  }
}

/// Un tipo, si está prendido y cómo le ha ido.
class ClaudeAct {
  const ClaudeAct({
    required this.type,
    required this.on,
    this.recent = const [],
    this.rested = false,
    this.restedAt,
    this.would = 0,
    this.wouldRight = 0,
  });

  final ClaudeActType type;
  final bool on;

  /// Cuántas veces hacia atrás se miran para volver a proponer.
  static const int window = 20;

  /// Las últimas [window] veces, de la más antigua a la más nueva: falso es
  /// una que alguien deshizo.
  final List<bool> recent;

  /// Se apagó sola, porque la deshicieron, y desde cuándo.
  final bool rested;
  final DateTime? restedAt;

  /// Apagada, cuántas veces lo habría hecho, y en cuántas la persona hizo
  /// justo eso.
  final int would;
  final int wouldRight;

  int get undone => recent.where((kept) => !kept).length;

  /// Se apagó sola hace menos de tres días: todavía es novedad.
  bool justRested(DateTime now) =>
      rested &&
      restedAt != null &&
      now.difference(restedAt!) < const Duration(days: 3);

  static ClaudeAct? fromMap(Object? raw) {
    final map = _map(raw);
    final type = ClaudeActType.fromCode(map['type']);
    if (type == null) return null;
    return ClaudeAct(
      type: type,
      on: map['on'] == true,
      recent: [
        for (final mark in (_text(map['recent']) ?? '').split(''))
          if (mark.isNotEmpty) mark == '1',
      ],
      rested: map['rested'] == true,
      restedAt: _instant(map['rested_at']),
      would: _number(map['would'])?.round() ?? 0,
      wouldRight: _number(map['would_right'])?.round() ?? 0,
    );
  }
}

enum ChatReviewKind {
  quoteApproval('quote_approval'),
  deadline('deadline'),
  task('task');

  const ChatReviewKind(this.code);

  final String code;

  static ChatReviewKind? fromCode(Object? code) {
    for (final kind in values) {
      if (kind.code == code) return kind;
    }
    return null;
  }
}

enum ChatReviewState {
  proposed('proposed'),
  applied('applied'),
  skipped('skipped'),
  undone('undone'),
  failed('failed');

  const ChatReviewState(this.code);

  final String code;

  static ChatReviewState fromCode(Object? code) => values.firstWhere(
        (state) => state.code == code,
        orElse: () => ChatReviewState.proposed,
      );
}

/// Lo que una persona hace con una acción de Claude
/// (`chat_review_action_command_v1`).
enum ChatReviewCommand {
  apply('apply'),
  dismiss('dismiss'),
  undo('undo'),

  /// El adicional va a un presupuesto que el cliente ya aprobó con el botón:
  /// se reabre, con el motivo, para poder agregarle las líneas.
  reopenForLines('reopen_for_lines'),

  /// El mecánico guardó en el trabajo las líneas del adicional.
  linesAdded('lines_added');

  const ChatReviewCommand(this.code);

  final String code;
}

/// Una línea acordada por chat: un adicional («caliper $10.000»), o el precio
/// nuevo de una que el trabajo ya tiene («el centrado pasaría de $5.000 a
/// $8.000»).
class ChatReviewLine {
  const ChatReviewLine({
    required this.name,
    required this.quantity,
    required this.unitPrice,
    this.sku,
    this.lineId,
    this.previousPrice,
  });

  final String name;
  final double quantity;
  final double unitPrice;

  /// El código del producto o servicio del catálogo, si Claude lo encontró
  /// al buscar: «Agregar al trabajo» deja ese producto y no una línea libre.
  final String? sku;

  /// La línea del trabajo que cambia de precio, y cuánto costaba.
  final String? lineId;
  final double? previousPrice;

  static ChatReviewLine? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final name = raw['nombre']?.toString().trim() ?? '';
    final quantity = _number(raw['cantidad']);
    final price = _number(raw['precio']);
    if (name.isEmpty || quantity == null || quantity <= 0 || price == null) {
      return null;
    }
    final sku = raw['sku']?.toString().trim() ?? '';
    return ChatReviewLine(
      name: name,
      quantity: quantity,
      unitPrice: price,
      sku: sku.isEmpty ? null : sku,
      lineId: _text(raw['linea']),
      previousPrice: _number(raw['antes']),
    );
  }
}

/// Una acción de Claude sobre un chat: el sí escrito a un presupuesto, la
/// entrega acordada o una tarea, con el mensaje que la prueba.
class ChatReviewItem {
  const ChatReviewItem({
    required this.id,
    required this.kind,
    required this.state,
    required this.confidence,
    required this.quote,
    required this.reason,
    required this.createdAt,
    this.conversationId,
    this.appliedAt,
    this.appliedAuto = false,
    this.appliedByName,
    this.applyError,
    this.proposedDeadline,
    this.appliedDeadline,
    this.taskTitle,
    this.taskDetail,
    this.taskType,
    this.erpCheck,
    this.closedReason,
    this.step,
    this.lines = const [],
    this.changes = const [],
    this.ordered = const [],
    this.arrivesOn,
    this.supplierName,
    this.linesAdded = false,
    this.approvedTotal,
    this.movedToName,
    this.byButton = false,
    this.alreadyChannelLabel,
    this.skipReason,
    this.heldBy,
    this.undoNote,
    this.jobId,
    this.jobNumber,
    this.jobStatus,
    this.jobTotal,
    this.jobDeadline,
    this.jobQuotationStatus,
    this.bikeLabel,
    this.customerName,
    this.evidenceMessageId,
    this.evidenceAt,
    this.evidenceFromCustomer = true,
    this.taskId,
    this.taskStatus,
  });

  final String id;
  final ChatReviewKind kind;
  final ChatReviewState state;

  /// «alta», «media» o «baja».
  final String confidence;

  /// El texto del mensaje que justifica la acción, tal cual.
  final String quote;

  /// Por qué Claude la propuso, o qué falta cuadrar.
  final String reason;
  final DateTime createdAt;
  final String? conversationId;
  final DateTime? appliedAt;

  /// La aplicó Claude por su cuenta, no una persona.
  final bool appliedAuto;
  final String? appliedByName;
  final String? applyError;

  /// La entrega propuesta, en hora de Chile tal como quedó acordada.
  final DateTime? proposedDeadline;

  /// La entrega que quedó puesta al aplicar.
  final DateTime? appliedDeadline;
  final String? taskTitle;
  final String? taskDetail;

  /// De qué clase es la tarea: «adicional», «cambio», «ajustar», «pago»,
  /// «estado» u «otra».
  final String? taskType;

  /// Lo que Claude comprobó en el ERP antes de proponerla: el dato que
  /// muestra que todavía falta.
  final String? erpCheck;

  /// Por qué el ERP dio por hecha una tarea que Claude había creado: el pago
  /// quedó registrado («already_paid») o las líneas ya están en el trabajo
  /// («already_added»).
  final String? closedReason;

  /// En qué paso va el trabajo según el chat, cuando la tabla todavía no lo
  /// muestra (20261217040000).
  final JobStepCode? step;
  final List<ChatReviewLine> lines;

  /// Líneas que el trabajo ya tiene y cambian de precio.
  final List<ChatReviewLine> changes;

  /// Los repuestos que el taller dijo que ya pidió (20261231710000), para cuándo
  /// y a quién, si lo dijo.
  final List<String> ordered;
  final DateTime? arrivesOn;
  final String? supplierName;

  /// El mecánico ya guardó las líneas del adicional en el trabajo.
  final bool linesAdded;

  /// El total del presupuesto al momento de registrar el sí.
  final double? approvedTotal;

  /// El estado al que pasó el trabajo al registrar el sí («COMENZAR»), si
  /// estaba esperando la aprobación.
  final String? movedToName;

  /// El cliente ya había aprobado con el botón de WhatsApp: lo que hizo
  /// Claude fue sacar el trabajo de la espera.
  final bool byButton;

  /// El sí ya estaba registrado por otro canal (en persona, por teléfono…):
  /// Claude sólo sacó el trabajo de la espera (20261207090000).
  final String? alreadyChannelLabel;

  /// El sí ya constaba antes de esta nota, por el canal que fuera.
  bool get alreadyApproved => byButton || alreadyChannelLabel != null;

  String get _alreadyApprovedBy => byButton
      ? 'el cliente aprobó con el botón'
      : 'ya estaba aprobado · ${alreadyChannelLabel ?? ''}';

  /// Lo mismo, para el estado de la lista: «Aprobada con el botón».
  String get _alreadyApprovedState => byButton
      ? 'Aprobada con el botón'
      : 'Aprobada · ${alreadyChannelLabel ?? ''}';
  final String? skipReason;

  /// Claude estaba seguro y la base la dejó para una persona: por qué
  /// (`claude_act_hold_internal`).
  final String? heldBy;
  final String? undoNote;
  final String? jobId;
  final String? jobNumber;
  final String? jobStatus;
  final double? jobTotal;
  final DateTime? jobDeadline;
  final String? jobQuotationStatus;
  final String? bikeLabel;
  final String? customerName;
  final String? evidenceMessageId;
  final DateTime? evidenceAt;
  final bool evidenceFromCustomer;
  final String? taskId;
  final String? taskStatus;

  static ChatReviewItem? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final id = map['id']?.toString() ?? '';
    final kind = ChatReviewKind.fromCode(map['kind']);
    final createdAt = _instant(map['created_at']);
    if (id.isEmpty || kind == null || createdAt == null) return null;
    final payload = _map(map['payload']);
    final result = _map(map['result']);
    final job = _map(map['job']);
    final customer = _map(map['customer']);
    final evidence = _map(map['evidence']);
    final task = _map(map['task']);
    return ChatReviewItem(
      id: id,
      kind: kind,
      state: ChatReviewState.fromCode(map['state']),
      confidence: map['confidence']?.toString() ?? 'media',
      quote: map['quote']?.toString().trim() ?? '',
      reason: map['reason']?.toString().trim() ?? '',
      createdAt: createdAt,
      conversationId: _text(map['conversation_id']),
      appliedAt: _instant(map['applied_at']),
      appliedAuto: map['applied_auto'] == true,
      appliedByName: _text(map['applied_by_name']),
      applyError: _text(map['apply_error']),
      proposedDeadline: _wallTime(payload['plazo']),
      appliedDeadline: _instant(result['deadline']),
      taskTitle: _text(payload['tarea_titulo']),
      taskDetail: _text(payload['tarea_detalle']),
      taskType: _text(payload['tarea_tipo']),
      erpCheck: _text(payload['erp']),
      closedReason: _text(result['closed_reason']),
      step: JobStepCode.fromCode(payload['paso']),
      lines: _lines(payload['lineas']),
      changes: _lines(payload['cambios']),
      ordered: [
        if (payload['repuestos'] case final List parts)
          for (final part in parts)
            if (_text(_map(part)['nombre']) case final name?) name,
      ],
      arrivesOn: DateTime.tryParse('${payload['llega']}'),
      supplierName: _text(_map(payload['proveedor'])['nombre']),
      linesAdded: _text(result['lines_added_at']) != null,
      approvedTotal: _number(result['total']),
      movedToName: _text(result['moved_to_name']) ?? _text(result['moved_to']),
      byButton: result['by_button'] == true,
      alreadyChannelLabel: JobApprovalChannel.fromCode(
            _text(result['already_channel']),
          )?.label ??
          _text(result['already_channel']),
      skipReason: _text(result['skip_reason']),
      heldBy: _text(result['would']),
      undoNote: _text(result['undo_note']),
      jobId: _text(job['id']),
      jobNumber: _text(job['number']),
      jobStatus: _text(job['status']),
      jobTotal: _number(job['total']),
      jobDeadline: _instant(job['deadline']),
      jobQuotationStatus: _text(job['quotation_status']),
      bikeLabel: _text(job['bike']),
      customerName: _text(customer['name']),
      evidenceMessageId: _text(evidence['message_id']),
      evidenceAt: _instant(evidence['at']),
      evidenceFromCustomer: evidence['from'] != 'taller',
      taskId: _text(task['id']) ?? _text(result['task_id']),
      taskStatus: _text(task['status']),
    );
  }

  /// Espera a que una persona decida: lo propuso Claude y no cumplía las
  /// reglas para aplicarse solo, o falló al aplicarse.
  bool get needsReview =>
      state == ChatReviewState.proposed || state == ChatReviewState.failed;

  bool get isApplied => state == ChatReviewState.applied;

  /// Deshecho o descartado por una persona.
  bool get wasReverted =>
      state == ChatReviewState.undone ||
      (state == ChatReviewState.skipped && skipReason == null);

  /// No hubo nada que hacer: el ERP ya lo mostraba hecho (el trabajo ya
  /// partió, el pago ya está, el trabajo ya tenía esa entrega). No se muestra.
  bool get isNoOp => state == ChatReviewState.skipped && skipReason != null;

  /// Lo que se le dice a quien quiso aplicar algo que el ERP ya tenía.
  String get noOpMessage => switch (skipReason) {
        'already_paid' => 'El pago ya está registrado en el trabajo.',
        'already_added' => 'Esas líneas ya están en el trabajo.',
        'already_started' => 'El trabajo ya está en marcha: no falta nada.',
        'already_approved' => 'La aprobación ya estaba registrada.',
        'same_deadline' => 'El trabajo ya tiene esa entrega.',
        'job_closed' => 'El trabajo ya está cerrado.',
        'expired' => 'Esa fecha ya pasó.',
        'job_gone' => 'El trabajo ya no existe.',
        'already_moved' => 'La tabla ya muestra ese estado.',
        'already_ordered' => 'Ese repuesto ya no está por pedir.',
        'changed_since' => 'Esa línea ya tiene otro precio.',
        'seen_gone' => 'Ya no hace falta.',
        'quote_closed' => 'El presupuesto ya no está por decidir.',
        'quote_adjusted' => 'El presupuesto ya se ajustó.',
        'quote_sent' => 'El presupuesto ya se volvió a enviar.',
        'superseded' => 'Hay una lectura más nueva de ese chat.',
        _ => 'Ya estaba hecho.',
      };

  /// Cuándo pasó en el chat lo que la justifica.
  DateTime get happenedAt => evidenceAt ?? createdAt;

  /// Cuándo lo registró o lo propuso Claude. La lista se ordena y se agrupa
  /// por ese día: lo de hoy queda arriba aunque el mensaje sea de hace una
  /// semana (un reclamo que nadie retomó).
  DateTime get noticedAt => createdAt;

  /// Quién escribió el mensaje y a qué hora, con su fecha cuando Claude lo
  /// registró otro día: «Camila 16:16», «Taller 24-11 16:46».
  String get messageMoment {
    final said = happenedAt;
    final noticed = noticedAt;
    final sameDay = said.year == noticed.year &&
        said.month == noticed.month &&
        said.day == noticed.day;
    final who =
        evidenceFromCustomer ? customerFirstName ?? 'Cliente' : 'Taller';
    return '$who ${sameDay ? chatReviewClock(said) : chatReviewStamp(said)}';
  }

  /// La entrega que muestra la acción: la puesta, o la propuesta.
  DateTime? get deadline => appliedDeadline ?? proposedDeadline;

  /// El total que aprobó o aprobaría el cliente.
  double? get quoteTotal => approvedTotal ?? jobTotal;

  String? get customerFirstName {
    final name = customerName?.trim() ?? '';
    if (name.isEmpty) return null;
    return name.split(RegExp(r'\s+')).first;
  }

  /// El taller le contó al cliente que ya pidió lo que faltaba. No es una tarea:
  /// confirmarla lo deja pedido.
  bool get saysOrdered => ordered.isNotEmpty;

  String? get _confirmedBy => appliedByName?.trim().split(RegExp(r'\s+')).first;

  /// Lo que dice el botón que la acepta.
  String get applyLabel => saysOrdered ? 'Ya se pidió' : 'Aplicar';

  bool get taskIsOpen =>
      !saysOrdered &&
      (taskStatus == null ||
          taskStatus == 'pending' ||
          taskStatus == 'in_progress' ||
          taskStatus == 'blocked');

  /// El presupuesto del trabajo está aprobado y sus líneas, cerradas: para
  /// agregar el adicional hay que reabrirlo.
  bool get needsReopenForLines => jobQuotationStatus == 'approved';

  /// Un adicional con precio que el mecánico todavía no agrega al trabajo.
  /// Propuesto o ya aceptado: guardar sus líneas es aceptarlo
  /// (20261216170000).
  bool get canAddLines =>
      kind == ChatReviewKind.task &&
      (isApplied || state == ChatReviewState.proposed) &&
      (lines.isNotEmpty || changes.isNotEmpty) &&
      !linesAdded &&
      jobId != null &&
      taskIsOpen;

  /// No suma una línea: cambia el precio de una que ya está.
  bool get changesPrice => lines.isEmpty && changes.isNotEmpty;

  /// Lo que dice el botón que deja las líneas listas.
  String get linesActionLabel =>
      changesPrice ? 'Cambiar el precio' : 'Agregar al trabajo';

  /// El paso que falta marcar en la tabla: su botón corre el de siempre.
  bool get canRunStep => needsReview && step != null && jobId != null;

  /// Una tarea ya completada no se deshace: no hay nada que devolver.
  bool get canUndo =>
      isApplied && !(kind == ChatReviewKind.task && taskStatus == 'completed');

  /// « · $140.000», o nada si el trabajo todavía no tiene total.
  String get _quoteAmount =>
      quoteTotal == null ? '' : ' · ${chatReviewMoney(quoteTotal!)}';

  /// `Neumático Andino 29 · a Distribuidora Norte · llega el vie 08-01`.
  String get _order => [
        ordered.join(' y '),
        if (supplierName case final supplier?) 'a $supplier',
        if (arrivesOn case final on?)
          'llega el ${_weekdaysShort[on.weekday - 1]} '
              '${_two(on.day)}-${_two(on.month)}',
      ].join(' · ');

  /// Lo que es, dentro de una oración: «la aprobación del presupuesto ·
  /// $140.000».
  String get subject => switch (kind) {
        ChatReviewKind.quoteApproval =>
          'la aprobación del presupuesto$_quoteAmount',
        ChatReviewKind.deadline => deadline == null
            ? 'la entrega'
            : 'la entrega: ${chatReviewWhen(deadline!)}',
        ChatReviewKind.task when saysOrdered => 'que ya se pidió: $_order',
        ChatReviewKind.task => 'la tarea: ${taskTitle ?? 'sin título'}',
      };

  /// Lo que propone, después de «Claude propone». Un paso o un precio ya
  /// vienen dichos como lo que hay que hacer («Marcar terminada la rueda»).
  String get proposal {
    if (saysOrdered) return 'anotar $subject';
    final title = taskTitle;
    if (title == null || (step == null && !changesPrice)) return subject;
    return title[0].toLowerCase() + title.substring(1);
  }

  /// El título en la lista de «Claude en los chats»: qué es. En qué quedó lo
  /// dice [stateLabel].
  String get headline => switch (kind) {
        ChatReviewKind.quoteApproval =>
          'Aprobación del presupuesto$_quoteAmount',
        ChatReviewKind.deadline => deadline == null
            ? 'Entrega'
            : 'Entrega · ${chatReviewWhen(deadline!, long: true)}',
        ChatReviewKind.task when saysOrdered => 'Ya se pidió: $_order',
        ChatReviewKind.task => _stepTaken ?? taskTitle ?? 'Tarea sin título',
      };

  /// Un paso que Claude ya marcó: el título de la tarea decía qué hacer.
  bool get movedAlone => isApplied && appliedAuto && movedToName != null;

  /// De qué tipo es, entre lo que Claude puede hacer solo.
  ClaudeActType? get actType => switch (kind) {
        ChatReviewKind.quoteApproval => ClaudeActType.approval,
        ChatReviewKind.deadline => ClaudeActType.deadline,
        ChatReviewKind.task => ClaudeActType.fromCode(step?.code),
      };

  String? get _stepTaken => !movedAlone
      ? null
      : switch (step) {
          JobStepCode.finish => 'Ya está lista',
          JobStepCode.start => 'La están reparando',
          JobStepCode.deliver => 'Ya la retiró',
          _ => null,
        };

  /// Por qué quedó por revisar algo de lo que Claude estaba seguro.
  String? get heldLabel => switch (heldBy) {
        'siguieron_escribiendo' => 'Siguieron escribiendo',
        'cambio_despues' => 'La cambiaron después',
        'ya_se_deshizo' => 'Ya se deshizo una vez',
        'no_esta_escrito' => 'No está por escrito',
        'otra_bici' => 'Dos bicis en el taller',
        'precio_por_decidir' => 'Precio por decidir',
        'sin_precio' => 'Sin precio',
        'presupuesto_sin_enviar' => 'Presupuesto sin enviar',
        'anterior_al_presupuesto' => 'Antes del presupuesto',
        'presupuesto_cambio' => 'El presupuesto cambió',
        'ya_tiene_fecha' => 'Ya tiene fecha',
        'garantia' => 'Garantía',
        'mensaje_antiguo' => 'Mensaje antiguo',
        'espera_el_si' || 'el_si_lo_leyo_claude' => 'Falta el sí',
        'no_estaba_lista' => 'No estaba terminada',
        'sin_cobrar' => 'Sin cobrar',
        'debe' => 'Con saldo',
        _ => null,
      };

  /// La nota corta bajo el mensaje del chat, después de «Claude».
  String get noteText {
    if (needsReview) return 'propone $proposal';
    return switch (kind) {
      ChatReviewKind.quoteApproval => alreadyApproved && movedToName != null
          ? 'pasó el trabajo a $movedToName: $_alreadyApprovedBy'
          : movedToName == null
              ? 'registró $subject'
              : 'registró $subject y pasó el trabajo a $movedToName',
      ChatReviewKind.deadline => 'puso $subject',
      ChatReviewKind.task when movedAlone => 'pasó el trabajo a $movedToName',
      // Claude nunca lo anota solo.
      ChatReviewKind.task when saysOrdered =>
        'lo leyó y ${_confirmedBy ?? 'el taller'} lo confirmó: '
            'ya se pidió $_order',
      ChatReviewKind.task => 'dejó $subject',
    };
  }

  /// En qué está, cuando al lado va su botón y no el estado: qué lo frenó, o
  /// la tarea que dejó. Nulo si el botón ya lo dice todo.
  String? get waitsFor => switch (state) {
        ChatReviewState.proposed => heldLabel,
        ChatReviewState.applied || ChatReviewState.failed => stateLabel,
        _ => null,
      };

  /// Lo que se lee bajo el mensaje mientras alguien tenga que decidir o hacer
  /// algo: el dato del ERP antes que la explicación de Claude.
  List<String> get explains {
    final failed = state == ChatReviewState.failed;
    final open = isApplied && kind == ChatReviewKind.task && taskIsOpen;
    return [
      if (failed) applyError ?? '',
      if (needsReview || open) erpCheck ?? '',
      if (needsReview && !failed) reason,
    ];
  }

  /// En qué quedó: «Por revisar · Con saldo», «Automático · a COMENZAR».
  String get stateLabel => switch (state) {
        ChatReviewState.applied => switch (kind) {
            _ when movedAlone && !alreadyApproved =>
              'Automático · a $movedToName',
            ChatReviewKind.deadline when appliedAuto => 'Automático',
            ChatReviewKind.task when saysOrdered => [
                'Confirmado',
                if (_confirmedBy case final who?) 'por $who',
              ].join(' '),
            ChatReviewKind.task => linesAdded
                ? (changesPrice ? 'Precio cambiado' : 'Agregado al trabajo')
                : closedReason == 'already_paid'
                    ? 'Pago registrado'
                    : closedReason == 'already_moved'
                        ? 'Al día en la tabla'
                        : taskStatus == 'completed'
                            ? 'Tarea hecha'
                            : taskIsOpen
                                ? 'Tarea abierta'
                                : 'Tarea cerrada',
            ChatReviewKind.quoteApproval when movedToName != null =>
              '${alreadyApproved ? _alreadyApprovedState : 'Registrada'}'
                  ' · pasó a $movedToName',
            _ => 'Registrada',
          },
        ChatReviewState.proposed =>
          ['Por revisar', if (heldLabel != null) heldLabel!].join(' · '),
        ChatReviewState.failed => 'No se pudo aplicar',
        ChatReviewState.undone => 'Deshecho',
        ChatReviewState.skipped => 'Descartado',
      };

  /// Cliente, bici y trabajo: «Camila Rojas · Trek Marlin 5 · PG-00123».
  String get metaLine => [
        if (customerName != null) customerName!,
        if (bikeLabel != null) bikeLabel!,
        if (jobNumber != null) jobNumber!,
      ].join(' · ');

  /// Lo que se le dice a quien deshizo, según cómo quedó.
  String get undoMessage => switch (undoNote) {
        'entrega_cambiada_despues' =>
          'La entrega ya se había cambiado a mano: quedó como está.',
        'estado_cambiado_despues' =>
          'El trabajo ya había cambiado de estado: quedó donde está.',
        _ => 'Deshecho.',
      };
}

/// Claude dejó de revisar: por qué y desde cuándo.
class ChatReviewFailure {
  const ChatReviewFailure({required this.code, required this.since});

  final String code;
  final DateTime since;

  /// Lo arregla una persona en la Consola de Claude o en Supabase.
  bool get needsPerson => const {
        'sin_saldo',
        'tope_mensual',
        'clave_invalida',
        'sin_permiso',
        'sin_configuracion',
        'modelo_no_disponible',
      }.contains(code);

  String get cause => switch (code) {
        'sin_saldo' => 'Crédito de Claude agotado',
        'tope_mensual' => 'Tope mensual de Claude alcanzado',
        'clave_invalida' => 'Clave de Claude inválida',
        'sin_permiso' => 'Clave de Claude sin permiso',
        'sin_configuracion' => 'Falta la clave de Claude',
        'modelo_no_disponible' => 'Modelo de Claude no disponible',
        'limite' => 'Claude con límite de uso',
        'timeout' => 'Claude no alcanzó a responder',
        _ => 'Servicio de Claude sin respuesta',
      };

  /// Qué pasa con los chats mientras tanto.
  String get detail => switch (code) {
        'sin_saldo' =>
          'Los chats quedan en espera hasta la próxima carga de crédito.',
        'tope_mensual' => 'Los chats quedan en espera hasta el día 1.',
        _ when needsPerson => 'Los chats quedan en espera.',
        _ => 'Reintenta cada media hora.',
      };

  /// Dónde se arregla, si lo arregla una persona.
  String? get consoleUrl => switch (code) {
        'sin_saldo' => 'https://platform.claude.com/settings/billing',
        'tope_mensual' => 'https://platform.claude.com/spending/spend-limits',
        'clave_invalida' ||
        'sin_configuracion' ||
        'sin_permiso' =>
          'https://platform.claude.com/settings/keys',
        'modelo_no_disponible' => 'https://platform.claude.com/',
        _ => null,
      };
}

class ChatReviewOverview {
  const ChatReviewOverview({
    required this.mode,
    required this.canEdit,
    required this.enabled,
    required this.monthCostUsd,
    required this.monthCapUsd,
    required this.items,
    this.acts = const [],
    this.monthChatsCostUsd,
    this.lastReviewAt,
    this.failure,
  });

  final ChatReviewMode mode;

  /// Quien mira puede cambiar el modo (administración).
  final bool canEdit;

  /// El interruptor general del servidor.
  final bool enabled;

  /// Lo que gastó en Claude todo el ERP este mes (asistente, chats y tareas):
  /// es lo que cuenta el tope del espacio de la Consola ([monthCapUsd]).
  final double monthCostUsd;
  final double monthCapUsd;

  /// Lo que gastaron sólo los chats este mes; null en un servidor anterior al
  /// 2026-12-05, que mandaba sólo esto como [monthCostUsd].
  final double? monthChatsCostUsd;
  final DateTime? lastReviewAt;
  final ChatReviewFailure? failure;
  final List<ChatReviewItem> items;

  /// Lo que hace solo, de a un tipo. Vacío en un servidor anterior al
  /// 2026-12-29.
  final List<ClaudeAct> acts;

  factory ChatReviewOverview.fromMap(Map<String, dynamic> map) {
    final failure = _map(map['failure']);
    final failureSince = _instant(failure['since']);
    final failureCode = _text(failure['code']);
    return ChatReviewOverview(
      mode: ChatReviewMode.fromCode(map['mode']),
      canEdit: map['can_edit'] == true,
      enabled: map['enabled'] == true,
      monthCostUsd: _number(map['month_cost_usd']) ?? 0,
      monthCapUsd: _number(map['month_cap_usd']) ?? 60,
      monthChatsCostUsd: _number(map['month_chats_cost_usd']),
      lastReviewAt: _instant(map['last_review_at']),
      failure: failureCode == null || failureSince == null
          ? null
          : ChatReviewFailure(code: failureCode, since: failureSince),
      items: [
        for (final raw in (map['items'] as List? ?? const []))
          if (ChatReviewItem.fromMap(raw) case final item?)
            if (!item.isNoOp) item,
      ],
      acts: [
        for (final raw in (map['acts'] as List? ?? const []))
          if (ClaudeAct.fromMap(raw) case final act?) act,
      ],
    );
  }

  ChatReviewOverview withItem(ChatReviewItem updated) => ChatReviewOverview(
        mode: mode,
        canEdit: canEdit,
        enabled: enabled,
        monthCostUsd: monthCostUsd,
        monthCapUsd: monthCapUsd,
        monthChatsCostUsd: monthChatsCostUsd,
        lastReviewAt: lastReviewAt,
        failure: failure,
        items: [
          for (final item in items)
            if (item.id == updated.id) updated else item,
        ],
        acts: acts,
      );
}

/// Taller › Claude en los chats: lo que Claude registró o propone desde las
/// conversaciones de WhatsApp, el modo en que trabaja, lo que hace solo y sus
/// tres comandos (aplicar, descartar, deshacer). Todo pasa por las funciones
/// `chat_review_*_v1`: las tablas están cerradas.
class ChatReviewService {
  ChatReviewService({
    SupabaseClient? client,
    Future<String?> Function()? tenantId,
  })  : _client = client,
        _tenantId = tenantId;

  final SupabaseClient? _client;
  final Future<String?> Function()? _tenantId;

  SupabaseClient get _supabase => _client ?? Supabase.instance.client;

  Future<ChatReviewOverview> load() async {
    final tenantId = await _requireTenantId();
    final data = await _supabase.rpc(
      'chat_review_overview_v1',
      params: {'p_tenant_id': tenantId},
    );
    return ChatReviewOverview.fromMap(_map(data));
  }

  Future<ChatReviewOverview> setMode(ChatReviewMode mode) async {
    final tenantId = await _requireTenantId();
    final data = await _supabase.rpc(
      'chat_review_set_mode_v1',
      params: {'p_tenant_id': tenantId, 'p_mode': mode.code},
    );
    return ChatReviewOverview.fromMap(_map(data));
  }

  /// Prende o apaga una de las cosas que Claude hace solo.
  Future<ChatReviewOverview> setAct(ClaudeActType type,
      {required bool on}) async {
    final tenantId = await _requireTenantId();
    final data = await _supabase.rpc(
      'claude_act_set_v1',
      params: {'p_tenant_id': tenantId, 'p_type': type.code, 'p_on': on},
    );
    return ChatReviewOverview.fromMap(_map(data));
  }

  /// Lo que Claude registró o propone en una conversación o en un trabajo,
  /// del más antiguo al más nuevo.
  Future<List<ChatReviewItem>> notes({
    String? conversationId,
    String? jobId,
  }) async {
    assert(conversationId != null || jobId != null);
    final tenantId = await _requireTenantId();
    final data = await _supabase.rpc(
      'chat_review_notes_v1',
      params: {
        'p_tenant_id': tenantId,
        'p_conversation_id': conversationId,
        'p_job_id': jobId,
      },
    );
    return [
      for (final raw in (_map(data)['items'] as List? ?? const []))
        if (ChatReviewItem.fromMap(raw) case final item?)
          if (!item.isNoOp) item,
    ];
  }

  /// Aplica, descarta o deshace, y devuelve la acción como quedó.
  Future<ChatReviewItem> command(
    String actionId,
    ChatReviewCommand command,
  ) async {
    final tenantId = await _requireTenantId();
    final data = await _supabase.rpc(
      'chat_review_action_command_v1',
      params: {
        'p_tenant_id': tenantId,
        'p_action_id': actionId,
        'p_command': command.code,
      },
    );
    final item = ChatReviewItem.fromMap(_map(data)['item']);
    if (item == null) {
      throw StateError('La acción volvió sin datos.');
    }
    return item;
  }

  /// Lo que se dice de un error sin nombre.
  static const String genericError = 'No se pudo completar.';

  /// El error de la base dicho al equipo.
  static String describeError(Object error) {
    if (error is PostgrestException) {
      if (error.code == '42501') {
        return 'Sin permiso: lo hace administración.';
      }
      // Lo que no deja hacer el taller viene dicho desde la base («La tarea
      // ya está completada…», «La cotización venció…»).
      if (error.code == 'P0001' || error.code == '23514') {
        final message = error.message.trim();
        if (message.isNotEmpty && !message.contains('_')) return message;
      }
    }
    if (error is StateError) return error.message;
    return genericError;
  }

  Future<String> _requireTenantId() async {
    final tenantId = await (_tenantId?.call() ?? TenantService().getTenantId());
    if (tenantId == null || tenantId.isEmpty) {
      throw StateError('No hay una tienda activa en la sesión.');
    }
    return tenantId;
  }
}

const _weekdays = [
  'lunes',
  'martes',
  'miércoles',
  'jueves',
  'viernes',
  'sábado',
  'domingo',
];
const _weekdaysShort = ['lun', 'mar', 'mié', 'jue', 'vie', 'sáb', 'dom'];
const _months = [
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

String _two(int value) => value.toString().padLeft(2, '0');

/// `$140.000`: pesos sin decimales, con punto de miles.
String chatReviewMoney(num amount) {
  final rounded = amount.round();
  final digits = rounded.abs().toString();
  final grouped = StringBuffer();
  for (var index = 0; index < digits.length; index++) {
    if (index > 0 && (digits.length - index) % 3 == 0) grouped.write('.');
    grouped.write(digits[index]);
  }
  return '${rounded < 0 ? '−' : ''}\$$grouped';
}

/// `16:16`.
String chatReviewClock(DateTime at) => '${_two(at.hour)}:${_two(at.minute)}';

/// `sáb 05-12, 11:00`, o `sábado 05-12, 11:00` con [long].
String chatReviewWhen(DateTime at, {bool long = false}) {
  final day = (long ? _weekdays : _weekdaysShort)[at.weekday - 1];
  return '$day ${_two(at.day)}-${_two(at.month)}, ${chatReviewClock(at)}';
}

/// `02-12 16:16`.
String chatReviewStamp(DateTime at) =>
    '${_two(at.day)}-${_two(at.month)} ${chatReviewClock(at)}';

/// El encabezado de un día en la lista: `HOY, MIÉRCOLES 2 DE DICIEMBRE`.
String chatReviewDayHeading(DateTime day, {required DateTime today}) {
  final date = DateTime(day.year, day.month, day.day);
  final reference = DateTime(today.year, today.month, today.day);
  final difference = reference.difference(date).inDays;
  final label = '${_weekdays[date.weekday - 1]} ${date.day} de '
      '${_months[date.month - 1]}'
      '${date.year == reference.year ? '' : ' de ${date.year}'}';
  final prefix = switch (difference) {
    0 => 'hoy, ',
    1 => 'ayer, ',
    _ => '',
  };
  final said = '$prefix$label';
  return said[0].toUpperCase() + said.substring(1);
}

/// `US$0,42`; un monto entero va sin decimales (`US$60`).
String chatReviewUsd(double amount) {
  final whole = amount == amount.roundToDouble();
  return 'US\$${amount.toStringAsFixed(whole ? 0 : 2).replaceAll('.', ',')}';
}

Map<String, dynamic> _map(Object? raw) =>
    raw is Map ? Map<String, dynamic>.from(raw) : const {};

List<ChatReviewLine> _lines(Object? raw) => [
      if (raw is List)
        for (final line in raw)
          if (ChatReviewLine.fromMap(line) case final parsed?) parsed,
    ];

String? _text(Object? raw) {
  final text = raw?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

double? _number(Object? raw) {
  if (raw is num) return raw.toDouble();
  if (raw is String) return double.tryParse(raw);
  return null;
}

/// Un instante de la base, en la hora del equipo.
DateTime? _instant(Object? raw) {
  final text = _text(raw);
  if (text == null) return null;
  return DateTime.tryParse(text)?.toLocal();
}

/// `2026-12-05 11:00` tal como quedó acordado, sin mover la hora.
DateTime? _wallTime(Object? raw) {
  final text = _text(raw);
  if (text == null) return null;
  final match =
      RegExp(r'^(\d{4})-(\d{2})-(\d{2}) (\d{2}):(\d{2})$').firstMatch(text);
  if (match == null) return null;
  return DateTime(
    int.parse(match.group(1)!),
    int.parse(match.group(2)!),
    int.parse(match.group(3)!),
    int.parse(match.group(4)!),
    int.parse(match.group(5)!),
  );
}
