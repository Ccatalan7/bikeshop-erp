import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../bikeshop/models/job_next_step.dart' show jobStepMoney;
import '../models/expense_page.dart';

/// Cuánto cabe en una fila, por el ancho que tiene la lista y no la ventana:
/// con un panel abierto al lado la lista se angosta.
enum ExpenseRoom {
  /// Día, qué fue, categoría, medio y monto en una línea.
  wide,

  /// Sin el medio.
  medium,

  /// Dos líneas: el teléfono, o la lista con un panel al lado.
  narrow;

  static ExpenseRoom of(double width) => width >= 980
      ? wide
      : width >= 720
          ? medium
          : narrow;

  double get side => this == narrow ? 16 : 24;
}

const _dayWidth = 72.0;
const _amountWidth = 120.0;

/// «lun 28».
String expenseDay(DateTime day) =>
    DateFormat('EEE d', 'es').format(day).replaceAll('.', '');

/// «Diciembre», o «Diciembre 2025» si no es de este año.
String expenseMonthName(DateTime month, {required DateTime today}) {
  final name = DateFormat('MMMM', 'es').format(month);
  final title = '${name[0].toUpperCase()}${name.substring(1)}';
  return month.year == today.year ? title : '$title ${month.year}';
}

TextStyle? _figure(BuildContext context, TextStyle? base) =>
    base?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);

/// El mes, cuánto se fue y, en el que corre, cuánto iba el anterior a esta
/// altura: un mes a medias contra uno entero no dice nada.
class ExpenseMonthHeader extends StatelessWidget {
  const ExpenseMonthHeader({
    super.key,
    required this.month,
    required this.today,
    required this.room,
    this.figures,
    this.previous,
    this.isFirst = false,
  });

  final DateTime month;
  final DateTime today;
  final ExpenseRoom room;
  final ExpenseMonth? figures;

  /// Sólo en el mes que corre.
  final ExpenseMonth? previous;
  final bool isFirst;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final title = theme.textTheme.titleLarge
        ?.copyWith(fontWeight: FontWeight.w700, color: scheme.onSurface);
    final total = figures?.total;
    final byNow = previous?.byNow;
    final before = total == null || byNow == null
        ? null
        : Text(
            '${DateFormat('MMMM', 'es').format(previous!.month)} al '
            '${today.day}: ${jobStepMoney(byNow)}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: _figure(context, theme.textTheme.bodyMedium)
                ?.copyWith(color: scheme.onSurfaceVariant),
          );
    return Container(
      padding: EdgeInsets.fromLTRB(room.side, isFirst ? 16 : 30, room.side, 8),
      decoration: BoxDecoration(
        border: Border(
            bottom: BorderSide(color: VinabikeThemeRoles.of(context).hairline)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(expenseMonthName(month, today: today),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: title),
                ),
              ),
              if (before != null && room != ExpenseRoom.narrow) ...[
                before,
                const SizedBox(width: 20),
              ],
              if (total != null)
                Text(jobStepMoney(total), style: _figure(context, title)),
            ],
          ),
          if (before != null && room == ExpenseRoom.narrow) before,
        ],
      ),
    );
  }
}

/// Un gasto, o los sueldos de un día en una línea que se abre.
class ExpenseRowView extends StatelessWidget {
  const ExpenseRowView({
    super.key,
    required this.row,
    required this.room,
    required this.isOpen,
    required this.onToggle,
    required this.onOpen,
  });

  final ExpenseRow row;
  final ExpenseRoom room;

  /// El grupo muestra cada sueldo.
  final bool isOpen;
  final VoidCallback onToggle;
  final ValueChanged<ExpenseItem> onOpen;

