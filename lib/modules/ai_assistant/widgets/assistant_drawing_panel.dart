import 'package:flutter/material.dart';

import '../../../shared/widgets/vb_skeleton.dart';
import '../models/ai_assistant_destination.dart';
import '../models/assistant_figures.dart';
import '../models/business_cut.dart';
import '../services/assistant_drawing_controller.dart';
import 'assistant_drawing_look.dart';
import 'assistant_drawing_rows.dart';

/// Lo que hay detrás de una barra, en el mismo dibujo: por dónde se miró, sus
/// filas o sus documentos, y la pregunta que nace de ahí.
class AssistantDrawingPanel extends StatelessWidget {
  const AssistantDrawingPanel({
    super.key,
    required this.controller,
    this.caret,
    this.onAsk,
    this.onOpen,
  });

  final AssistantDrawingController controller;

  /// Dónde apunta la flecha, desde la izquierda.
  final double? caret;
  final ValueChanged<String>? onAsk;
  final ValueChanged<AIAssistantEntityRef>? onOpen;

  static const double _inset = 14;

  @override
  Widget build(BuildContext context) {
    final level = controller.level;
    if (level == null) return const SizedBox.shrink();
    final look = AssistantDrawingLook.of(context);
    final ask = onAsk;
    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 6),
      child: CustomPaint(
        painter: _PanelPainter(color: look.panel, caret: caret),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(_inset, 4, _inset, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _Head(look: look, level: level, onBack: controller.back),
              if (level.tabs.length > 1)
                _Tabs(look: look, level: level, onPick: controller.look),
              SizedBox(
                height: 2,
                child: level.isReading && level.cut != null
                    ? const LinearProgressIndicator(minHeight: 2)
                    : null,
              ),
              ..._content(look, level),
              if (ask != null)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: AssistantAskButton(
                    look: look,
                    onPressed: () => ask(level.reference),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _content(AssistantDrawingLook look, BusinessCutLevel level) {
    final failure = level.failure;
    if (failure != null) {
      return <Widget>[
        AssistantDrawingFailure(
          look: look,
          message: failure,
          onRetry: controller.retryInside,
        ),
      ];
    }
    final cut = level.cut;
    if (cut == null) return const <Widget>[_Waiting()];
    if (cut.rows.isEmpty && cut.records.isEmpty) {
      return <Widget>[
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text('Nada anotado', style: look.quiet),
        ),
      ];
    }
    return <Widget>[
      if (cut.rows.isNotEmpty)
        AssistantCutRows(
          cut: cut,
          waterfall: cut.isResultInParts,
          onTap: controller.openInside,
        ),
      for (final (index, record) in cut.records.indexed)
        _RecordRow(
          look: look,
          cut: cut,
          record: record,
          first: index == 0,
          onOpen: onOpen,
        ),
      if (cut.restGroups > 0)
        AssistantMoreRow(
          look: look,
          count: cut.restGroups,
          amount: switch (cut.by == 'record' ? cut.recordUnit : cut.unit) {
            'none' => null,
            final unit => cutAmount(cut.restValue, unit),
          },
          busy: level.isReading,
          onTap: controller.moreInside,
        ),
    ];
  }
}

class _Head extends StatelessWidget {
  const _Head({required this.look, required this.level, required this.onBack});

  final AssistantDrawingLook look;
  final BusinessCutLevel level;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final note = level.context;
    return Container(
      constraints: const BoxConstraints(minHeight: 48),
      // Con el contexto en dos líneas, igual respira.
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: <Widget>[
          Transform.translate(
            offset: const Offset(-12, 0),
            child: IconButton(
              onPressed: onBack,
              tooltip: 'Volver',
              padding: EdgeInsets.zero,
              constraints: BoxConstraints.tightFor(
                width: look.touch ? 48 : 34,
                height: look.touch ? 48 : 40,
              ),
              style: IconButton.styleFrom(
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              icon: Icon(Icons.chevron_left, size: 24, color: look.ink),
            ),
          ),
          Expanded(
            child: Transform.translate(
              offset: const Offset(-8, 0),
              child: Semantics(
                header: true,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      level.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: look.strongBody.copyWith(
                        fontSize: 14.6,
                        height: 1.22,
                        letterSpacing: -0.15,
                      ),
                    ),
                    if (note.isNotEmpty)
                      Text(
                        note,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: look.quiet.copyWith(fontSize: 12.4, height: 1.3),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Text(
            level.amount,
            style: look.strongBody.copyWith(
              fontSize: 15.2,
              letterSpacing: -0.2,
            ),
          ),
        ],
      ),
    );
  }
}

class _Tabs extends StatelessWidget {
  const _Tabs({required this.look, required this.level, required this.onPick});

  final AssistantDrawingLook look;
  final BusinessCutLevel level;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: look.line)),
        ),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: <Widget>[
              for (final (index, tab) in level.tabs.indexed)
                Padding(
                  padding: EdgeInsets.only(left: index == 0 ? 0 : 18),
                  child: _Tab(
                    look: look,
                    label: tab.label,
                    selected: tab.key == level.by,
                    onTap: () => onPick(tab.key),
                  ),
                ),
            ],
          ),
        ),
      );
}

