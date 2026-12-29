import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../models/ai_assistant_answer_blocks.dart';
import '../models/ai_assistant_destination.dart';
import '../models/ai_assistant_document_link.dart';
import '../models/ai_assistant_reference.dart';
import '../services/ai_assistant_document_index.dart';
import 'ai_assistant_answer_pieces.dart';
import 'ai_assistant_surfaces.dart';
import 'assistant_drawing_view.dart';
import 'assistant_goal_view.dart';
import 'assistant_simulator_view.dart';

/// La respuesta del asistente en el chat, en tarjetas sobre el fondo del panel:
/// una con el texto y sus tablas (R-86, 2026-12-14), y una por cada pieza que
/// trae: un dibujo, una cuenta con supuestos, un mensaje para el cliente, el
/// pedido y la lista de «Hoy» (2026-12-16). Las opciones para tocar cierran el
/// turno, después de las tarjetas: las dibuja quien lo arma.
///
/// El texto y las piezas se quedan en [textWidth], que es lo que se lee
/// cómodo; una tabla puede usar todo el ancho que haya.
class AIAssistantAnswerBody extends StatefulWidget {
  const AIAssistantAnswerBody({
    super.key,
    required this.text,
    this.live = false,
    this.textWidth = 460,
    this.latest = true,
    this.onOpenLink,
    this.onAsk,
    this.onOpenRecord,
    this.documents,
    this.onOpenDocument,
  });

  final String text;

  /// Es la última de la conversación: lo que se lee en vivo está abierto.
  final bool latest;

  /// La respuesta todavía se está escribiendo.
  final bool live;
  final double textWidth;
  final void Function(String? href)? onOpenLink;

  /// Deja el comienzo de una pregunta donde se escribe.
  final ValueChanged<String>? onAsk;

  /// Abre en su pantalla un documento al que se llegó tocando un dibujo.
  final ValueChanged<AIAssistantEntityRef>? onOpenRecord;

  /// Qué números de la respuesta son un documento del ERP, y cómo se abre uno.
  final AIAssistantDocumentIndex? documents;
  final ValueChanged<AIAssistantReference>? onOpenDocument;

  @override
  State<AIAssistantAnswerBody> createState() => _AIAssistantAnswerBodyState();
}

class _AIAssistantAnswerBodyState extends State<AIAssistantAnswerBody> {
  /// La respuesta se separa una vez, no en cada cuadro de la conversación: lo
  /// que alguien abrió en un dibujo es de ese dibujo.
  late List<AIAssistantAnswerBlock> _blocks = _parsed();

  List<AIAssistantAnswerBlock> _parsed() =>
      parseAIAssistantAnswer(widget.text, live: widget.live);

  @override
  void initState() {
    super.initState();
    _learnDocuments();
  }

