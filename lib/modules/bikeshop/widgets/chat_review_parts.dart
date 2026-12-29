import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../shared/widgets/vb_segmented.dart' show VbDensity;

/// Las piezas que comparten las dos pestañas de «Claude en los chats»
/// («Acuerdos» y «Respuestas»): la línea que se abre, el título de un grupo y
/// el porqué que se pliega.

/// Lo que se toca al final de una fila («⋯», el chat): 48 con el dedo.
double chatReviewAsideSide(BuildContext context) =>
    VbDensity.resolve(context).isTouch ? 48 : 32;
const double chatReviewAsideIcon = 20;

/// Cuánto sale del margen lo que se toca, para que su ícono quede a la línea
/// de lo demás.
double chatReviewAsideOverhang(BuildContext context) =>
    (chatReviewAsideSide(context) - chatReviewAsideIcon) / 2;

/// A qué altura va la primera línea de una fila: la del botón y la de «⋯».
const double chatReviewFirstLine = 7;

/// La línea que dice cómo está y abre el resto. Lo que se cambia rara vez va
/// adentro.
class ChatReviewToggle extends StatelessWidget {
  const ChatReviewToggle({
    super.key,
    required this.label,
    this.open = false,
    this.onToggle,
    this.toggleKey,
    this.detail,
    this.dot,
    this.gutter = 16,
    this.expand = true,
  });

  final String label;
  final String? detail;

  /// Cómo va: el color de su punto.
  final Color? dot;
  final bool open;

  /// Nulo si aquí sólo se lee.
  final VoidCallback? onToggle;
  final Key? toggleKey;
  final double gutter;

  /// Toma todo el ancho, o sólo el de su texto.
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Text.rich(
      TextSpan(
        text: label,
        children: [
          if (detail != null)
            TextSpan(
              text: '  $detail',
              style: TextStyle(
                fontWeight: FontWeight.w500,
                color: scheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        color: scheme.onSurface,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    final row = Container(
      constraints: const BoxConstraints(minHeight: 48),
      padding: EdgeInsets.symmetric(horizontal: gutter),
      child: Row(
        mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
        children: [
          if (dot != null) ...[
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
            ),
            const SizedBox(width: 9),
          ],
          if (expand) Expanded(child: text) else Flexible(child: text),
          if (onToggle != null) ...[
            const SizedBox(width: 4),
            AnimatedRotation(
              turns: open ? 0.5 : 0,
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 160),
              child: Icon(
                Icons.expand_more,
                size: 20,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
    if (onToggle == null) return row;
    return Semantics(
      button: true,
      expanded: open,
      label: [label, if (detail != null) detail].join(', '),
      excludeSemantics: true,
      onTap: onToggle,
      child: InkWell(
        key: toggleKey,
        onTap: onToggle,
        borderRadius: expand ? null : BorderRadius.circular(8),
        child: row,
      ),
    );
  }
}

/// El título de un grupo de filas: su día, o «Por revisar».
class ChatReviewGroup extends StatelessWidget {
  const ChatReviewGroup({
    super.key,
    required this.label,
    required this.gutter,
  });

  final String label;
  final double gutter;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(gutter, 18, gutter, 4),
      child: Semantics(
        header: true,
        child: Text(
          label,
          style: theme.textTheme.bodySmall?.copyWith(
            fontWeight: FontWeight.w600,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

/// Lo que explica una fila: primero lo que importa, en negrita, y después lo
/// demás. Si no cabe en [lines], se lee entero con un toque.
class ChatReviewWhy extends StatefulWidget {
  const ChatReviewWhy({
    super.key,
    required this.parts,
    this.lead,
    this.leadColor,
    this.lines = 1,
  });

  final String? lead;
  final Color? leadColor;
  final List<String> parts;
  final int lines;

  @override
  State<ChatReviewWhy> createState() => _ChatReviewWhyState();
}

class _ChatReviewWhyState extends State<ChatReviewWhy> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final lead = widget.lead;
    final parts = [
      for (final part in widget.parts)
        if (part.trim().isNotEmpty) part.trim(),
    ];
    if (lead == null && parts.isEmpty) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final text = TextSpan(
      style: theme.textTheme.bodySmall
          ?.copyWith(color: scheme.onSurfaceVariant, height: 1.5),
      children: [
        if (lead != null)
          TextSpan(
            text: parts.isEmpty ? lead : '$lead · ',
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: widget.leadColor ?? scheme.onSurface,
            ),
          ),
        TextSpan(text: parts.join(' ')),
      ],
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: text,
          maxLines: widget.lines,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )
          // Mientras la barra se abre, un cuadro mide menos que la flecha.
          ..layout(maxWidth: math.max(0, constraints.maxWidth - 24));
        final folds = painter.didExceedMaxLines;
        painter.dispose();
        final touch = VbDensity.resolve(context).isTouch;
        final body = Container(
          constraints: BoxConstraints(minHeight: folds && touch ? 48 : 0),
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment:
                _open ? CrossAxisAlignment.start : CrossAxisAlignment.center,
            children: [
              Flexible(
                child: Text.rich(
                  text,
                  maxLines: folds && !_open ? widget.lines : null,
                  overflow: folds && !_open ? TextOverflow.ellipsis : null,
                ),
              ),
              if (folds)
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: Icon(
                    _open ? Icons.expand_less : Icons.expand_more,
                    size: 18,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        );
        if (!folds) return body;
        return Semantics(
          button: true,
          expanded: _open,
          child: InkWell(
            onTap: () => setState(() => _open = !_open),
            borderRadius: BorderRadius.circular(6),
            child: body,
          ),
        );
      },
    );
  }
}