class _Tab extends StatelessWidget {
  const _Tab({
    required this.look,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final AssistantDrawingLook look;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        inMutuallyExclusiveGroup: true,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(6),
            child: Container(
              height: look.touch ? 48 : 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    width: 2.5,
                    color: selected ? look.strong : Colors.transparent,
                  ),
                ),
              ),
              child: Text(
                label,
                style: look.quiet.copyWith(
                  fontWeight: FontWeight.w600,
                  color: selected ? look.ink : look.quietInk,
                ),
              ),
            ),
          ),
        ),
      );
}

/// Un documento: se abre en su pantalla.
class _RecordRow extends StatelessWidget {
  const _RecordRow({
    required this.look,
    required this.cut,
    required this.record,
    required this.first,
    required this.onOpen,
  });

  final AssistantDrawingLook look;
  final BusinessCut cut;
  final BusinessCutRecord record;
  final bool first;
  final ValueChanged<AIAssistantEntityRef>? onOpen;

  static AIAssistantEntityKind? _kindOf(String kind) => switch (kind) {
        'sales_invoice' => AIAssistantEntityKind.salesInvoice,
        'expense' => AIAssistantEntityKind.expense,
        'purchase_invoice' => AIAssistantEntityKind.purchaseInvoice,
        'workshop_job' => AIAssistantEntityKind.workshopJob,
        // Un turno y un movimiento de los libros no tienen dónde abrirse.
        _ => null,
      };

  @override
  Widget build(BuildContext context) {
    final kind = _kindOf(record.kind);
    final open = onOpen;
    final tap = kind == null || open == null
        ? null
        : () => open(AIAssistantEntityRef.verified(kind: kind, id: record.id));
    // La hora sirve cuando se mira un día o una hora; si no, sobra.
    final byClock = cut.start == cut.end ||
        cut.filters.any((filter) => filter.by == 'hour');
    final detail = <String>[
      if (record.detail case final detail?) detail,
      if (record.when(withTime: byClock) case final moment?) moment,
    ].join(' · ');
    final value = record.value == null || cut.recordUnit == 'none'
        ? null
        : cutAmount(record.value!, cut.recordUnit);
    final row = Container(
      constraints: BoxConstraints(minHeight: look.touch ? 52 : 46),
      padding: const EdgeInsets.symmetric(vertical: 7),
      decoration: first
          ? null
          : BoxDecoration(border: Border(top: BorderSide(color: look.line))),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        record.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: look.body.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                    if (tap != null)
                      Padding(
                        padding: const EdgeInsets.only(left: 4),
                        child: Icon(
                          Icons.arrow_outward,
                          size: 14,
                          color: look.quietInk,
                        ),
                      ),
                  ],
                ),
                if (detail.isNotEmpty)
                  Text(
                    detail,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: look.quiet.copyWith(fontSize: 12.4),
                  ),
              ],
            ),
          ),
          if (value != null) ...<Widget>[
            const SizedBox(width: 14),
            Text(value, style: look.strongBody),
          ],
        ],
      ),
    );
    return Semantics(
      container: true,
      button: tap != null,
      label: <String>[
        record.title,
        if (detail.isNotEmpty) detail,
        if (value != null) value,
      ].join(', '),
      onTap: tap,
      excludeSemantics: true,
      child: tap == null ? row : AssistantRowTap(onTap: tap, child: row),
    );
  }
}

