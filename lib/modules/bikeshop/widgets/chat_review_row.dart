import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_segmented.dart' show VbDensity;
import '../services/chat_review_service.dart';
import 'chat_review_note.dart' show chatReviewIcon, chatReviewIconColor;
import 'chat_review_parts.dart';

/// Una cosa que Claude registró o propone: qué es, de quién, el mensaje que
/// la prueba y, si falta algo, un solo botón. En dos meses se aplicó 19 veces,
/// se descartó una y se deshizo otra: eso, el chat y el trabajo van en «⋯». El
/// título abre el trabajo y el mensaje, su chat.
class ChatReviewRow extends StatelessWidget {
  const ChatReviewRow({
    super.key,
    required this.item,
    required this.wide,
    required this.gutter,
    required this.running,
    required this.onOpenJob,
    required this.onOpenChat,
    required this.onApply,
    required this.onDismiss,
    required this.onUndo,
    required this.onAddLines,
    required this.onRunStep,
    this.stepping = false,
  });

  final ChatReviewItem item;
  final bool wide;
  final double gutter;

  /// El comando que va en camino: sus botones quedan quietos.
  final ChatReviewCommand? running;
  final VoidCallback? onOpenJob;
  final VoidCallback? onOpenChat;
  final VoidCallback onApply;
  final VoidCallback onDismiss;
  final VoidCallback onUndo;
  final VoidCallback onAddLines;
  final ValueChanged<BuildContext> onRunStep;

  /// Su paso se está marcando en la tabla.
  final bool stepping;

