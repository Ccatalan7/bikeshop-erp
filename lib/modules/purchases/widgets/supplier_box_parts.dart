import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/change_mark.dart';
import '../../accounting/models/cash_count_copy.dart';
import '../../accounting/widgets/cash_ahead_forms.dart' show AheadDateField;
import '../../accounting/widgets/cash_count_parts.dart'
    show CashAmountField, CashPick;
import '../../ai_assistant/widgets/ai_assistant_surfaces.dart';
import '../../ai_assistant/widgets/ai_row_button.dart';
import '../../inventory/widgets/stock_count_parts.dart'
    show StockCountField, StockCountPhoto, stockCountNumber;
import '../models/supplier_box.dart';
import '../models/supplier_box_copy.dart';
import '../models/supplier_due.dart';
import '../models/supplier_due_copy.dart';
import '../services/supplier_box_controller.dart';
import '../services/supplier_dues_service.dart';
import 'supplier_pack_sheet.dart' show SupplierListingPhoto;

// Las piezas de «Llegó la caja» (`supplier_box_view.dart`).

const List<FontFeature> _figures = [FontFeature.tabularFigures()];

/// Una línea del pedido: se marca lo que sale de la caja.
class SupplierBoxRow extends StatelessWidget {
  const SupplierBoxRow({
    super.key,
    required this.line,
    required this.controller,
    required this.touch,
    required this.focusNode,
    required this.last,
    required this.onChoose,
    required this.onNext,
    required this.onPrevious,
  });

  final SupplierBoxLine line;
  final SupplierBoxController controller;
  final bool touch;
  final FocusNode focusNode;
  final bool last;