/// «Preguntar por esto» deja el tema escrito donde se escribe; la pregunta la
/// termina la persona.
class AssistantAskButton extends StatelessWidget {
  const AssistantAskButton({
    super.key,
    required this.look,
    required this.onPressed,
  });

  final AssistantDrawingLook look;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => AssistantDrawingLink(
        look: look,
        label: 'Preguntar por esto',
        icon: Icons.chat_bubble_outline_rounded,
        onPressed: onPressed,
      );
}

/// Una acción escrita, en la línea del texto.
class AssistantDrawingLink extends StatelessWidget {
  const AssistantDrawingLink({
    super.key,
    required this.look,
    required this.label,
    required this.onPressed,
    this.icon,
  });

  final AssistantDrawingLook look;
  final String label;
  final IconData? icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Transform.translate(
        // El texto parte en la línea de lo demás; el botón, un poco antes.
        offset: const Offset(-8, 0),
        child: TextButton(
          onPressed: onPressed,
          style: TextButton.styleFrom(
            foregroundColor: look.strong,
            minimumSize: Size(0, look.touch ? 48 : 40),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            textStyle: look.body.copyWith(
              fontSize: 13.4,
              fontWeight: FontWeight.w600,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (icon != null) ...<Widget>[
                Icon(icon, size: 16),
                const SizedBox(width: 8),
              ],
              Text(label),
            ],
          ),
        ),
      );
}

/// No llegó: lo que se estaba viendo sigue ahí y se puede pedir de nuevo.
class AssistantDrawingFailure extends StatelessWidget {
  const AssistantDrawingFailure({
    super.key,
    required this.look,
    required this.message,
    required this.onRetry,
  });

  final AssistantDrawingLook look;
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Semantics(
        liveRegion: true,
        child: Row(
          children: <Widget>[
            Icon(Icons.error_outline, size: 17, color: look.bad),
            const SizedBox(width: 7),
            Expanded(child: Text(message, style: look.body)),
            AssistantDrawingLink(
              look: look,
              label: 'Reintentar',
              onPressed: onRetry,
            ),
          ],
        ),
      );
}

/// La silueta de las filas que vienen.
class _Waiting extends StatelessWidget {
  const _Waiting();

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Cargando',
        child: Column(
          children: <Widget>[
            for (final width in const <double>[0.62, 0.44, 0.52])
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: width,
                      child: const VbSkeleton.bar(),
                    ),
                    const SizedBox(height: 9),
                    const VbSkeleton.bar(height: 8),
                  ],
                ),
              ),
          ],
        ),
      );
}

class _PanelPainter extends CustomPainter {
  const _PanelPainter({required this.color, required this.caret});

  final Color color;
  final double? caret;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(13)),
      paint,
    );
    final at = caret?.clamp(18.0, size.width - 18);
    if (at == null) return;
    canvas.drawPath(
      Path()
        ..moveTo(at - 8, 1)
        ..lineTo(at - 1.6, -6.4)
        ..quadraticBezierTo(at, -8, at + 1.6, -6.4)
        ..lineTo(at + 8, 1)
        ..close(),
      paint,
    );
  }

  @override
  bool shouldRepaint(_PanelPainter old) =>
      old.color != color || old.caret != caret;
}
