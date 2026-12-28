import 'dart:async';

import 'package:flutter/material.dart';

import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_segmented.dart' show VbDensity;
import '../../purchases/models/supplier_due.dart';
import '../../purchases/models/supplier_due_copy.dart';
import '../../purchases/services/supplier_dues_service.dart';

/// Lo que nos debe un proveedor, arriba de su chat (lienzo «Lo que nos debe un
/// proveedor»): la plata a favor y las piezas por mandar, con el mensaje para
/// cobrarlo y cómo quedó cada una. Sin deudas no ocupa lugar.
class SupplierDuesStrip extends StatefulWidget {
  const SupplierDuesStrip({
    super.key,
    required this.supplierId,
    required this.onRemind,
    this.compact = false,
    this.service,
    this.now,
  });

  final String supplierId;

  /// Deja escrito el recordatorio en el chat: lo manda una persona.
  final ValueChanged<List<SupplierDue>> onRemind;
  final bool compact;

  @visibleForTesting
  final SupplierDuesService? service;
  @visibleForTesting
  final DateTime? now;

  @override
  State<SupplierDuesStrip> createState() => _SupplierDuesStripState();
}

class _SupplierDuesStripState extends State<SupplierDuesStrip> {
  bool _open = false;

  SupplierDuesService get _service =>
      widget.service ?? SupplierDuesService.shared;

  @override
  void initState() {
    super.initState();
    _service.follow();
  }

  @override
  void didUpdateWidget(SupplierDuesStrip old) {
    super.didUpdateWidget(old);
    if (old.supplierId == widget.supplierId) return;
    _open = false;
    _service.follow();
  }

  Future<void> _end(SupplierDue due, SupplierDueEnd how) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final saved = await _service.end(due, how);
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        persist: false,
        content: Text(saved
            ? '${supplierDueTitle(due)} · ${_said(how)}'
            : 'No se guardó'),
        action: saved
            ? SnackBarAction(
                label: 'Deshacer',
                onPressed: () =>
                    unawaited(_service.end(due, SupplierDueEnd.open)),
              )
            : null,
      ));
  }

  static String _said(SupplierDueEnd how) => switch (how) {
        SupplierDueEnd.arrived => 'llegó',
        SupplierDueEnd.discounted => 'se descontó',
        SupplierDueEnd.dropped => 'no corresponde',
        SupplierDueEnd.open => 'pendiente',
      };

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _service,
        builder: (context, _) {
          final dues = _service.of(widget.supplierId);
          if (dues.isEmpty) return const SizedBox.shrink();
          return _strip(context, dues);
        },
      );

  Widget _strip(BuildContext context, List<SupplierDue> dues) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final side = widget.compact ? 12.0 : 18.0;
    final density = widget.compact ? VbDensity.touch : VbDensity.comfortable;
    final line = supplierDuesLine(dues);
    final toAsk = supplierDuesToAsk(dues);
    return Semantics(
      container: true,
      label: 'Lo que nos debe el proveedor',
      child: Container(
        key: const ValueKey('supplier-dues-strip'),
        decoration: BoxDecoration(
          color: theme.scaffoldBackgroundColor,
          border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
        ),
        // Con el detalle abierto, los mensajes siguen a la vista.
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.5,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(side, 8, 4, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          supplierDuesHeading(dues),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          line.isEmpty ? supplierDueState(dues.first)! : line,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14.5,
                            height: 1.25,
                            fontWeight: FontWeight.w700,
                            color: scheme.onSurface,
                            fontFeatures: const [
                              FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (toAsk.isNotEmpty) ...[
                    const SizedBox(width: 10),
                    VbButton(
                      key: const ValueKey('supplier-dues-remind'),
                      label: 'Recordárselo',
                      variant: VbButtonVariant.secondary,
                      density: density,
                      onPressed: () => widget.onRemind(toAsk),
                    ),
                  ],
                  IconButton(
                    key: const ValueKey('supplier-dues-toggle'),
                    tooltip: _open ? 'Cerrar el detalle' : 'Ver el detalle',
                    onPressed: () => setState(() => _open = !_open),
                    icon: Icon(
                      _open ? Icons.expand_less : Icons.expand_more,
                      size: 22,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            if (_open)
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: EdgeInsets.fromLTRB(side, 0, side, 6),
                  children: [
                    for (final due in dues)
                      _DueRow(
                        key: ValueKey('supplier-due-${due.id}'),
                        due: due,
                        now: widget.now ?? DateTime.now().toUtc(),
                        density: density,
                        busy: _service.isBusy(due.id),
                        canClose: !due.isMoney || _service.canCloseMoney,
                        onEnd: (how) => unawaited(_end(due, how)),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _DueRow extends StatelessWidget {
  const _DueRow({
    super.key,
    required this.due,
    required this.now,
    required this.density,
    required this.busy,
    required this.canClose,
    required this.onEnd,
  });

  final SupplierDue due;
  final DateTime now;
  final VbDensity density;
  final bool busy;
  final bool canClose;
  final ValueChanged<SupplierDueEnd> onEnd;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final quiet = TextStyle(
      fontSize: 12.5,
      height: 1.35,
      color: scheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final main = due.isMoney
        ? (due.isDiscounted ? null : SupplierDueEnd.discounted)
        : SupplierDueEnd.arrived;
    return Container(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Text(
                  supplierDueTitle(due),
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Text(supplierDueWhere(due, now: now), style: quiet),
            ],
          ),
          if (supplierDueState(due) case final state?)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(state, style: quiet),
            ),
          if (due.quote case final quote?)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                '«$quote»',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: quiet,
              ),
            ),
          if (canClose)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                children: [
                  if (main case final main?) ...[
                    // Todos del mismo ancho: la columna se lee de arriba abajo.
                    SizedBox(
                      width: 116,
                      child: VbButton(
                        key: ValueKey('supplier-due-main-${due.id}'),
                        label: main == SupplierDueEnd.arrived
                            ? 'Llegó'
                            : 'Se descontó',
                        semanticLabel: main == SupplierDueEnd.arrived
                            ? 'Llegó ${supplierDueTitle(due)}'
                            : 'Se descontó ${supplierDueTitle(due)}',
                        variant: VbButtonVariant.secondary,
                        density: density,
                        expand: true,
                        busy: busy,
                        onPressed: () => onEnd(main),
                      ),
                    ),
                    const SizedBox(width: 4),
                  ],
                  VbButton(
                    key: ValueKey('supplier-due-drop-${due.id}'),
                    label: 'No corresponde',
                    semanticLabel: 'No corresponde ${supplierDueTitle(due)}',
                    variant: VbButtonVariant.text,
                    density: density,
                    onPressed:
                        busy ? null : () => onEnd(SupplierDueEnd.dropped),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