  /// Ver qué producto es, o decirlo.
  final VoidCallback onChoose;
  final VoidCallback onNext;
  final VoidCallback onPrevious;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final product = controller.productOf(line);
    final marked = controller.isMarked(line);
    final arrived = controller.arrivedOf(line);
    final missing = line.quantity - (arrived ?? line.quantity);
    final waiting =
        !marked && controller.pending == SupplierBoxPending.unmarked;
    final enabled = !controller.isSaving && !controller.isPacking;
    final toggle = enabled ? () => controller.toggle(line) : null;
    final name = product?.name ?? supplierBoxLineName(line);
    // Lo que reconoció Claude se compara con la foto de lo que se compró, no con
    // la de la ficha.
    final listing =
        line.photoUrl != null && (line.isGuess || product?.imageUrl == null);
    return InkWell(
      // Tocar la fila es marcarla.
      onTap: toggle,
      excludeFromSemantics: true,
      canRequestFocus: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(touch ? 4 : 6, 8, touch ? 12 : 14, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                _Mark(
                  key: ValueKey('box-mark-${line.id}'),
                  label: name,
                  arrived: arrived,
                  waiting: waiting,
                  onTap: toggle,
                ),
                Semantics(
                  button: true,
                  label: 'Ver qué producto es $name',
                  excludeSemantics: true,
                  onTap: enabled ? onChoose : null,
                  child: InkWell(
                    key: ValueKey('box-photo-${line.id}'),
                    onTap: enabled ? onChoose : null,
                    canRequestFocus: false,
                    borderRadius: BorderRadius.circular(11),
                    child: IgnorePointer(
                      // Sin foto en la ficha, la de lo que se compró.
                      child: listing
                          ? SupplierListingPhoto(url: line.photoUrl)
                          : StockCountPhoto(url: product?.imageUrl),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: touch ? 14.8 : 14.5,
                          height: 1.26,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.1,
                          color: scheme.onSurface,
                        ),
                      ),
                      if (line.isComing) const _Sub('Todavía en camino'),
                      if (line.isGuess && product != null && !marked)
                        _Sub(
                          'Por confirmar',
                          color: VinabikeThemeRoles.of(context)
                              .warning
                              .onContainer,
                        ),
                      if (product == null && line.pack != null)
                        if (supplierBoxPack(line) case final pack?) _Sub(pack),
                      if (product == null)
                        _Choose(
                          key: ValueKey('box-choose-${line.id}'),
                          label: controller.isLoose(line)
                              ? 'Insumo, sin ficha'
                              : 'Elegir producto',
                          touch: touch,
                          waiting: controller.pending ==
                                  SupplierBoxPending.product &&
                              controller.needsProduct(line),
                          onTap: enabled ? onChoose : null,
                        )
                      else if (arrived != null && missing != 0)
                        _Sub('Pedidas ${line.quantity}', strong: true)
                      else if (supplierBoxPack(line) case final pack?)
                        _Sub(pack)
                      else if (line.code case final code?)
                        _Sub(code),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                StockCountField(
                  key: ValueKey('box-count-${line.id}'),
                  label: 'Cuántas venían de $name',
                  count: arrived,
                  hint: '${line.quantity}',
                  asking: missing > 0,
                  touch: touch,
                  enabled: enabled,
                  focusNode: focusNode,
                  last: last,
                  onChanged: (count) => controller.setArrived(line, count),
                  onNext: onNext,
                  onPrevious: onPrevious,
                ),
              ],
            ),
            if (missing > 0)
              Padding(
                padding: EdgeInsets.fromLTRB(touch ? 8 : 48, 9, 0, 3),
                child: Row(
                  children: [
                    for (final charged in const [false, true]) ...[
                      if (charged) const SizedBox(width: 8),
                      Expanded(
                        child: CashPick(
                          key: ValueKey('box-charged-${line.id}-$charged'),
                          label: switch ((charged, missing == 1)) {
                            (false, true) => 'No la cobraron',
                            (false, false) => 'No las cobraron',
                            (true, true) => 'La cobraron',
                            (true, false) => 'Las cobraron',
                          },
                          semanticLabel:
                              '${charged ? 'Cobraron' : 'No cobraron'} las $missing que faltan de $name',
                          selected: controller.chargedMissing(line) == charged,
                          touch: touch,
                          onPressed: () =>
                              controller.setChargedMissing(line, charged),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Sub extends StatelessWidget {
  const _Sub(this.text, {this.strong = false, this.color});

  final String text;
  final bool strong;

  /// Un estado, y no un dato.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: strong ? 13.5 : 12.5,
          height: 1.3,
          fontWeight: strong
              ? FontWeight.w700
              : color == null
                  ? FontWeight.w400
                  : FontWeight.w600,
          color: color ??
              (strong
                  ? VinabikeThemeRoles.of(context).warning.onContainer
                  : scheme.onSurfaceVariant),
          fontFeatures: _figures,
        ),
      ),
    );
  }
}

/// La casilla, con su blanco de 48.
class _Mark extends StatelessWidget {
  const _Mark({
    super.key,
    required this.label,
    required this.arrived,
    required this.waiting,
    required this.onTap,
  });

  final String label;

  /// Nulo si no se ha marcado; cero si no venía.
  final int? arrived;

  /// Se quiso ingresar y ésta sigue sin marcar.
  final bool waiting;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final warning = VinabikeThemeRoles.of(context).warning.accent;
    final (icon, color) = switch (arrived) {
      null => (
          Icons.check_box_outline_blank,
          waiting ? warning : scheme.onSurfaceVariant
        ),
      0 => (Icons.indeterminate_check_box_outlined, warning),
      _ => (Icons.check_box_rounded, scheme.primary),
    };
    return Semantics(
      checked: (arrived ?? 0) > 0,
      enabled: onTap != null,
      label: arrived == 0 ? '$label, no venía' : label,
      excludeSemantics: true,
      onTap: onTap,
      child: InkResponse(
        onTap: onTap,
        canRequestFocus: false,
        radius: 24,
        child: SizedBox.square(
          dimension: 48,
          child: Icon(icon, size: 25, color: color),
        ),
      ),
    );
  }
}

/// «Elegir producto», debajo de una línea que todavía no tiene el suyo.
class _Choose extends StatelessWidget {
  const _Choose({
    super.key,
    required this.label,
    required this.touch,
    required this.waiting,
    required this.onTap,
  });

  final String label;
  final bool touch;
  final bool waiting;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Transform.translate(
      // Su blanco de 48 no separa el enlace de la línea a la que pertenece.
      offset: Offset(-AILink.padding, touch ? -9 : -2),
      child: AILink(
        label: label,
        touch: touch,
        color: waiting
            ? VinabikeThemeRoles.of(context).warning.onContainer
            : scheme.primary,
        onPressed: onTap,
      ),
    );
  }
}

/// Lo que dice el papel: número, fecha y total.
class SupplierBoxPaperCard extends StatefulWidget {
  const SupplierBoxPaperCard({
    super.key,
    required this.controller,
    required this.onDone,
  });

  final SupplierBoxController controller;

  /// Enter en el último campo.
  final VoidCallback onDone;

  @override
  State<SupplierBoxPaperCard> createState() => _SupplierBoxPaperCardState();
}

class _SupplierBoxPaperCardState extends State<SupplierBoxPaperCard> {
  late final TextEditingController _number =
      TextEditingController(text: widget.controller.number);

  @override
  void didUpdateWidget(SupplierBoxPaperCard old) {
    super.didUpdateWidget(old);
    if (_number.text.trim() != widget.controller.number) {
      _number.text = widget.controller.number;
    }
  }

  @override
  void dispose() {
    _number.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final controller = widget.controller;
    final box = controller.box!;
    final asking = controller.pending == SupplierBoxPending.paper;
    final today = controller.today;
    final paid = supplierBoxPaid(box, controller.total, now: controller.now);
    final matches = box.settles(controller.total);
    return IgnorePointer(
      ignoring: controller.isSaving,
      child: AISurface(
        padding: const EdgeInsets.fromLTRB(14, 18, 14, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 6,
                  child: TextField(
                    key: const ValueKey('box-number'),
                    controller: _number,
                    maxLength: 60,
                    autocorrect: false,
                    keyboardType: TextInputType.text,
                    textInputAction: TextInputAction.done,
                    onChanged: controller.setNumber,
                    onSubmitted: (_) => widget.onDone(),
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface,
                      fontFeatures: _figures,
                    ),
                    decoration: InputDecoration(
                      labelText: box.isOnline ? 'Compra' : 'Factura',
                      hintText: 'Número',
                      hintStyle: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w400,
                        color: scheme.onSurfaceVariant,
                      ),
                      floatingLabelBehavior: FloatingLabelBehavior.always,
                      counterText: '',
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 5,
                  child: AheadDateField(
                    key: const ValueKey('box-on'),
                    label: 'Fecha',
                    value: controller.on,
                    first: today.subtract(const Duration(days: 120)),
                    last: today,
                    today: today,
                    onChanged: controller.setOn,
                    short: true,
                  ),
                ),
              ],
            ),
            if (asking && controller.number.isEmpty)
              _Doubt(box.isOnline
                  ? 'Sin número de compra'
                  : 'Sin número de factura'),
            const SizedBox(height: 18),
            CashAmountField(
              key: const ValueKey('box-total'),
              label: controller.box?.noTax == true ? 'Total' : 'Total con IVA',
              value: controller.total,
              onChanged: controller.setTotal,
              onSubmitted: widget.onDone,
            ),
            if (asking && controller.isTotalFar)
              _Doubt('Las líneas suman ${cashMoney(controller.expectedTotal)}'),
            if (paid != null) ...[
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Icon(
                      matches ? Icons.check : Icons.account_balance_outlined,
                      size: 17,
                      color: matches
                          ? roles.success.accent
                          : scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      paid,
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.35,
                        fontWeight: FontWeight.w600,
                        color: matches
                            ? roles.success.onContainer
                            : scheme.onSurface,
                        fontFeatures: _figures,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Lo que hay que mirar antes del segundo toque.
class _Doubt extends StatelessWidget {
  const _Doubt(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
        liveRegion: true,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(2, 7, 0, 0),
          child: Text(
            text,
            style: TextStyle(
              fontSize: 13.5,
              height: 1.3,
              fontWeight: FontWeight.w700,
              color: VinabikeThemeRoles.of(context).warning.onContainer,
              fontFeatures: _figures,
            ),
          ),
        ),
      );
}

/// La caja ya entró: cuántas unidades y en qué compra quedó.
class SupplierBoxEnteredCard extends StatelessWidget {
  const SupplierBoxEnteredCard({
    super.key,
    required this.entered,
    this.online = false,
    this.orderId,
  });

  final SupplierBoxEntered entered;

  /// El pedido, para decir quién ingresó la caja.
  final String? orderId;

  /// De una publicación: su número es el de la compra y no el de una factura.
  final bool online;

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context);
    final shell = roles.shell;
    final dark = roles.brightness == Brightness.dark;
    final number = entered.number;
    return Semantics(
      container: true,
      liveRegion: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: dark ? shell.raised : shell.canvas,
          borderRadius: BorderRadius.circular(17),
          border: dark ? Border.all(color: shell.edge) : null,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 17, 20, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.check, size: 18, color: shell.positive),
                  const SizedBox(width: 7),
                  Text(
                    entered.already ? 'Ya estaba ingresada' : 'Ingresada',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: shell.positive,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: ChangeMark(
                        recordId: orderId ?? '',
                        slot: 'received',
                        color: shell.mutedForeground,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text.rich(
                TextSpan(children: [
                  TextSpan(
                    text: entered.already
                        ? cashMoney(entered.total)
                        : '${entered.units}',
                    style: const TextStyle(
                      fontSize: 41,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -1.4,
                    ),
                  ),
                  if (!entered.already)
                    TextSpan(
                      text: entered.units == 1
                          ? ' unidad en el taller'
                          : ' unidades en el taller',
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                      ),
                    ),
                ]),
                style: TextStyle(
                  height: 1.12,
                  color: shell.foreground,
                  fontFeatures: _figures,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                [
                  if (number != null)
                    '${online ? 'Compra' : 'Factura'} $number',
                  if (!entered.already) cashMoney(entered.total),
                  entered.isPaid ? 'pagada' : 'por pagar',
                ].join(' · '),
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.35,
                  color: shell.mutedForeground,
                  fontFeatures: _figures,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Un trabajo que esperaba algo de la caja.
class SupplierBoxJobRow extends StatelessWidget {
  const SupplierBoxJobRow({
    super.key,
    required this.job,
    required this.touch,
    required this.onOpen,
  });

  final SupplierBoxJob job;
  final bool touch;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final who = job.who ?? job.number;
    return Padding(
      padding: const EdgeInsets.fromLTRB(AISurface.inset, 10, 12, 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(
                  TextSpan(children: [
                    TextSpan(text: who),
                    if (job.who != null)
                      TextSpan(
                        text: '  ${job.number}',
                        style: TextStyle(
                          fontSize: 12.8,
                          fontWeight: FontWeight.w500,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                  ]),
                  style: TextStyle(
                    fontSize: 15,
                    height: 1.28,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.1,
                    color: scheme.onSurface,
                    fontFeatures: _figures,
                  ),
                ),
                if (job.products.isNotEmpty) _Sub(job.products.join(', ')),
              ],
            ),
          ),
          const SizedBox(width: 12),
          AIRowButton(
            key: ValueKey('box-job-${job.id}'),
            label: 'Abrir',
            busy: false,
            touch: touch,
            width: 84,
            semanticLabel: 'Abrir el trabajo de $who',
            onPressed: onOpen,
          ),
        ],
      ),
    );
  }
}

/// Una pieza que quedó debiendo en una compra anterior: puede venir en esta caja.
class SupplierBoxDueRow extends StatefulWidget {
  const SupplierBoxDueRow({
    super.key,
    required this.due,
    required this.now,
    required this.touch,
    this.service,
  });

  final SupplierDue due;
  final DateTime now;
  final bool touch;

  @visibleForTesting
  final SupplierDuesService? service;

  @override
  State<SupplierBoxDueRow> createState() => _SupplierBoxDueRowState();
}

class _SupplierBoxDueRowState extends State<SupplierBoxDueRow> {
  bool _here = false, _busy = false, _failed = false;

  Future<void> _set(bool here) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _failed = false;
    });
    final saved = await (widget.service ?? SupplierDuesService.shared)
        .end(widget.due, here ? SupplierDueEnd.arrived : SupplierDueEnd.open);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _failed = !saved;
      if (saved) _here = here;
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final success = VinabikeThemeRoles.of(context).success;
    final title = supplierDueTitle(widget.due);
    return Padding(
      padding: const EdgeInsets.fromLTRB(AISurface.inset, 10, 12, 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 15,
                    height: 1.28,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.1,
                    color: scheme.onSurface,
                    fontFeatures: _figures,
                  ),
                ),
                _Sub(_failed
                    ? 'No se guardó'
                    : supplierDueWhere(widget.due, now: widget.now)),
              ],
            ),
          ),
          const SizedBox(width: 12),
          if (_here) ...[
            Icon(Icons.check, size: 18, color: success.accent),
            const SizedBox(width: 5),
            Text(
              'Llegó',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: success.onContainer,
              ),
            ),
            AILink(
              key: ValueKey('box-due-undo-${widget.due.id}'),
              label: 'Deshacer',
              touch: widget.touch,
              onPressed: () => _set(false),
            ),
          ] else
            AIRowButton(
              key: ValueKey('box-due-${widget.due.id}'),
              label: 'Llegó',
              busy: _busy,
              touch: widget.touch,
              width: 84,
              semanticLabel: 'Llegó $title',
              onPressed: () => _set(true),
            ),
        ],
      ),
    );
  }
}

