import 'dart:async';

import 'package:flutter/material.dart';

import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_segmented.dart' show VbDensity;
import '../../accounting/models/cash_count_copy.dart' show cashMoney;
import '../../purchases/models/supplier_transfer.dart';
import '../../purchases/models/supplier_transfer_copy.dart';
import '../../purchases/services/supplier_dues_service.dart';
import '../../purchases/services/supplier_transfer_service.dart';
import 'supplier_chat_strip.dart';

/// Lo que ya se le transfirió a un proveedor y todavía no tiene su compra,
/// arriba de su chat: nadie lo paga de nuevo, y lo anotado por error se deshace.
/// Sólo lo ve quien lleva la contabilidad. Sin nada no ocupa lugar.
class SupplierAdvancesStrip extends StatefulWidget {
  const SupplierAdvancesStrip({
    super.key,
    required this.supplierId,
    this.compact = false,
    this.now,
  });

  final String supplierId;
  final bool compact;

  @visibleForTesting
  final DateTime? now;

  @override
  State<SupplierAdvancesStrip> createState() => _SupplierAdvancesStripState();
}

class _SupplierAdvancesStripState extends State<SupplierAdvancesStrip> {
  bool _open = false;
  String? _busy;

  SupplierDuesService get _service => SupplierDuesService.shared;

  @override
  void initState() {
    super.initState();
    _service.follow();
  }

  @override
  void didUpdateWidget(SupplierAdvancesStrip old) {
    super.didUpdateWidget(old);
    if (old.supplierId == widget.supplierId) return;
    _open = false;
    _service.follow();
  }

  Future<void> _undo(SupplierAdvance advance) async {
    if (_busy != null) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _busy = advance.id);
    var said = 'Transferencia deshecha';
    try {
      await SupplierTransferService.shared.undo(advance.id);
    } on SupplierTransferException catch (error) {
      said = error.problem.label;
    }
    if (mounted) setState(() => _busy = null);
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(said)));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _service,
        builder: (context, _) {
          final advances = _service.advancesOf(widget.supplierId);
          if (advances.isEmpty) return const SizedBox.shrink();
          return _strip(context, advances);
        },
      );

  Widget _strip(BuildContext context, List<SupplierAdvance> advances) {
    final now = widget.now ?? DateTime.now().toUtc();
    final total = advances.fold(0, (sum, advance) => sum + advance.amount);
    return SupplierChatStrip(
      name: 'supplier-advances',
      label: 'Lo transferido al proveedor sin su compra',
      heading: 'Transferido · falta la compra',
      line: TextSpan(
        text: advances.length == 1
            ? '${cashMoney(total)} · '
                '${supplierAdvanceDetail(advances.single, now: now)}'
            : '${cashMoney(total)} · ${advances.length} transferencias',
      ),
      open: _open,
      compact: widget.compact,
      onToggle: () => setState(() => _open = !_open),
      children: [
        for (final advance in advances)
          _AdvanceRow(
            key: ValueKey('supplier-advance-${advance.id}'),
            advance: advance,
            now: now,
            density: SupplierChatStrip.densityOf(compact: widget.compact),
            busy: _busy == advance.id,
            onUndo: () => unawaited(_undo(advance)),
          ),
      ],
    );
  }
}

class _AdvanceRow extends StatelessWidget {
  const _AdvanceRow({
    super.key,
    required this.advance,
    required this.now,
    required this.density,
    required this.busy,
    required this.onUndo,
  });

  final SupplierAdvance advance;
  final DateTime now;
  final VbDensity density;
  final bool busy;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const figures = [FontFeature.tabularFigures()];
    return Container(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                [
                  cashMoney(advance.amount),
                  if (advance.ref case final ref?) ref,
                ].join(' · '),
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurface,
                  fontFeatures: figures,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                [
                  supplierAdvanceDetail(advance, now: now),
                  if (advance.by case final by?) by,
                  if (advance.bankOn != null) 'en la cartola',
                ].join(' · '),
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.35,
                  color: scheme.onSurfaceVariant,
                  fontFeatures: figures,
                ),
              ),
            ],
          ),
        ),
        // Lo que ya mostró la cartola existió.
        if (advance.bankOn == null) ...[
          const SizedBox(width: 10),
          VbButton(
            key: ValueKey('supplier-advance-undo-${advance.id}'),
            label: 'Deshacer',
            semanticLabel: 'Deshacer la transferencia de '
                '${cashMoney(advance.amount)}',
            variant: VbButtonVariant.text,
            density: density,
            busy: busy,
            onPressed: onUndo,
          ),
        ],
      ]),
    );
  }
}
