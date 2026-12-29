import 'dart:async';

import 'package:flutter/material.dart';

import '../../../shared/widgets/vb_button.dart';
import '../../accounting/models/cash_count_copy.dart' show cashMoney;
import '../../purchases/models/supplier_quote.dart';
import '../../purchases/models/supplier_quote_copy.dart';
import '../../purchases/services/supplier_dues_service.dart';
import '../../purchases/widgets/stock_controls.dart' show stockUrgentInk;
import 'supplier_chat_strip.dart';

/// Lo que cotizó el proveedor, arriba de su chat y al lado de lo que se le
/// pidió: qué falta, qué viene en menor cantidad y qué subió. Sin una cotización
/// por mirar no ocupa lugar.
class SupplierQuoteStrip extends StatefulWidget {
  const SupplierQuoteStrip({
    super.key,
    required this.supplierId,
    required this.onAsk,
    this.compact = false,
    this.service,
    this.now,
  });

  final String supplierId;

  /// Deja escrita la pregunta por lo que falta: la manda una persona.
  final ValueChanged<SupplierQuote> onAsk;
  final bool compact;

  @visibleForTesting
  final SupplierDuesService? service;
  @visibleForTesting
  final DateTime? now;

  @override
  State<SupplierQuoteStrip> createState() => _SupplierQuoteStripState();
}

class _SupplierQuoteStripState extends State<SupplierQuoteStrip> {
  String? _open;

  SupplierDuesService get _service =>
      widget.service ?? SupplierDuesService.shared;

  @override
  void initState() {
    super.initState();
    _service.follow();
  }

  @override
  void didUpdateWidget(SupplierQuoteStrip old) {
    super.didUpdateWidget(old);
    if (old.supplierId != widget.supplierId) _service.follow();
  }

  Future<void> _drop(SupplierQuote quote) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final saved = await _service.dropQuote(quote);
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        persist: false,
        content: Text(saved ? 'Cotización descartada' : 'No se guardó'),
        action: saved
            ? SnackBarAction(
                label: 'Deshacer',
                onPressed: () =>
                    unawaited(_service.dropQuote(quote, back: true)),
              )
            : null,
      ));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _service,
        builder: (context, _) {
          final quote = _service.quoteOf(widget.supplierId);
          if (quote == null) return const SizedBox.shrink();
          return _strip(context, quote);
        },
      );

  Widget _strip(BuildContext context, SupplierQuote quote) {
    final state = supplierQuoteState(quote);
    final open = _open == quote.id;
    return SupplierChatStrip(
      name: 'supplier-quote',
      label: 'Lo que cotizó el proveedor',
      heading: supplierQuoteHeading(
        quote,
        now: widget.now ?? DateTime.now().toUtc(),
      ),
      line: TextSpan(children: [
        TextSpan(text: cashMoney(quote.total)),
        if (state != null)
          TextSpan(
            text: ' · $state',
            style:
                quote.hasGap ? TextStyle(color: stockUrgentInk(context)) : null,
          ),
      ]),
      open: open,
      compact: widget.compact,
      onToggle: () => setState(() => _open = open ? null : quote.id),
      action: quote.hasGap ? 'Preguntar' : null,
      actionName: 'ask',
      onAction: () => widget.onAsk(quote),
      children: [
        for (final (title, lines) in [
          ('No aparece', quote.missing),
          ('Menor cantidad', quote.less),
          ('No estaba en el pedido', quote.extra),
          ('Subió · precio neto', quote.raised),
        ])
          if (lines.isNotEmpty) _QuoteLines(title: title, lines: lines),
        Align(
          alignment: AlignmentDirectional.centerStart,
          // El texto parte donde parten las líneas de arriba.
          child: Transform.translate(
            offset: Offset(widget.compact ? -14 : -16, 0),
            child: VbButton(
              key: const ValueKey('supplier-quote-drop'),
              label: 'No corresponde',
              semanticLabel: 'Esta cotización no corresponde',
              variant: VbButtonVariant.text,
              density: SupplierChatStrip.densityOf(compact: widget.compact),
              busy: _service.isBusy(quote.id),
              onPressed: () => unawaited(_drop(quote)),
            ),
          ),
        ),
      ],
    );
  }
}

class _QuoteLines extends StatelessWidget {
  const _QuoteLines({required this.title, required this.lines});

  final String title;
  final List<SupplierQuoteLine> lines;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: scheme.onSurfaceVariant,
            ),
          ),
          for (final line in lines)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Expanded(
                    child: Text(
                      line.name,
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.3,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  if (supplierQuoteLineBefore(line) case final before?) ...[
                    Text(
                      before,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: scheme.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Text(
                    supplierQuoteLineValue(line),
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