  @override
  void didUpdateWidget(AIAssistantAnswerBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text ||
        oldWidget.live != widget.live ||
        oldWidget.documents != widget.documents) {
      _blocks = _parsed();
      _learnDocuments();
    }
  }

  void _learnDocuments() {
    // A medio escribir, un número todavía puede ser otro.
    if (widget.onOpenDocument != null && !widget.live) {
      widget.documents?.learn(widget.text);
    }
  }

  bool _opens(AIAssistantDocumentLink link) =>
      widget.onOpenDocument != null &&
      !widget.live &&
      widget.documents?[link] != null;

  void _open(String? href) {
    final link = AIAssistantDocumentLink.fromHref(href);
    if (link == null) {
      widget.onOpenLink?.call(href);
      return;
    }
    final reference = widget.documents?[link];
    if (reference != null) widget.onOpenDocument?.call(reference);
  }

  @override
  Widget build(BuildContext context) {
    final documents = widget.documents;
    return documents == null
        ? _answer(context)
        : ListenableBuilder(
            listenable: documents,
            builder: (context, _) => _answer(context),
          );
  }

  Widget _answer(BuildContext context) {
    final theme = Theme.of(context);
    final styleSheet = MarkdownStyleSheet.fromTheme(theme).copyWith(
      p: theme.textTheme.bodyMedium?.copyWith(
        color: theme.colorScheme.onSurface,
        height: 1.5,
      ),
      a: _linkStyle(theme),
    );
    final open = widget.onOpenLink == null && widget.onOpenDocument == null
        ? null
        : _open;
    final textWidth = widget.textWidth;
    const inset = EdgeInsets.fromLTRB(AISurface.inset, 13, AISurface.inset, 14);
    const drawingInset =
        EdgeInsets.fromLTRB(AISurface.inset, 14, AISurface.inset, 12);
    // Todas las tarjetas parten y terminan en la misma línea.
    Widget card(Widget child, {bool wide = false}) => ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: wide ? double.infinity : textWidth + inset.horizontal,
          ),
          child: SizedBox(width: double.infinity, child: child),
        );

    final pieces = <Widget>[];
    // El texto y sus tablas, seguidos, son una sola tarjeta.
    var prose = <Widget>[];
    var hasTable = false;
    void closeProse() {
      if (prose.isEmpty) return;
      pieces.add(card(
        AISurface(
          padding: inset,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: _spaced(prose),
          ),
        ),
        wide: hasTable,
      ));
      prose = <Widget>[];
      hasTable = false;
    }

    void add(Widget piece) {
      closeProse();
      pieces.add(card(piece));
    }

    for (final block in _blocks) {
      switch (block) {
        case AIAssistantAnswerText(:final markdown):
          prose.add(ConstrainedBox(
            constraints: BoxConstraints(maxWidth: textWidth),
            child: MarkdownBody(
              data: AIAssistantDocumentLink.linked(markdown, _opens),
              styleSheet: styleSheet,
              onTapLink: open == null ? null : (_, href, __) => open(href),
            ),
          ));
        case AIAssistantAnswerTable():
          prose.add(AIAssistantComparisonTable(
            table: block.opening(_opens),
            onOpenLink: open,
          ));
          hasTable = true;
        case AIAssistantAnswerDrawing(:final drawing):
          add(AISurface(
            padding: drawingInset,
            child: AssistantDrawingView(
              drawing: drawing,
              onAsk: widget.onAsk,
              onOpen: widget.onOpenRecord,
            ),
          ));
        case AIAssistantAnswerGoal(:final goal):
          add(AISurface(
            padding: drawingInset,
            child: AssistantGoalView(goal: goal),
          ));
        case AIAssistantAnswerSimulator(:final simulator):
          add(AISurface(
            padding: drawingInset,
            child: AssistantSimulatorView(
              simulator: simulator,
              onAsk: widget.onAsk,
            ),
          ));
        case AIAssistantAnswerLivePiece():
          add(AIAssistantLivePieceView(
            piece: block,
            latest: widget.latest,
            answer: widget.text,
          ));
        case AIAssistantAnswerMessage():
          add(AIAssistantMessagePiece(message: block));
        case AIAssistantAnswerOptions():
          break;
      }
    }
    closeProse();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: _spaced(pieces),
    );
  }

  static List<Widget> _spaced(List<Widget> children) => <Widget>[
        for (final (index, child) in children.indexed) ...<Widget>[
          if (index > 0) const SizedBox(height: 12),
          child,
        ],
      ];
}

/// Una comparación en el chat: la primera columna nombra la opción, las cifras
/// van a la derecha y la celda en negrita es la que gana.
///
/// Cada columna toma el ancho de lo que dice. Si no caben, primero se juntan,
/// después las de cifras parten su título y las de texto lo que dicen; si ni
/// así, la tabla se desliza hacia el lado y la primera columna se queda, para
/// saber de quién es cada dato. Deslizar es lo último: lo que queda a la
/// derecha suele ser el resultado (2026-12-16).
class AIAssistantComparisonTable extends StatelessWidget {
  const AIAssistantComparisonTable({
    super.key,
    required this.table,
    this.onOpenLink,
  });

  final AIAssistantAnswerTable table;
  final void Function(String? href)? onOpenLink;