  /// Los botones de una lista, todos del mismo ancho.
  static const double _buttonWidth = 168;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final button = _button(context);
    final state = Text(
      item.stateLabel,
      textAlign: wide ? TextAlign.end : TextAlign.start,
      style: theme.textTheme.bodySmall?.copyWith(
        color: scheme.onSurfaceVariant,
      ),
    );
    final heading = Padding(
      padding: const EdgeInsets.only(top: chatReviewFirstLine, bottom: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            item.headline,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w600,
              color: scheme.onSurface,
              height: 1.3,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            item.metaLine,
            style: theme.textTheme.bodySmall
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
          // En el teléfono, en qué quedó va aquí: al lado no cabe.
          if (!wide && button == null) state,
        ],
      ),
    );
    final link = onOpenJob == null
        ? heading
        : Semantics(
            link: true,
            hint: 'Abre el trabajo',
            child: InkWell(
              onTap: onOpenJob,
              borderRadius: BorderRadius.circular(6),
              child: heading,
            ),
          );
    final more = _More(
      item: item,
      running: running,
      onOpenChat: onOpenChat,
      onOpenJob: onOpenJob,
      onDismiss: item.needsReview ? onDismiss : null,
      onUndo: item.canUndo ? onUndo : null,
    );
    // Con un botón al lado, en qué está se lee con el porqué.
    final said = [
      _Quote(item: item, onTap: onOpenChat),
      ChatReviewWhy(
        lead: button == null ? null : item.waitsFor,
        leadColor: item.state == ChatReviewState.failed
            ? VinabikeThemeRoles.of(context).danger.accent
            : null,
        parts: item.explains,
        lines: wide ? 1 : 2,
      ),
    ];

    return Padding(
      padding: EdgeInsets.fromLTRB(
        gutter,
        5,
        gutter - chatReviewAsideOverhang(context),
        wide || button != null ? 10 : 0,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: chatReviewFirstLine),
            child: Icon(
              chatReviewIcon(item),
              size: 18,
              // Lo hecho es lo normal: el color queda para lo que espera.
              color: item.needsReview
                  ? chatReviewIconColor(context, item)
                  : scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: 12),
          if (wide) ...[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [link, ...said],
              ),
            ),
            const SizedBox(width: 24),
            if (button != null)
              SizedBox(width: _buttonWidth, child: button)
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 260),
                child: Padding(
                  padding: const EdgeInsets.only(top: chatReviewFirstLine + 1),
                  child: state,
                ),
              ),
            const SizedBox(width: 2),
            more,
          ] else
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [Expanded(child: link), more],
                  ),
                  Padding(
                    padding: EdgeInsets.only(
                        right: chatReviewAsideOverhang(context)),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ...said,
                        if (button != null) ...[
                          const SizedBox(height: 4),
                          SizedBox(width: _buttonWidth, child: button),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// Lo único que se aprieta en la fila. Un adicional se acepta guardando sus
  /// líneas, y un paso, marcándolo en la tabla: no hay un «Aplicar» aparte.
  Widget? _button(BuildContext context) {
    final free = running == null && !stepping;
    Widget button(String label, VoidCallback onPressed, {bool busy = false}) =>
        VbButton(
          label: label,
          variant: VbButtonVariant.secondary,
          density: VbDensity.resolve(context),
          expand: true,
          busy: busy,
          onPressed: free ? onPressed : null,
        );
    if (item.canAddLines) return button(item.linesActionLabel, onAddLines);
    if (!item.needsReview) return null;
    if (item.canRunStep) {
      return Builder(
        builder: (anchor) => button(
          item.step!.label,
          () => onRunStep(anchor),
          busy: stepping,
        ),
      );
    }
    return button(
      item.applyLabel,
      onApply,
      busy: running == ChatReviewCommand.apply,
    );
  }
}

enum _MoreAction {
  chat('Ver en el chat', Icons.chat_bubble_outline),
  job('Abrir el trabajo', Icons.open_in_new),
  dismiss('Descartar', Icons.close),
  undo('Deshacer', Icons.undo);

  const _MoreAction(this.label, this.icon);

  final String label;
  final IconData icon;
}

/// «⋯»: lo que se hace a veces, en el mismo lugar de cada fila. Lo que quita
/// algo va al final, separado.
class _More extends StatelessWidget {
  const _More({
    required this.item,
    required this.running,
    required this.onOpenChat,
    required this.onOpenJob,
    required this.onDismiss,
    required this.onUndo,
  });

  final ChatReviewItem item;
  final ChatReviewCommand? running;
  final VoidCallback? onOpenChat;
  final VoidCallback? onOpenJob;
  final VoidCallback? onDismiss;
  final VoidCallback? onUndo;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final side = chatReviewAsideSide(context);
    final actions = {
      _MoreAction.chat: onOpenChat,
      _MoreAction.job: onOpenJob,
      _MoreAction.dismiss: onDismiss,
      _MoreAction.undo: onUndo,
    }..removeWhere((_, run) => run == null);
    if (actions.isEmpty) return SizedBox(width: side);
    if (running == ChatReviewCommand.dismiss ||
        running == ChatReviewCommand.undo) {
      return SizedBox.square(
        dimension: side,
        child: const Center(
          child: SizedBox.square(
            dimension: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }
    PopupMenuItem<_MoreAction> entry(_MoreAction action) => PopupMenuItem(
          value: action,
          height: side > 40 ? side : 40,
          child: Row(
            children: [
              Icon(action.icon, size: 18, color: scheme.onSurfaceVariant),
              const SizedBox(width: 12),
              Text(action.label),
            ],
          ),
        );
    bool takesAway(_MoreAction action) =>
        action == _MoreAction.dismiss || action == _MoreAction.undo;
    final opens = actions.keys.where((action) => !takesAway(action));
    final ends = actions.keys.where(takesAway);
    return SizedBox.square(
      dimension: side,
      child: PopupMenuButton<_MoreAction>(
        key: ValueKey('chat-review-more-${item.id}'),
        tooltip: 'Más opciones',
        enabled: running == null,
        padding: EdgeInsets.zero,
        position: PopupMenuPosition.under,
        icon: Icon(
          Icons.more_horiz,
          size: chatReviewAsideIcon,
          color: scheme.onSurfaceVariant,
        ),
        onSelected: (action) => actions[action]!(),
        itemBuilder: (_) => [
          for (final action in opens) entry(action),
          if (opens.isNotEmpty && ends.isNotEmpty) const PopupMenuDivider(),
          for (final action in ends) entry(action),
        ],
      ),
    );
  }
}

/// Lo que se dijo en el chat, con quién y cuándo. Al tocarlo se abre ahí.
class _Quote extends StatelessWidget {
  const _Quote({required this.item, required this.onTap});

  final ChatReviewItem item;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final touch = VbDensity.resolve(context).isTouch;
    return Semantics(
      button: onTap != null,
      hint: onTap == null ? null : 'Abre el chat',
      child: InkWell(
        key: ValueKey('chat-review-quote-${item.id}'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          constraints: BoxConstraints(minHeight: touch ? 48 : 0),
          padding: const EdgeInsets.symmetric(vertical: 5),
          alignment: touch ? AlignmentDirectional.centerStart : null,
          child: Text.rich(
            TextSpan(
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: scheme.onSurface, height: 1.4),
              children: [
                if (item.quote.isNotEmpty) TextSpan(text: '«${item.quote}»  '),
                TextSpan(
                  text: item.messageMoment,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
