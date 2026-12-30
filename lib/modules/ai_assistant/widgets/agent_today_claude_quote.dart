import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../accounting/models/cash_count_copy.dart' show cashMoney;
import '../../messaging/models/message_reply.dart' show ChatComposerDraft;
import '../../messaging/providers/chat_provider.dart';
import '../../tasks/widgets/today_claude_face.dart';
import '../models/agent_today.dart';
import '../models/agent_today_copy.dart';
import '../models/today_claude.dart';
import '../models/today_claude_copy.dart';
import '../services/agent_today_controller.dart';
import '../services/agent_today_sheet.dart';
import '../services/today_claude_service.dart';
import 'agent_today_pay_parts.dart';
import 'agent_today_sheet_parts.dart';
import 'agent_today_sheet_view.dart';

/// El presupuesto que dejó armado Claude, para que una persona lo apruebe: en
/// cuánto queda, qué lleva y qué le faltó saber.
///
/// Lo que se desmarca no va. Nada estaba en el trabajo hasta aquí: el botón lo
/// deja y lo manda, por el mismo camino que cualquier presupuesto.
class AgentTodayClaudeQuote extends StatefulWidget {
  const AgentTodayClaudeQuote({
    super.key,
    required this.item,
    required this.work,
    required this.now,
    required this.onRun,
  });

  final AgentTodayItem item;
  final TodayClaudeWork work;
  final DateTime now;
  final void Function(AgentTodayItem, AgentTodayButton, BuildContext) onRun;

  @override
  State<AgentTodayClaudeQuote> createState() => _AgentTodayClaudeQuoteState();
}

/// Lo que se desmarcó. Vive con la ficha: mirar el chat y volver no lo pierde.
class _Draft {
  _Draft(this.workId);

  final String workId;
  final without = <int>{};
}

class _AgentTodayClaudeQuoteState extends State<AgentTodayClaudeQuote> {
  late final AgentTodayController _today = context.read<AgentTodayController>();
  late _Draft _draft = _draftOf(widget.work);
  final _change = TextEditingController();
  bool _busy = false;

  /// Se le está escribiendo qué cambiar.
  bool _changes = false;

  AgentTodaySheet get _sheet => _today.sheet;
  TodayClaudeWork get _work => widget.work;
  int get _total => _work.totalWithout(_draft.without);
  int get _count => _work.lines.length - _draft.without.length;

  _Draft _draftOf(TodayClaudeWork work) {
    final kept = _sheet.draft<_Draft>();
    if (kept != null && kept.workId == work.id) return kept;
    final draft = _Draft(work.id);
    _sheet.keepDraft(draft);
    return draft;
  }

  @override
  void didUpdateWidget(AgentTodayClaudeQuote old) {
    super.didUpdateWidget(old);
    if (old.work.id != _work.id) _draft = _draftOf(_work);
  }

