import 'dart:async';

import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_segmented.dart' show VbDensity;
import '../services/chat_review_service.dart';
import '../services/job_parts_service.dart';
import 'claude_acts_section.dart' show claudeActColor, claudeActIcon;

/// Lo que Claude registró o propone en una conversación o en un trabajo, para
/// mostrarlo ahí mismo. Se lee al abrir y cada dos minutos mientras la
/// superficie siga abierta: Claude revisa un chat diez minutos después de que
/// se calma, y la nota tiene que aparecer sin recargar. Una lectura que falla
/// no molesta: la nota es un apoyo, no un requisito del chat ni del trabajo.
class ChatReviewNotesController extends ChangeNotifier {
  ChatReviewNotesController({
    ChatReviewService? service,
    this.conversationId,
    this.jobId,
    this.refreshEvery = const Duration(minutes: 2),
  })  : assert(conversationId != null || jobId != null),
        _service = service ?? ChatReviewService();

  final ChatReviewService _service;
  final String? conversationId;
  final String? jobId;
  final Duration refreshEvery;

  List<ChatReviewItem> _items = const [];
  final Set<String> _busy = {};
  Timer? _timer;
  bool _loading = false;
  bool _disposed = false;

  List<ChatReviewItem> get items => _items;

  bool isBusy(String actionId) => _busy.contains(actionId);

  /// Las notas que van bajo un mensaje: las que ese mensaje prueba.
  List<ChatReviewItem> forMessage(String messageId) => [
        for (final item in _items)
          if (item.evidenceMessageId == messageId) item,
      ];

  List<ChatReviewItem> ofKind(ChatReviewKind kind) => [
        for (final item in _items)
          if (item.kind == kind) item,
      ];

  void start() {
    unawaited(refresh());
    _timer ??= Timer.periodic(refreshEvery, (_) => unawaited(refresh()));
  }

  Future<void> refresh() async {
    if (_loading || _disposed) return;
    _loading = true;
    try {
      final items = await _service.notes(
        conversationId: conversationId,
        jobId: jobId,
      );
      if (_disposed) return;
      _items = items;
      notifyListeners();
    } catch (error) {
      debugPrint('[ChatReview] notas: $error');
    } finally {
      _loading = false;
    }
  }

