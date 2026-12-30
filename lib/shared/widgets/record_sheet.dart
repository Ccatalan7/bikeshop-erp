import 'package:flutter/material.dart';

import '../../modules/bikeshop/models/job_next_step.dart' show jobStepMoney;
import '../../modules/sales/models/sales_invoice_reading.dart' show invoiceDay;
import '../services/document_accounting_context_service.dart';
import '../themes/vinabike_theme_roles.dart';

// Las piezas de un documento que se mira (2026-12-29): la factura de venta y la de
// compra son el mismo papel visto de cada lado, y se leen igual.

/// El margen de lo que no se toca. Una fila que se toca llega a los bordes y su
/// texto queda en la misma línea.
Widget recordInset(double inset, Widget child) =>
    Padding(padding: EdgeInsets.symmetric(horizontal: inset), child: child);

/// Los datos uno bajo otro, cada uno con su línea.
class RecordFacts extends StatelessWidget {
  const RecordFacts({super.key, required this.inset, required this.children});

  final double inset;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final hair = VinabikeThemeRoles.of(context).hairline;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final child in children) ...[
        Divider(height: 1, color: hair, indent: inset, endIndent: inset),
        child,
      ],
    ]);
  }
}

/// Un dato: qué es, cuál es y, si se toca, a dónde lleva.
class RecordFactRow extends StatelessWidget {
  const RecordFactRow({
    super.key,
    required this.inset,
    required this.label,
    required this.value,
    this.amount,
    this.action,
    this.quiet = false,
    this.onTap,
  });

  final double inset;
  final String label;
  final String value;
  final String? amount;
  final String? action;
  final bool quiet;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: inset, vertical: 8),
          child: Row(children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 76),
              child: Text(label,
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: scheme.onSurfaceVariant)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(value,
                  style: theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: quiet ? null : FontWeight.w600,
                      color: quiet ? scheme.onSurfaceVariant : null)),
            ),
            if (amount != null) ...[
              const SizedBox(width: 12),
              Text(amount!,
                  style: theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()])),
            ],
            if (action != null)
              Text(action!,
                  style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.primary, fontWeight: FontWeight.w600))
            else if (onTap != null) ...[
              const SizedBox(width: 6),
              Icon(Icons.chevron_right,
                  size: 20, color: scheme.onSurfaceVariant),
            ],
          ]),
        ),
      ),
    );
  }
}

/// «Contabilidad · 2 asientos»: cerrada, y dice qué trae.
class RecordAccounting extends StatefulWidget {
  const RecordAccounting({
    super.key,
    required this.posted,
    required this.entries,
    required this.now,
    required this.inset,
  });

  /// Tendría que tener asientos: sin ninguno, lo dice.
  final bool posted;
  final List<DocumentJournalEntryRecord> entries;
  final DateTime now;
  final double inset;

  @override
  State<RecordAccounting> createState() => _RecordAccountingState();
}

class _RecordAccountingState extends State<RecordAccounting> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final entries = widget.entries;
    if (entries.isEmpty && !widget.posted) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final quiet =
        theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant);
    final label = switch (entries.length) {
      0 => 'Contabilidad · sin asientos',
      1 => 'Contabilidad · 1 asiento',
      final n => 'Contabilidad · $n asientos',
    };
    return Padding(
      padding: EdgeInsets.fromLTRB(widget.inset, 16, widget.inset, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: entries.isNotEmpty,
            expanded: _open,
            child: InkWell(
              key: const ValueKey('invoice-accounting'),
              borderRadius: BorderRadius.circular(8),
              onTap:
                  entries.isEmpty ? null : () => setState(() => _open = !_open),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Row(children: [
                  Expanded(child: Text(label, style: quiet)),
                  if (entries.isNotEmpty)
                    Icon(
                        _open
                            ? Icons.keyboard_arrow_up
                            : Icons.keyboard_arrow_down,
                        color: scheme.onSurfaceVariant),
                ]),
              ),
            ),
          ),
          if (_open)
            for (final entry in entries) _Entry(entry: entry, now: widget.now),
        ],
      ),
    );
  }
}

class _Entry extends StatelessWidget {
  const _Entry({required this.entry, required this.now});

  final DocumentJournalEntryRecord entry;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final hair = VinabikeThemeRoles.of(context).hairline;
    final quiet =
        theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant);
    final figure = theme.textTheme.bodyMedium
        ?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
    Widget amount(double value) => SizedBox(
          width: 96,
          child: Text(value.abs() < .5 ? '' : jobStepMoney(value),
              textAlign: TextAlign.end, style: figure),
        );
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Expanded(
              child: Text(
                [entry.entryNumber, invoiceDay(entry.date, now: now)]
                    .where((text) => text.isNotEmpty)
                    .join(' · '),
                style: theme.textTheme.bodyMedium
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            SizedBox(
                width: 96,
                child: Text('Debe', textAlign: TextAlign.end, style: quiet)),
            SizedBox(
                width: 96,
                child: Text('Haber', textAlign: TextAlign.end, style: quiet)),
          ]),
          const SizedBox(height: 4),
          for (final line in entry.lines) ...[
            Divider(height: 1, color: hair),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child:
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: Text(
                    [line.accountCode, line.accountName]
                        .where((text) => text.isNotEmpty)
                        .join(' · '),
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
                amount(line.debitAmount),
                amount(line.creditAmount),
              ]),
            ),
          ],
        ],
      ),
    );
  }
}