  @override
  Widget build(BuildContext context) {
    final look = _TableLook.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final layout = _TableLayout.measure(
          table: table,
          look: look,
          available: constraints.maxWidth,
          scaler: MediaQuery.textScalerOf(context),
          direction: Directionality.of(context),
        );
        final last = table.columns.length;
        if (!layout.slides) {
          return _TableSlice(
            table: table,
            look: look,
            layout: layout,
            from: 0,
            to: last,
            speaks: true,
            onOpenLink: onOpenLink,
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            DecoratedBox(
              decoration: BoxDecoration(
                border: Border(right: BorderSide(color: look.line)),
              ),
              child: Padding(
                padding: const EdgeInsets.only(right: _gap / 2),
                child: _TableSlice(
                  table: table,
                  look: look,
                  layout: layout,
                  from: 0,
                  to: 1,
                  speaks: true,
                  onOpenLink: onOpenLink,
                ),
              ),
            ),
            Expanded(
              child: _SlidingColumns(
                child: Padding(
                  padding: const EdgeInsets.only(left: _gap / 2),
                  child: _TableSlice(
                    table: table,
                    look: look,
                    layout: layout,
                    from: 1,
                    to: last,
                    // La primera columna ya dice la fila entera.
                    speaks: false,
                    onOpenLink: onOpenLink,
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Entre columna y columna, y lo menos que pueden juntarse.
const double _gap = 20;
const double _tightGap = 12;
const double _rowPadding = 11;
const double _minRowHeight = 42;

/// Lo que se toca, en el texto y en las tablas. Lleva una raya suave además de
/// su color: en oscuro el color de la acción es casi el de la letra.
TextStyle _linkStyle(ThemeData theme) {
  final color = theme.colorScheme.primary;
  return TextStyle(
    color: color,
    decoration: TextDecoration.underline,
    decorationColor: color.withValues(alpha: .45),
  );
}

class _TableLook {
  const _TableLook({
    required this.header,
    required this.cell,
    required this.name,
    required this.line,
    required this.quiet,
    required this.winner,
    required this.link,
  });

  factory _TableLook.of(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final roles = theme.extension<VinabikeThemeRoles>();
    const figures = <FontFeature>[FontFeature.tabularFigures()];
    final cell = DefaultTextStyle.of(context).style.merge(
          theme.textTheme.bodyMedium?.copyWith(
            color: scheme.onSurface,
            height: 1.35,
            fontFeatures: figures,
          ),
        );
    return _TableLook(
      header: cell.merge(theme.textTheme.labelMedium?.copyWith(
        color: scheme.onSurfaceVariant,
        fontWeight: FontWeight.w700,
        height: 1.3,
      )),
      cell: cell,
      name: cell.copyWith(fontWeight: FontWeight.w700),
      line: scheme.outlineVariant,
      quiet: scheme.onSurfaceVariant,
      winner: roles?.success.accent ?? scheme.primary,
      link: _linkStyle(theme),
    );
  }

  final TextStyle header;
  final TextStyle cell;
  final TextStyle name;
  final Color line;
  final Color quiet;
  final Color winner;
  final TextStyle link;

  TextSpan span(AIAssistantTableCell cell, {required bool names}) {
    final base = names ? name : this.cell;
    if (cell.isMissing) {
      return TextSpan(text: '—', style: base.copyWith(color: quiet));
    }
    return TextSpan(
      style: base,
      children: <InlineSpan>[
        for (final part in cell.spans)
          TextSpan(
            text: part.text,
            style: part.href != null
                ? link
                : !part.strong
                    ? null
                    : TextStyle(
                        fontWeight: FontWeight.w800,
                        // La cifra que gana, en el color del acierto; un
                        // nombre en negrita sólo pesa más.
                        color: cell.isFigure && !names ? winner : null,
                      ),
          ),
      ],
    );
  }
}

/// Los anchos de las columnas y el alto de cada fila, medidos con el texto.
class _TableLayout {
  const _TableLayout({
    required this.widths,
    required this.gap,
    required this.headerHeight,
    required this.rowHeights,
    required this.slides,
  });

  /// Más ancha que esto, una celda se parte en líneas.
  static const double _widest = 230;

  /// Hasta dónde se achica una columna de texto antes de deslizar la tabla.
  static const double _narrowest = 96;

  factory _TableLayout.measure({
    required AIAssistantAnswerTable table,
    required _TableLook look,
    required double available,
    required TextScaler scaler,
    required TextDirection direction,
  }) {
    Size size(InlineSpan span, {double width = double.infinity}) {
      final painter = TextPainter(
        text: span,
        textDirection: direction,
        textScaler: scaler,
      )..layout(maxWidth: width);
      final measured = painter.size;
      painter.dispose();
      return measured;
    }

    final columns = table.columns;
    final headers = <TextSpan>[
      for (final column in columns)
        TextSpan(text: column.label, style: look.header),
    ];
    // Un punto de más: el dibujo redondea distinto que la medida y una palabra
    // justa se iba a la línea siguiente.
    double widest(Iterable<InlineSpan> spans) =>
        spans
            .map((span) => size(span).width)
            .fold<double>(0, math.max)
            .ceilToDouble() +
        1;
    final bodies = <double>[
      for (var column = 0; column < columns.length; column += 1)
        widest(<InlineSpan>[
          for (final row in table.rows)
            look.span(row[column], names: column == 0),
        ]),
    ];
    var widths = <double>[
      for (var column = 0; column < columns.length; column += 1)
        math.min(
          _widest,
          math.max(widest(<InlineSpan>[headers[column]]), bodies[column]),
        ),
    ];
    var gap = _gap;
    double total() => widths.fold<double>(0, (sum, width) => sum + width);

    var slides = false;
    if (available.isFinite) {
      var excess = total() + gap * (columns.length - 1) - available;
      if (excess > 0 && columns.length > 1) {
        final roomy = widths;
        final closer =
            math.min(excess / (columns.length - 1), _gap - _tightGap);
        gap -= closer;
        excess -= closer * (columns.length - 1);

        // Las columnas ceden en proporción a lo que les sobra.
        void yieldDownTo(double? Function(int column) floor) {
          final spares = <double>[
            for (var column = 0; column < columns.length; column += 1)
              math.max(0, widths[column] - (floor(column) ?? widths[column])),
          ];
          final slack = spares.fold<double>(0, (sum, value) => sum + value);
          if (excess <= 0 || slack <= 0) return;
          final given = math.min(excess, slack);
          widths = <double>[
            for (var column = 0; column < columns.length; column += 1)
              widths[column] - given * spares[column] / slack,
          ];
          excess -= given;
        }

        // Una cifra no se parte: su título sí, entre palabras.
        yieldDownTo((column) => columns[column].alignEnd
            ? math.max(
                bodies[column],
                widest(<InlineSpan>[
                  for (final word in columns[column].label.split(' '))
                    TextSpan(text: word, style: look.header),
                ]),
              )
            : null);
        yieldDownTo((column) => columns[column].alignEnd ? null : _narrowest);
        if (excess > 0) {
          slides = true;
          widths = roomy;
          gap = _gap;
        }
      } else if (excess <= 0) {
        final gaps = gap * (columns.length - 1);
        // Respira hasta un tercio más, sin llegar a separar las cifras de su
        // fila en una pantalla ancha.
        final room = math.min(available, (total() + gaps) * 1.35);
        final grow = (room - gaps) / total();
        for (var column = 0; column < columns.length; column += 1) {
          widths[column] *= grow;
        }
      }
    }

    double tallest(Iterable<double> heights) =>
        heights.fold<double>(0, math.max).ceilToDouble();
    return _TableLayout(
      widths: widths,
      gap: gap,
      headerHeight: tallest(<double>[
        for (var column = 0; column < columns.length; column += 1)
          size(headers[column], width: widths[column]).height,
      ]),
      rowHeights: <double>[
        for (final row in table.rows)
          math.max(
            _minRowHeight,
            tallest(<double>[
                  for (var column = 0; column < columns.length; column += 1)
                    size(
                      look.span(row[column], names: column == 0),
                      width: widths[column],
                    ).height,
                ]) +
                2 * _rowPadding,
          ),
      ],
      slides: slides,
    );
  }

  final List<double> widths;
  final double gap;
  final double headerHeight;
  final List<double> rowHeights;

  /// No cabe: la primera columna se queda y las demás se deslizan.
  final bool slides;
}

/// Las columnas [from] a [to] de la tabla, con su encabezado.
class _TableSlice extends StatelessWidget {
  const _TableSlice({
    required this.table,
    required this.look,
    required this.layout,
    required this.from,
    required this.to,
    required this.speaks,
    required this.onOpenLink,
  });

  final AIAssistantAnswerTable table;
  final _TableLook look;
  final _TableLayout layout;
  final int from;
  final int to;

  /// Si un lector de pantalla lee las filas desde aquí.
  final bool speaks;
  final void Function(String? href)? onOpenLink;

  @override
  Widget build(BuildContext context) {
    final slice = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        ExcludeSemantics(
          child: _row(
            height: layout.headerHeight + 8,
            lined: true,
            alignment: CrossAxisAlignment.end,
            cell: (column) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                table.columns[column].label,
                style: look.header,
                textAlign: table.columns[column].alignEnd
                    ? TextAlign.end
                    : TextAlign.start,
              ),
            ),
          ),
        ),
        for (final (index, row) in table.rows.indexed)
          Semantics(
            container: speaks,
            label: speaks ? _spoken(row) : null,
            link: speaks && _link(row) != null ? true : null,
            onTap: speaks ? _link(row) : null,
            excludeSemantics: true,
            child: _opening(
              _link(row),
              _row(
                height: layout.rowHeights[index],
                lined: index < table.rows.length - 1,
                alignment: CrossAxisAlignment.center,
                cell: (column) => _cell(row[column], column),
              ),
            ),
          ),
      ],
    );
    return speaks ? slice : ExcludeSemantics(child: slice);
  }

  Widget _row({
    required double height,
    required bool lined,
    required CrossAxisAlignment alignment,
    required Widget Function(int column) cell,
  }) =>
      Container(
        height: height,
        decoration: lined
            ? BoxDecoration(
                border: Border(bottom: BorderSide(color: look.line)))
            : null,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: alignment,
          children: <Widget>[
            for (var column = from; column < to; column += 1) ...<Widget>[
              if (column > from) SizedBox(width: layout.gap),
              SizedBox(width: layout.widths[column], child: cell(column)),
            ],
          ],
        ),
      );

  Widget _cell(AIAssistantTableCell cell, int column) {
    final text = Text.rich(
      look.span(cell, names: column == 0),
      textAlign:
          table.columns[column].alignEnd ? TextAlign.end : TextAlign.start,
    );
    final open = onOpenLink;
    final links = cell.spans.where((span) => span.href != null);
    if (open == null || links.isEmpty) return text;
    return _opening(() => open(links.first.href), text);
  }

  Widget _opening(VoidCallback? open, Widget child) => open == null
      ? child
      : MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: open,
            child: child,
          ),
        );

  /// El primer enlace de la fila: lo abre la fila entera, que es lo que se
  /// alcanza a tocar en un teléfono. Una celda con otro abre el suyo.
  VoidCallback? _link(List<AIAssistantTableCell> row) {
    final open = onOpenLink;
    if (open == null) return null;
    for (final cell in row) {
      for (final span in cell.spans) {
        if (span.href != null) return () => open(span.href);
      }
    }
    return null;
  }

  /// «Andes. Cámara 29: Best 1.75/2.4. Precio neto: $1.790. Stock: sin dato.»
  String _spoken(List<AIAssistantTableCell> row) {
    final parts = <String>[
      if (!row.first.isMissing) row.first.text.trim(),
      for (var column = 1; column < row.length; column += 1)
        '${table.columns[column].label}: '
            '${row[column].isMissing ? 'sin dato' : row[column].text.trim()}',
    ];
    return '${parts.join('. ')}.';
  }
}

/// Las columnas que no caben, deslizándose. El borde se desvanece mientras
/// quede algo hacia ese lado.
class _SlidingColumns extends StatefulWidget {
  const _SlidingColumns({required this.child});

  final Widget child;

  @override
  State<_SlidingColumns> createState() => _SlidingColumnsState();
}

class _SlidingColumnsState extends State<_SlidingColumns> {
  final ScrollController _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        // Antes del primer dibujo no hay medidas, y lo normal es que falte.
        final position =
            _controller.hasClients && _controller.position.hasContentDimensions
                ? _controller.position
                : null;
        final ends =
            position != null && position.pixels >= position.maxScrollExtent - 1;
        return ShaderMask(
          key: const ValueKey<String>('ai-answer-table-fade'),
          blendMode: BlendMode.dstIn,
          shaderCallback: (bounds) => LinearGradient(
            colors: <Color>[
              Colors.black,
              Colors.black,
              ends ? Colors.black : Colors.transparent,
            ],
            stops: <double>[
              0,
              bounds.width <= 0 ? 1 : math.max(0, 1 - 36 / bounds.width),
              1,
            ],
          ).createShader(bounds),
          child: child,
        );
      },
      child: Scrollbar(
        controller: _controller,
        child: SingleChildScrollView(
          controller: _controller,
          scrollDirection: Axis.horizontal,
          child: widget.child,
        ),
      ),
    );
  }
}
