import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/assistant_figures.dart';
import '../models/business_cut.dart';
import 'assistant_drawing_look.dart';

/// Las filas de un corte: el nombre, la cifra y su barra. La misma pieza para un
/// ranking, para un total que termina en otro y para lo que hay adentro de una
/// barra.
class AssistantCutRows extends StatelessWidget {
  const AssistantCutRows({
    super.key,
    required this.cut,
    required this.onTap,
    this.waterfall = false,
    this.highlight,
    this.isOpen,
    this.inside,
  });

  final BusinessCut cut;

  /// Nulo si no hay nada que abrir.
  final ValueChanged<BusinessCutRow>? onTap;

  /// Cada fila resta de la primera, y al final se lee lo que quedó.
  final bool waterfall;

  /// La fila de la que habla el dibujo.
  final String? highlight;
  final bool Function(BusinessCutRow row)? isOpen;

  /// Lo que se abre, debajo de su fila.
  final Widget Function(BusinessCutRow row)? inside;

  @override
  Widget build(BuildContext context) {
    final look = AssistantDrawingLook.of(context);
    final marks = waterfall ? _waterfall(look) : _ranking(look);
    final open = onTap;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (final mark in marks) ...<Widget>[
          AssistantBarRow(
            look: look,
            mark: mark,
            open: mark.row != null && (isOpen?.call(mark.row!) ?? false),
            onTap: open != null && (mark.row?.opens ?? false)
                ? () => open(mark.row!)
                : null,
          ),
          if (mark.row != null && (isOpen?.call(mark.row!) ?? false))
            if (inside case final inside?) inside(mark.row!),
        ],
      ],
    );
  }

  List<AssistantBarMark> _ranking(AssistantDrawingLook look) {
    final most = cut.rows.fold<double>(
      0,
      (most, row) => math.max(
        most,
        math.max(row.value.abs(), row.previous?.abs() ?? 0),
      ),
    );
    final scale = most == 0 ? 1.0 : most;
    final named = cut.rows.any((row) => row.key == highlight);
    return <AssistantBarMark>[
      for (final (index, row) in cut.rows.indexed)
        AssistantBarMark(
          row: row,
          name: row.label,
          amount: cut.amount(row.value),
          to: row.value.abs() / scale,
          color: look.bar(
            negative: row.value < 0,
            selected: named ? row.key == highlight : index == 0,
          ),
          before: row.previous == null ? null : row.previous!.abs() / scale,
        ),
    ];
  }

  List<AssistantBarMark> _waterfall(AssistantDrawingLook look) {
    final rows = cut.rows;
    // Si el asistente escribió también el final, ésa es la fila que lo nombra.
    final before = rows
        .take(rows.length - 1)
        .fold<double>(0, (sum, row) => sum + row.value);
    final told = !cut.isLive &&
        rows.length > 2 &&
        (rows.last.value - before).abs() < 1 &&
        rows.last.value != 0;
    final steps = told ? rows.sublist(0, rows.length - 1) : rows;
    final left = steps.fold<double>(0, (sum, row) => sum + row.value);
    var most = 0.0;
    var running = 0.0;
    for (final row in steps) {
      running += row.value;
      most = math.max(most, running);
    }
    final scale = most <= 0 ? 1.0 : most;
    double share(double value) => math.max(value, 0) / scale;

    final marks = <AssistantBarMark>[];
    running = 0;
    for (final (index, row) in steps.indexed) {
      final was = running;
      running += row.value;
      marks.add(AssistantBarMark(
        row: row,
        name: row.label,
        amount: cut.amount(row.value),
        from: index == 0 ? 0 : share(math.min(was, running)),
        to: share(math.max(was, running)),
        base: index == 0 ? 0 : share(math.min(was, running)),
        color: index == 0 ? look.strong : look.second,
      ));
    }
    marks.add(AssistantBarMark(
      name: told ? rows.last.label : 'Quedó',
      amount: cut.amount(left),
      to: left < 0 ? math.min(1, -left / scale) : share(left),
      color: left < 0 ? look.bad : look.good,
      isTotal: true,
    ));
    return marks;
  }
}

/// Lo que se dibuja de una fila, en partes de lo ancho.
@immutable
class AssistantBarMark {
  const AssistantBarMark({
    required this.name,
    required this.amount,
    required this.to,
    required this.color,
    this.from = 0,
    this.base = 0,
    this.before,
    this.row,
    this.isTotal = false,
  });

  final String name;
  final String amount;
  final double from;
  final double to;
  final Color color;

  /// Lo que queda antes de la marca, en un total que se va restando.
  final double base;

  /// Dónde llegaba en el período con que se compara.
  final double? before;
  final BusinessCutRow? row;
  final bool isTotal;
}

class AssistantBarRow extends StatelessWidget {
  const AssistantBarRow({
    super.key,
    required this.look,
    required this.mark,
    required this.open,
    required this.onTap,
  });

