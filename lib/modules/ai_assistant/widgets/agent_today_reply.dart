import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../shared/services/unsaved_work.dart';
import '../../accounting/models/cash_count_copy.dart' show cashMoney;
import '../../messaging/models/chat_reply_sheet.dart';
import '../../messaging/models/message.dart';
import '../../messaging/models/message_reply.dart' show ChatComposerDraft;
import '../../messaging/providers/chat_provider.dart';
import '../../messaging/services/chat_reply_service.dart';
import '../models/agent_today.dart';
import '../models/agent_today_copy.dart';
import '../models/agent_today_reply_copy.dart';
import '../models/agent_today_sheet_copy.dart';
import '../services/agent_today_controller.dart';
import '../services/agent_today_sheet.dart';
import 'agent_today_reply_parts.dart';
import 'agent_today_sheet_parts.dart';
import 'agent_today_sheet_view.dart';
import 'ai_row_button.dart' show AILink;

/// Alguien espera respuesta: lo que se conversó, en qué va su bici y un campo
/// para contestarle.
///
/// Hasta el 2026-12-29 «Responder» sacaba de la lista y dejaba en el chat, sin el
/// trabajo a la vista. Claude puede dejar escrita una respuesta con lo que sabe
/// el ERP; la lee, la cambia y la manda una persona. Sale por el mismo camino del
/// chat ([ChatReplyService]).
class AgentTodayReply extends StatefulWidget {
  const AgentTodayReply({
    super.key,
    required this.item,
    required this.now,
    required this.onRun,
  });

  final AgentTodayItem item;
  final DateTime now;
  final void Function(AgentTodayItem, AgentTodayButton, BuildContext) onRun;

  @override
  State<AgentTodayReply> createState() => _AgentTodayReplyState();
}

/// Lo que se va escribiendo. Vive con la ficha: mirar el trabajo y volver no
/// pierde nada.
class _Draft {
  _Draft(this.text);

  String text;
  ChatReplySheet? sheet;

  /// Ya se preguntó: sin [sheet], esta base no lo sabe y se contesta en el chat.
  bool isRead = false;

  ChatReplyProposal? proposal;

  /// La borró: no vuelve a aparecer sola.
  bool isDismissed = false;

  /// Lo último que se intentó mandar. El mismo texto otra vez es el mismo
  /// mensaje.
  ({String text, String key})? tried;

  /// El canal no confirmó: antes de repetirlo se mira en el chat.
  bool isUnsure = false;
}