/// Algo que se pidió y no viene en la factura: se lee, no se marca.
class SupplierBoxUnbilledRow extends StatelessWidget {
  const SupplierBoxUnbilledRow({super.key, required this.item});

  final SupplierBoxUnbilled item;

  @override
  Widget build(BuildContext context) {
    final quiet = TextStyle(
      fontSize: 14,
      height: 1.3,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      fontFeatures: _figures,
    );
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(
            horizontal: AISurface.inset, vertical: 11),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Expanded(
              child: Text(
                item.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: quiet,
              ),
            ),
            const SizedBox(width: 14),
            Text(
              stockCountNumber(item.quantity),
              style: quiet.copyWith(fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }
}

/// Cuánto hay ahora de uno.
class SupplierBoxStockRow extends StatelessWidget {
  const SupplierBoxStockRow({super.key, required this.product});

  final SupplierBoxStock product;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(11, 9, 18, 9),
        child: Row(
          children: [
            ExcludeSemantics(child: StockCountPhoto(url: product.imageUrl)),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    product.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.28,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.1,
                      color: scheme.onSurface,
                    ),
                  ),
                  _Sub('Había ${stockCountNumber(product.before)}'),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Text(
              stockCountNumber(product.after),
              style: TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.4,
                color: scheme.onSurface,
                fontFeatures: _figures,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