  /// Aplica, descarta o deshace. Devuelve la acción como quedó, o el texto
  /// del error para mostrarlo.
  Future<({ChatReviewItem? item, String? error})> run(
    ChatReviewItem item,
    ChatReviewCommand command,
  ) async {
    if (_busy.contains(item.id)) return (item: null, error: null);
    _busy.add(item.id);
    notifyListeners();
    try {
      final updated = await _service.command(item.id, command);
      JobPartsService.shared.followHeard(updated);
      if (!_disposed) {
        _items = [
          for (final current in _items)
            if (current.id != updated.id)
              current
            else if (updated.isApplied || updated.needsReview)
              updated,
        ];
      }
      return (
        item: updated,
        error: updated.state == ChatReviewState.failed
            ? (updated.applyError ?? 'No se pudo aplicar.')
            : null,
      );
    } catch (error) {
      return (item: null, error: ChatReviewService.describeError(error));
    } finally {
      _busy.remove(item.id);
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}

/// Dónde se dibuja una nota de Claude.
enum ChatReviewNoteStyle {
  /// Bajo el mensaje que la prueba, en el chat.
  chat,

  /// Bajo un campo del formulario del trabajo, con la cita del chat.
  form,
}

IconData chatReviewIcon(ChatReviewItem item) {
  if (item.needsReview) return Icons.help_outline;
  if (item.actType case final type? when item.movedAlone) {
    return claudeActIcon(type);
  }
  return switch (item.kind) {
    ChatReviewKind.quoteApproval => Icons.check_rounded,
    ChatReviewKind.deadline => Icons.event_outlined,
    ChatReviewKind.task => Icons.checklist_rounded,
  };
}

Color chatReviewIconColor(BuildContext context, ChatReviewItem item) {
  final roles = VinabikeThemeRoles.of(context);
  final scheme = Theme.of(context).colorScheme;
  if (item.needsReview) return roles.warning.accent;
  if (item.actType case final type? when item.movedAlone) {
    return claudeActColor(context, type);
  }
  return switch (item.kind) {
    ChatReviewKind.quoteApproval => roles.success.accent,
    _ => scheme.onSurfaceVariant,
  };
}

/// Una nota de Claude: qué registró o propone, y sus acciones (deshacer;
/// aplicar o descartar; agregar al trabajo las líneas de un adicional).
class ChatReviewNote extends StatelessWidget {
  const ChatReviewNote({
    super.key,
    required this.item,
    this.style = ChatReviewNoteStyle.chat,
    this.busy = false,
    this.onApply,
    this.onDismiss,
    this.onUndo,
    this.onAddLines,
    this.onRunStep,
  });

  final ChatReviewItem item;
  final ChatReviewNoteStyle style;
  final bool busy;
  final VoidCallback? onApply;
  final VoidCallback? onDismiss;
  final VoidCallback? onUndo;
  final VoidCallback? onAddLines;

  /// Deja la tabla donde el chat ya dice que va el trabajo.
  final ValueChanged<BuildContext>? onRunStep;

  List<InlineSpan> _chatSpans(TextStyle strong) => [
        TextSpan(text: 'Claude', style: strong),
        TextSpan(text: ' ${item.noteText}'),
        if (item.state == ChatReviewState.failed && item.applyError != null)
          TextSpan(text: '. No se pudo aplicar: ${item.applyError}'),
      ];

  List<InlineSpan> _formSpans(TextStyle quoteStyle) {
    final who = item.evidenceFromCustomer
        ? (item.customerFirstName ?? 'El cliente')
        : 'El taller';
    final stamp = chatReviewStamp(item.happenedAt);
    final quote = TextSpan(text: '«${item.quote}»', style: quoteStyle);
    if (item.needsReview) {
      return [
        TextSpan(
          text: switch (item.kind) {
            ChatReviewKind.quoteApproval =>
              'Claude cree que el cliente aprobó: ',
            ChatReviewKind.deadline =>
              'Claude propone ${item.subject}. En el chat: ',
            ChatReviewKind.task => 'Claude propone ${item.proposal}. ',
          },
        ),
        quote,
        TextSpan(text: ' ($who, $stamp). ${item.reason}'),
        if (item.state == ChatReviewState.failed && item.applyError != null)
          TextSpan(text: ' No se pudo aplicar: ${item.applyError}'),
      ];
    }
    return switch (item.kind) {
      ChatReviewKind.quoteApproval => [
          TextSpan(text: '$who escribió '),
          quote,
          TextSpan(
            text: item.alreadyApproved && item.movedToName != null
                ? item.byButton
                    ? ' ($stamp) y ya había aprobado con el botón. Claude pasó '
                        'el trabajo a ${item.movedToName}.'
                    : ' ($stamp); ya estaba aprobado · '
                        '${item.alreadyChannelLabel}. Claude pasó el trabajo a '
                        '${item.movedToName}.'
                : item.movedToName == null
                    ? ' ($stamp). Lo registró Claude.'
                    : ' ($stamp). Lo registró Claude y pasó el trabajo a '
                        '${item.movedToName}.',
          ),
        ],
      ChatReviewKind.deadline => [
          const TextSpan(text: 'Acordado por chat: '),
          quote,
          TextSpan(text: ' ($who, $stamp). Lo puso Claude.'),
        ],
      ChatReviewKind.task => [
          TextSpan(text: 'Claude ${item.noteText}. '),
          quote,
          TextSpan(text: ' ($who, $stamp).'),
        ],
    };
  }

  List<Widget> _actions(VbDensity density) => [
        if (item.needsReview) ...[
          // Un adicional se acepta guardando sus líneas, no con un paso
          // aparte.
          if (item.canAddLines && onAddLines != null)
            VbButton(
              label: item.linesActionLabel,
              density: density,
              onPressed: busy ? null : onAddLines,
            )
          else if (item.canRunStep && onRunStep != null)
            Builder(
              builder: (anchor) => VbButton(
                label: item.step!.label,
                density: density,
                busy: busy,
                onPressed: busy ? null : () => onRunStep!(anchor),
              ),
            )
          else if (onApply != null)
            VbButton(
              label: item.applyLabel,
              density: density,
              busy: busy,
              onPressed: onApply,
            ),
          if (onDismiss != null)
            VbButton(
              label: 'Descartar',
              variant: VbButtonVariant.text,
              density: density,
              onPressed: busy ? null : onDismiss,
            ),
        ] else ...[
          if (item.canAddLines && onAddLines != null)
            VbButton(
              label: item.linesActionLabel,
              density: density,
              onPressed: busy ? null : onAddLines,
            ),
          if (item.canUndo && onUndo != null)
            VbButton(
              label: 'Deshacer',
              variant: VbButtonVariant.text,
              density: density,
              busy: busy,
              onPressed: onUndo,
            ),
        ],
      ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final touch = VbDensity.resolve(context).isTouch;
    final density = touch ? VbDensity.touch : VbDensity.compact;
    final actions = _actions(density);
    final icon = Icon(
      style == ChatReviewNoteStyle.form && !item.needsReview
          ? Icons.auto_awesome_outlined
          : chatReviewIcon(item),
      size: touch ? 16 : 14,
      color: style == ChatReviewNoteStyle.form && !item.needsReview
          ? roles.warning.accent
          : chatReviewIconColor(context, item),
    );
    final textStyle =
        (touch ? theme.textTheme.bodyMedium : theme.textTheme.bodySmall)
            ?.copyWith(color: scheme.onSurface, height: 1.4);
    final text = Text.rich(
      TextSpan(
        children: style == ChatReviewNoteStyle.chat
            ? _chatSpans(const TextStyle(fontWeight: FontWeight.w700))
            : _formSpans(const TextStyle(fontStyle: FontStyle.italic)),
      ),
      style: textStyle,
    );

    final Widget body;
    if (style == ChatReviewNoteStyle.chat && !touch) {
      // En el escritorio la nota es una línea bajo el mensaje, sin caja.
      body = Padding(
        padding: const EdgeInsets.fromLTRB(4, 2, 2, 2),
        child: Wrap(
          spacing: 6,
          runSpacing: 2,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: icon,
                ),
                const SizedBox(width: 6),
                Flexible(child: text),
              ],
            ),
            ...actions,
          ],
        ),
      );
    } else if (style == ChatReviewNoteStyle.chat) {
      // En el teléfono ocupa el ancho, entre dos líneas finas, con botones
      // del alto de un dedo.
      body = DecoratedBox(
        decoration: BoxDecoration(
          border: Border.symmetric(
            horizontal: BorderSide(color: roles.hairline),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: icon,
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: text),
                ],
              ),
              if (actions.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(left: 24, top: 6),
                  child: Wrap(spacing: 8, runSpacing: 6, children: actions),
                ),
            ],
          ),
        ),
      );
    } else {
      body = LayoutBuilder(
        builder: (context, constraints) {
          final stacked = touch || constraints.maxWidth < 420;
          final lead = Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(padding: const EdgeInsets.only(top: 2), child: icon),
              const SizedBox(width: 8),
              Expanded(child: text),
            ],
          );
          if (stacked) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                lead,
                if (actions.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(left: 22, top: 6),
                    child: Wrap(spacing: 8, runSpacing: 6, children: actions),
                  ),
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: lead),
              if (actions.isNotEmpty) ...[
                const SizedBox(width: 8),
                Wrap(spacing: 6, children: actions),
              ],
            ],
          );
        },
      );
    }

    return Semantics(
      container: true,
      label: 'Nota de Claude',
      child: body,
    );
  }
}