  /// Deja las líneas en el trabajo y, si [sends], manda el presupuesto. Si el
  /// envío no sale, lo armado ya quedó y se dice.
  Future<void> _approve({required bool sends}) async {
    if (_busy) return;
    final item = widget.item;
    final work = _work;
    final service = TodayClaudeService.shared;
    final count = _count == 1 ? '1 cosa' : '$_count cosas';
    setState(() => _busy = true);
    _say(null);
    try {
      final total =
          await service.addToJob(work.id, without: {..._draft.without});
      final detail = '${cashMoney(total)} · $count';
      if (!sends) return _finish('Quedó en el trabajo', detail, undoes: work);
      final sent =
          await service.sendQuote(work.jobId!, chatId: work.conversationId);
      // Otra persona lo aprobó recién: ya salió, y no se deshace.
      final wasSent = sent.reason == 'sent_just_now';
      if (sent.sent || wasSent) {
        _today.settle(item);
        return wasSent
            ? _finish('Ya se había enviado', cashMoney(total))
            : _finish('Enviado', detail);
      }
      _finish(
        sent.outcomeUnknown
            ? 'No se sabe si salió'
            : 'Quedó en el trabajo, sin enviar',
        sent.message ?? detail,
        undoes: work,
      );
    } catch (error) {
      debugPrint('[AgentToday] quote not approved: $error');
      final changed = '$error'.contains('today_claude_changed');
      _say(changed ? 'El trabajo cambió: ya no va así' : 'No se pudo guardar');
      if (changed) unawaited(_today.refresh(quiet: true));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _change.dispose();
    super.dispose();
  }

  /// Lo arma otra vez con lo que se le escribió: la fila vuelve a decir que lo
  /// está armando, y la ficha trae el nuevo cuando esté.
  Future<void> _redo() async {
    final note = _change.text.trim();
    final ask = todayClaudeAsk(widget.item);
    if (_busy || note.isEmpty || ask == null) return;
    setState(() => _busy = true);
    _say(null);
    try {
      final taken = await TodayClaudeService.shared.take([ask], note: note);
      if (taken.works.isEmpty) {
        return _say(
            'Claude no puede: ${taken.refused.firstOrNull ?? 'no respondió'}');
      }
      if (mounted) setState(() => _changes = false);
      _change.clear();
      await _today.refresh(quiet: true);
    } catch (error) {
      debugPrint('[AgentToday] quote not remade: $error');
      _say('No se pudo pedir');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _finish(String title, String detail, {TodayClaudeWork? undoes}) {
    if (_sheet.item?.key != widget.item.key) return;
    _sheet.finish(AgentTodayOutcome(
      title,
      detail: detail,
      undo: undoes == null
          ? null
          : () async {
              try {
                await TodayClaudeService.shared.takeOut(undoes.id);
                await _today.refresh(quiet: true);
                return null;
              } catch (_) {
                return 'Ya cambió: se corrige en el trabajo';
              }
            },
    ));
  }

  void _say(String? problem) {
    if (_sheet.item?.key == widget.item.key) _sheet.showProblem(problem);
  }

  /// La pregunta queda escrita en su chat, después de lo que ya se estuviera
  /// escribiendo: la manda una persona.
  void _ask(String question, BuildContext anchor) {
    final chat = _work.conversationId ?? widget.item.conversationId;
    if (chat == null) return;
    final chats = context.read<ChatProvider>();
    final before = chats.getComposerDraft(chat);
    final typed = before?.text.trimRight() ?? '';
    if (!typed.contains(question)) {
      chats.saveComposerDraft(
          chat,
          ChatComposerDraft(
            text: typed.isEmpty ? question : '$typed\n\n$question',
            reply: before?.reply,
          ),
          session: chats.composerSession);
    }
    widget.onRun(widget.item,
        const AgentTodayButton('Ver el chat', AgentTodayAction.reply), anchor);
  }

  Future<void> _drop() async {
    try {
      await TodayClaudeService.shared.drop([_work.id]);
      await _today.refresh(quiet: true);
    } catch (_) {
      _say('No se pudo descartar');
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final sends = (_work.conversationId ?? item.conversationId) != null;
    return AgentTodaySheetFrame(
      item: item,
      now: widget.now,
      composer: _changes ? _changeField() : null,
      action: _changes
          ? AgentTodaySheetAction(
              'Armarlo de nuevo',
              _change.text.trim().isEmpty ? null : (_) => unawaited(_redo()),
              busy: _busy,
            )
          : AgentTodaySheetAction(
              sends ? 'Enviar por WhatsApp' : 'Dejarlo en el trabajo',
              _count == 0 ? null : (_) => unawaited(_approve(sends: sends)),
              busy: _busy,
            ),
      options: [
        AgentTodaySheetOption(
          Icons.edit_outlined,
          _changes ? 'Dejarlo como está' : 'Pedirle un cambio',
          () => setState(() => _changes = !_changes),
          key: const ValueKey('agent-today-claude-change'),
        ),
        if (sends && _count > 0)
          AgentTodaySheetOption(
            Icons.playlist_add_check,
            'Dejarlo en el trabajo sin enviar',
            () => unawaited(_approve(sends: false)),
            key: const ValueKey('agent-today-claude-keep'),
          ),
        AgentTodaySheetOption(
          Icons.close,
          'Descartarlo',
          () => unawaited(_drop()),
          key: const ValueKey('agent-today-claude-drop'),
        ),
      ],
      children: [
        AgentTodaySheetCard(marks: true, children: [
          PayHero(caption: _about, amount: _total),
          for (final (index, line) in _work.lines.indexed)
            AgentTodaySheetCheck(
              key: ValueKey('agent-today-claude-line-${index + 1}'),
              title: line.name,
              detail: todayClaudeLineDetail(line),
              value: cashMoney(line.total),
              isOn: !_draft.without.contains(index + 1),
              onTap: () => setState(() {
                final n = index + 1;
                if (!_draft.without.remove(n)) _draft.without.add(n);
              }),
            ),
        ]),
        for (final unknown in _work.unknown) _unknown(unknown, canAsk: sends),
        ..._others(),
      ],
    );
  }

  Widget _changeField() => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
          key: const ValueKey('agent-today-claude-change-field'),
          controller: _change,
          autofocus: true,
          enabled: !_busy,
          maxLength: 300,
          minLines: 1,
          maxLines: 4,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.send,
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => unawaited(_redo()),
          decoration: InputDecoration(
            hintText: 'Qué cambia: «la cadena la trae él»',
            counterText: '',
            isDense: true,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(13)),
          ),
        ),
      );

  /// Qué bici es: el total solo no dice de cuál.
  String get _about =>
      widget.item.job?.bike?.trim() ?? widget.item.job?.number ?? 'En total';

  Widget _unknown(TodayClaudeUnknown unknown, {required bool canAsk}) {
    final ask = canAsk ? unknown.ask : null;
    return AgentTodaySheetCard(children: [
      Builder(
        builder: (anchor) => AgentTodaySheetRow(
          title: 'Falta saber: ${unknown.what}',
          warns: true,
          trailing: ask == null
              ? null
              : AgentTodaySheetButton(
                  key: const ValueKey('agent-today-claude-ask'),
                  label: 'Preguntarle',
                  onPressed: () => _ask(ask, anchor),
                ),
        ),
      ),
    ]);
  }

  /// Lo demás que tiene, para seguir con eso.
  List<Widget> _others() {
    final cards = [
      for (final card in _today.today?.cards ?? const <AgentTodayCard>[])
        if (card.key != widget.item.key && (card.item.claude?.isHis ?? false))
          card,
    ];
    if (cards.isEmpty) return const [];
    return [
      AgentTodaySheetCard(
        title: 'También está en',
        trailing: '${cards.length}',
        marks: true,
        children: [
          for (final card in cards)
            AgentTodaySheetRow(
              key: ValueKey('agent-today-claude-also-${card.key}'),
              leading: ClaudeFace(
                size: 30,
                isWorking: card.item.claude!.isWorking,
              ),
              title: agentTodayLine(card.item, now: widget.now).title,
              detail: card.item.claude!.isReady
                  ? 'Listo para aprobar'
                  : card.item.claude!.isQuote
                      ? 'Armándolo'
                      : 'Escribiendo la respuesta',
              trailing: const AgentTodaySheetMark.goes(),
              onTap: () => _sheet.go(card.item),
            ),
        ],
      ),
    ];
  }
}