class _AgentTodayReplyState extends State<AgentTodayReply>
    with HoldsUnsavedWork {
  late final AgentTodayController _today = context.read<AgentTodayController>();
  late final ChatProvider _chats = context.read<ChatProvider>();
  late final _Draft _draft;
  late final TextEditingController _field;
  final _focus = FocusNode();
  bool _sending = false;
  bool _asking = false;

  /// Con mala señal el envío queda guardado en el equipo y sale al volver: no se
  /// espera más que esto.
  static const _patience = Duration(seconds: 8);

  AgentTodaySheet get _sheet => _today.sheet;
  ChatReplySheet? get _data => _draft.sheet;
  String get _chatId => widget.item.conversationId!;
  bool get _isEmpty => _field.text.trim().isEmpty;

  /// Lo escrito es de Claude, sin cambiarle nada.
  bool get _isProposal => !_isEmpty && _field.text == _draft.proposal?.text;

  @override
  bool get holdsUnsavedWork => !_isEmpty && !_isProposal;

  @override
  void initState() {
    super.initState();
    // Lo que se alcanzó a escribir en el chat sigue aquí.
    _draft = _sheet.draft<_Draft>() ??
        _Draft(_chats.getComposerDraft(_chatId)?.text ?? '');
    _sheet.keepDraft(_draft);
    _field = TextEditingController(text: _draft.text)..addListener(_typed);
    unawaited(_draft.sheet == null ? _load() : _propose());
  }

  @override
  void didUpdateWidget(AgentTodayReply old) {
    super.didUpdateWidget(old);
    // Escribió de nuevo mientras se miraba.
    if (old.item.chat?.at != widget.item.chat?.at) unawaited(_load());
  }

  @override
  void dispose() {
    _field.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _typed() {
    if (_draft.text == _field.text) return;
    setState(() => _draft.text = _field.text);
  }

  Future<void> _load() async {
    final before = _data?.messages.lastOrNull?.message.id;
    final sheet = await ChatReplyService.shared.load(_chatId);
    _draft
      ..isRead = true
      ..sheet = sheet ?? _draft.sheet;
    if (!mounted) return;
    setState(() {
      // Una respuesta para lo de antes ya no contesta lo último.
      if (before != null && before != _data?.messages.lastOrNull?.message.id) {
        if (_isProposal) _field.clear();
        _draft
          ..proposal = null
          ..isDismissed = false;
      }
    });
    final ready = sheet?.proposal;
    if (ready != null && !ready.isWriting) return _take(ready);
    await _propose();
  }

  // ── Lo que escribe Claude ───────────────────────────────────────────────

  /// Sólo con el campo vacío: a quien ya está escribiendo no se le interrumpe.
  bool get _wantsProposal =>
      mounted && _isEmpty && !_draft.isDismissed && _draft.proposal == null;

  Future<void> _propose() async {
    final sheet = _data;
    if (_asking ||
        sheet == null ||
        !sheet.proposes ||
        sheet.isClosed(widget.now) ||
        !_wantsProposal) {
      return;
    }
    setState(() => _asking = true);
    final proposal = await ChatReplyService.shared
        .propose(_chatId, isWanted: () => _wantsProposal);
    if (!mounted) return;
    setState(() => _asking = false);
    if (proposal != null) _take(proposal);
  }

  void _take(ChatReplyProposal proposal) => setState(() {
        _draft.proposal = proposal;
        final text = proposal.text;
        if (text == null || !_isEmpty || _draft.isDismissed) return;
        _field.text = text;
      });

  void _dropProposal() {
    _draft.isDismissed = true;
    _field.clear();
    _focus.requestFocus();
  }

  // ── Mandarlo ────────────────────────────────────────────────────────────

  Future<void> _send() async {
    final sheet = _data;
    final text = _field.text.trim();
    if (_sending || sheet == null || text.isEmpty) return;
    final blank = ChatReplyProposal.blank.firstMatch(_field.text);
    if (blank != null) {
      // Al cliente no le llega un espacio en blanco.
      _focus.requestFocus();
      _field.selection =
          TextSelection(baseOffset: blank.start, extentOffset: blank.end);
      return _say('Falta completar un espacio');
    }
    _say(null);
    setState(() => _sending = true);
    final tried = _draft.tried;
    final key =
        tried?.text == text ? tried!.key : ChatReplyService.newKey(sheet);
    _draft.tried = (text: text, key: key);
    final sending = ChatReplyService.shared.send(sheet, text, key: key);
    try {
      final sent = await sending
          .then<ChatReplySent?>((sent) => sent)
          .timeout(_patience, onTimeout: () => null);
      switch (sent) {
        case ChatReplySent.sent:
          _finish('Enviado', text);
        case null:
          _finish('Sale al volver la conexión', text);
          unawaited(sending.then((late) {
            if (late != ChatReplySent.sent) _giveBack(text);
          }, onError: (Object error) {
            debugPrint('[AgentToday] reply not sent: $error');
            _giveBack(text);
          }));
        case ChatReplySent.closed:
          await _load();
          _say('Pasaron las 24 horas');
        case ChatReplySent.unsure:
          _draft.isUnsure = true;
          _say('No se sabe si salió');
        case ChatReplySent.failed:
          _say('No se pudo enviar');
      }
    } catch (error) {
      debugPrint('[AgentToday] reply not sent: $error');
      _say('No se pudo enviar');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _finish(String title, String text) {
    _chats.saveComposerDraft(_chatId, const ChatComposerDraft(text: ''),
        session: _chats.composerSession);
    _draft.text = '';
    if (mounted) _field.clear();
    _today.settle(widget.item);
    _sheet.finish(AgentTodayOutcome(title,
        detail:
            text.length > 160 ? '${text.substring(0, 160).trim()}…' : text));
  }

  /// No salió después de darla por mandada: vuelve a estar por contestar, con lo
  /// escrito en su chat.
  void _giveBack(String text) {
    _chats.saveComposerDraft(_chatId, ChatComposerDraft(text: text),
        session: _chats.composerSession);
    _draft.text = text;
    _sheet.takeBack(widget.item.key);
    _say('No se pudo enviar');
    _today.refreshSoon();
  }

  void _say(String? problem) {
    if (_sheet.item?.key == widget.item.key) _sheet.showProblem(problem);
  }

  /// Con lo que se alcanzó a escribir: allá están los adjuntos, las plantillas y
  /// la conversación entera.
  void _openChat() {
    if (!_isEmpty) {
      _chats.saveComposerDraft(_chatId, ChatComposerDraft(text: _field.text),
          session: _chats.composerSession);
    }
    widget.onRun(widget.item,
        const AgentTodayButton('Ver el chat', AgentTodayAction.reply), context);
  }

  // ── Lo que se ve ────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final sheet = _data;
    final closed = sheet?.isClosed(widget.now) ?? false;
    final writes = sheet != null && !closed && !_draft.isUnsure;
    return AgentTodaySheetFrame(
      item: widget.item,
      now: widget.now,
      startsAtEnd: true,
      composer: writes ? _composer() : null,
      action: switch (sheet) {
        null => _draft.isRead
            ? AgentTodaySheetAction('Responder en el chat', (_) => _openChat())
            : const AgentTodaySheetAction('Enviar', null),
        final sheet when writes => AgentTodaySheetAction(
            agentTodayReplySend(sheet),
            _isEmpty ? null : (_) => unawaited(_send()),
            busy: _sending,
          ),
        _ => AgentTodaySheetAction('Ver el chat', (_) => _openChat()),
      },
      options: [
        AgentTodaySheetOption(
          Icons.chat_bubble_outline,
          'Ver el chat',
          _openChat,
          key: const ValueKey('agent-today-reply-chat'),
        ),
      ],
      children: [
        ..._about(),
        AgentTodaySheetCard(
          key: const ValueKey('agent-today-reply-thread'),
          title: agentTodayAskTitle(widget.item),
          children: [ReplyThread(messages: _messages, now: widget.now)],
        ),
        if (_draft.proposal?.products case final products?
            when products.isNotEmpty)
          _products(products),
        if (sheet != null)
          if (_window(sheet, closed: closed) case final window?) window,
      ],
    );
  }

  /// Mientras se lee el chat, lo que la fila ya sabía.
  List<ChatReplyMessage> get _messages =>
      _data?.messages ??
      [
        for (final (index, said) in agentTodayMessages(widget.item).indexed)
          ChatReplyMessage(
            fromCustomer: said.fromCustomer,
            by: said.by,
            message: Message(
              id: 'fila-$index',
              conversationId: _chatId,
              content: said.text,
              type: 'text',
              metadata: const {},
              createdAt: said.at ?? widget.now,
            ),
          ),
      ];

  /// Su bici, y por qué va donde va: un reclamo o alguien que ya pagó no se
  /// contesta igual.
  List<Widget> _about() {
    final item = widget.item;
    final line = agentTodayShownLine(item, _today.today, now: widget.now);
    final why = agentTodayReasons(item, line, now: widget.now);
    return [
      if (item.job case final job?)
        _job(job, why)
      else if (why.isNotEmpty)
        AgentTodaySheetCard(children: [
          AgentTodaySheetRow(title: agentTodaySentence(why.join(' · '))),
        ]),
      if (item.same.isNotEmpty) AgentTodaySheetAlso(item: item),
    ];
  }

  Widget _job(AgentTodayJob job, List<String> why) {
    final owes = job.balance > 0 && job.balance < job.total;
    final detail =
        [agentTodayReplyJob(job, now: widget.now), ...why].nonNulls.join(' · ');
    return AgentTodaySheetCard(marks: true, children: [
      Builder(
        builder: (anchor) => AgentTodaySheetRow(
          key: const ValueKey('agent-today-reply-job'),
          title: job.bike?.trim() ?? job.number ?? 'Su trabajo',
          detail: detail.isEmpty ? null : detail,
          value: job.total > 0 ? cashMoney(job.total.round()) : null,
          valueDetail: owes ? 'debe ${cashMoney(job.balance.round())}' : null,
          trailing: const AgentTodaySheetMark.goes(),
          onTap: () => widget.onRun(
            widget.item,
            const AgentTodayButton('Abrir', AgentTodayAction.openJob),
            anchor,
          ),
        ),
      ),
    ]);
  }

  Widget _products(List<ChatReplyProduct> products) => AgentTodaySheetCard(
        key: const ValueKey('agent-today-reply-products'),
        title: 'En el catálogo',
        children: [
          for (final product in products)
            AgentTodaySheetRow(
              title: product.name,
              titleLines: 2,
              detail: switch (product.left) {
                null => null,
                0 => 'No queda',
                1 => 'Queda 1',
                final left => 'Quedan $left',
              },
              value: product.price == null ? null : cashMoney(product.price!),
              isDatum: false,
            ),
        ],
      );

  /// El canal deja escribir hasta 24 horas después de su último mensaje.
  Widget? _window(ChatReplySheet sheet, {required bool closed}) {
    final left = agentTodayReplyLeft(sheet, now: widget.now);
    if (closed) {
      return AgentTodaySheetCard(children: [
        AgentTodaySheetRow(
          key: const ValueKey('agent-today-reply-closed'),
          title: 'Pasaron las 24 horas',
          detail: sheet.isMeta
              ? 'Se le puede escribir cuando vuelva a hacerlo'
              : 'Sólo sale una plantilla, desde el chat',
        ),
      ]);
    }
    return left == null
        ? null
        : AgentTodaySheetCard(
            children: [AgentTodaySheetRow(title: left, warns: true)]);
  }

  Widget _composer() {
    final scheme = Theme.of(context).colorScheme;
    final touch = MediaQuery.sizeOf(context).width < 900;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_asking || _isProposal)
            Padding(
              key: const ValueKey('agent-today-reply-proposal'),
              padding: const EdgeInsets.only(left: 4),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: touch ? 40 : 32),
                child: Row(children: [
                  Icon(Icons.auto_awesome, size: 15, color: scheme.primary),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      'Propuesta de Claude',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  if (_isProposal)
                    AILink(
                      key: const ValueKey('agent-today-reply-drop'),
                      label: 'Borrar',
                      touch: touch,
                      onPressed: _sending ? null : _dropProposal,
                    )
                  else
                    const Padding(
                      padding: EdgeInsets.only(right: 8),
                      child: SizedBox.square(
                        dimension: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                ]),
              ),
            ),
          CallbackShortcuts(
            // Como en el chat: Enter manda.
            bindings: {
              const SingleActivator(LogicalKeyboardKey.enter): () =>
                  unawaited(_send()),
              const SingleActivator(LogicalKeyboardKey.numpadEnter): () =>
                  unawaited(_send()),
            },
            child: TextField(
              key: const ValueKey('agent-today-reply-field'),
              controller: _field,
              focusNode: _focus,
              enabled: !_sending,
              minLines: 1,
              maxLines: 7,
              keyboardType: TextInputType.multiline,
              textInputAction: TextInputAction.newline,
              textCapitalization: TextCapitalization.sentences,
              style: const TextStyle(fontSize: 15, height: 1.35),
              decoration: InputDecoration(
                hintText: 'Mensaje',
                isDense: true,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                border:
                    OutlineInputBorder(borderRadius: BorderRadius.circular(13)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