  @override
  Widget build(BuildContext context) {
    if (!row.isGroup) {
      final item = row.items.single;
      return _Line(
        key: ValueKey('expense-${item.id}'),
        room: room,
        day: expenseDay(row.day),
        what: item.what,
        who: item.who,
        kind: item.kind,
        method: item.method,
        amount: item.total,
        isVoid: item.isVoid,
        mark: item.isVoid
            ? 'Anulado'
            : item.isDraft
                ? 'Borrador'
                : null,
        owes: item.owes,
        onTap: () => onOpen(item),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Line(
          key: ValueKey(row.key),
          room: room,
          day: expenseDay(row.day),
          what: '${row.items.length} sueldos',
          who: row.names,
          kind: row.items.first.kind,
          method: row.method ?? 'Varios',
          amount: row.total,
          isOpen: isOpen,
          onTap: onToggle,
        ),
        if (isOpen)
          for (final item in row.items)
            _Line(
              key: ValueKey('expense-${item.id}'),
              room: room,
              what: item.what,
              kind: item.kind,
              method: item.method,
              amount: item.total,
              owes: item.owes,
              isVoid: item.isVoid,
              onTap: () => onOpen(item),
            ),
      ],
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({
    super.key,
    required this.room,
    required this.what,
    required this.amount,
    required this.onTap,
    this.day,
    this.who,
    this.kind,
    this.method,
    this.mark,
    this.owes = 0,
    this.isVoid = false,
    this.isOpen,
  });

  final ExpenseRoom room;

  /// `null`: es uno de los sueldos de la línea de arriba.
  final String? day;
  final String what;
  final String? who;
  final String? kind;
  final String? method;
  final double amount;

  /// Sólo lo que no es normal: todos los demás están pagados.
  final String? mark;
  final double owes;
  final bool isVoid;

  /// `null`: no se abre aquí.
  final bool? isOpen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final quiet =
        theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant);
    final ink = theme.textTheme.bodyLarge?.copyWith(
      fontWeight: day == null ? FontWeight.w400 : FontWeight.w600,
      color: isVoid ? scheme.onSurfaceVariant : scheme.onSurface,
    );
    final marks = [
      if (owes > 0) (text: 'Falta ${jobStepMoney(owes)}', tone: roles.warning),
      if (mark != null) (text: mark!, tone: roles.neutral),
    ];
    final amountText = Text(
      jobStepMoney(amount),
      textAlign: TextAlign.right,
      style: _figure(context, ink)
          ?.copyWith(decoration: isVoid ? TextDecoration.lineThrough : null),
    );
    final chevron = isOpen == null
        ? null
        : Icon(isOpen! ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
            size: 20, color: scheme.onSurfaceVariant);

    final Widget content;
    if (room == ExpenseRoom.narrow) {
      final below = [day, who, kind].whereType<String>().toSet().join(' · ');
      content = Padding(
        padding: EdgeInsets.fromLTRB(
            room.side + (day == null ? 16 : 0), 10, room.side, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Expanded(
                child: Row(children: [
                  Flexible(
                    child: Text(what,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ink),
                  ),
                  if (chevron != null) chevron,
                ]),
              ),
              const SizedBox(width: 12),
              amountText,
            ]),
            const SizedBox(height: 2),
            Text(below,
                maxLines: 1, overflow: TextOverflow.ellipsis, style: quiet),
            if (marks.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Wrap(spacing: 6, runSpacing: 4, children: [
                  for (final mark in marks) ExpenseMark(mark.text, mark.tone),
                ]),
              ),
          ],
        ),
      );
    } else {
      content = Padding(
        padding: EdgeInsets.symmetric(horizontal: room.side),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 46),
          child: Row(children: [
            SizedBox(
              width: day == null ? _dayWidth + 16 : _dayWidth,
              child: day == null ? null : Text(day!, maxLines: 1, style: quiet),
            ),
            Expanded(
              flex: 20,
              child: Row(children: [
                Flexible(
                  child: Text.rich(
                    TextSpan(children: [
                      TextSpan(text: what, style: ink),
                      if (who != null) TextSpan(text: '   $who', style: quiet),
                    ]),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (chevron != null) ...[const SizedBox(width: 4), chevron],
                for (final mark in marks) ...[
                  const SizedBox(width: 8),
                  ExpenseMark(mark.text, mark.tone),
                ],
              ]),
            ),
            const SizedBox(width: 16),
            Expanded(
              flex: 9,
              child: Text(kind ?? 'Sin categoría',
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: quiet),
            ),
            if (room == ExpenseRoom.wide)
              Expanded(
                flex: 5,
                child: Text(expenseMethodName(method),
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: quiet),
              ),
            SizedBox(width: _amountWidth, child: amountText),
          ]),
        ),
      );
    }
    return MergeSemantics(
      child: Semantics(
        button: true,
        expanded: isOpen,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: roles.hairline)),
              ),
              child: content,
            ),
          ),
        ),
      ),
    );
  }
}

/// «Tarjeta de Crédito/Débito» es «Tarjeta».
String expenseMethodName(String? method) => method == null
    ? 'Sin medio'
    : method.replaceFirst(
        RegExp(r'^Tarjeta de Cr[eé]dito/D[eé]bito$', caseSensitive: false),
        'Tarjeta');

/// Lo que no es normal: «Falta $12.000», «Anulado».
class ExpenseMark extends StatelessWidget {
  const ExpenseMark(this.text, this.tone, {super.key});

  final String text;
  final VinabikeSemanticTone tone;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          color: tone.container,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          child: Text(
            text,
            maxLines: 1,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: tone.onContainer, fontWeight: FontWeight.w600),
          ),
        ),
      );
}