  final AssistantDrawingLook look;
  final AssistantBarMark mark;
  final bool open;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tap = onTap;
    final name = mark.isTotal || open ? look.strongBody : look.body;
    final row = Padding(
      padding: const EdgeInsets.fromLTRB(0, 8, 0, 9),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: <Widget>[
              Expanded(
                child: Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        mark.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        // En dos líneas, la flecha igual va al lado del texto.
                        textWidthBasis: TextWidthBasis.longestLine,
                        style: name,
                      ),
                    ),
                    if (mark.row?.estimated ?? false)
                      Padding(
                        padding: const EdgeInsets.only(left: 7),
                        child: Text('aprox.', style: look.quiet),
                      ),
                    if (tap != null)
                      AssistantRowChevron(look: look, open: open),
                  ],
                ),
              ),
              const SizedBox(width: 14),
              Text(mark.amount, style: look.strongBody),
            ],
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 8,
            child: CustomPaint(
              painter: _BarPainter(mark: mark, look: look),
            ),
          ),
        ],
      ),
    );
    return Semantics(
      container: true,
      button: tap != null,
      expanded: tap == null ? null : open,
      label: '${mark.name}, ${mark.amount}'
          '${mark.row?.estimated ?? false ? ', aproximado' : ''}',
      onTap: tap,
      excludeSemantics: true,
      child: tap == null ? row : AssistantRowTap(onTap: tap, child: row),
    );
  }
}

/// Se toca la fila entera, también el aire de los lados.
class AssistantRowTap extends StatelessWidget {
  const AssistantRowTap({super.key, required this.onTap, required this.child});

  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: child,
        ),
      );
}

/// La flecha que dice que la fila se abre.
class AssistantRowChevron extends StatelessWidget {
  const AssistantRowChevron({
    super.key,
    required this.look,
    required this.open,
  });

  final AssistantDrawingLook look;
  final bool open;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return Padding(
      padding: const EdgeInsets.only(left: 3),
      child: AnimatedRotation(
        turns: open ? 0.25 : 0,
        duration: still ? Duration.zero : const Duration(milliseconds: 160),
        child: Icon(Icons.chevron_right, size: 18, color: look.quietInk),
      ),
    );
  }
}

class _BarPainter extends CustomPainter {
  const _BarPainter({required this.mark, required this.look});

  final AssistantBarMark mark;
  final AssistantDrawingLook look;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = Radius.circular(size.height / 2);
    final rail = RRect.fromRectAndRadius(Offset.zero & size, radius);
    canvas
      ..drawRRect(rail, Paint()..color = look.track)
      ..save()
      ..clipRRect(rail);
    if (mark.base > 0) {
      canvas.drawRect(
        Rect.fromLTWH(0, 0, size.width * mark.base, size.height),
        Paint()..color = look.faint,
      );
    }
    final from = size.width * mark.from;
    // Lo muy chico igual se ve.
    final to = math.max(size.width * mark.to, from + 3);
    canvas
      ..drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(from, 0, math.min(to, size.width), size.height),
          radius,
        ),
        Paint()..color = mark.color,
      )
      ..restore();
    final before = mark.before;
    if (before != null) {
      final x = (size.width * before).clamp(1.5, size.width - 1.5);
      canvas.drawLine(
        Offset(x, -3),
        Offset(x, size.height + 3),
        Paint()
          ..color = look.ink
          ..strokeWidth = 2.5
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(_BarPainter old) =>
      old.mark.from != mark.from ||
      old.mark.to != mark.to ||
      old.mark.base != mark.base ||
      old.mark.before != mark.before ||
      old.mark.color != mark.color ||
      old.look.track != look.track;
}

/// Los grupos que no caben: cuántos son, cuánto suman, y se piden con un toque.
class AssistantMoreRow extends StatelessWidget {
  const AssistantMoreRow({
    super.key,
    required this.look,
    required this.count,
    required this.amount,
    required this.onTap,
    this.busy = false,
  });

  final AssistantDrawingLook look;
  final int count;

  /// Nulo si lo que falta no se suma.
  final String? amount;
  final VoidCallback onTap;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final style = look.quiet.copyWith(fontWeight: FontWeight.w600);
    return Semantics(
      button: true,
      label: 'Ver $count más',
      onTap: busy ? null : onTap,
      excludeSemantics: true,
      child: AssistantRowTap(
        onTap: busy ? () {} : onTap,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: look.rowHeight),
          child: Row(
            children: <Widget>[
              Text('$count más', style: style),
              const SizedBox(width: 3),
              if (busy)
                const Padding(
                  padding: EdgeInsets.only(left: 6),
                  child: SizedBox.square(
                    dimension: 13,
                    child: CircularProgressIndicator(strokeWidth: 1.8),
                  ),
                )
              else
                Icon(Icons.expand_more, size: 18, color: look.quietInk),
              const Spacer(),
              if (amount case final amount?) Text(amount, style: look.quiet),
            ],
          ),
        ),
      ),
    );
  }
}
