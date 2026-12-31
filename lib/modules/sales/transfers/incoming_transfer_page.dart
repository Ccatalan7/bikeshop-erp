import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/services/return_navigation.dart';
import '../../../shared/utils/chilean_utils.dart';
import '../../../shared/utils/day_or_moment.dart';
import '../../../shared/utils/error_words.dart';
import '../../../shared/utils/responsive_viewport.dart';
import '../../../shared/widgets/main_layout.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_notice.dart';
import '../../accounting/widgets/cash_page_header.dart';
import 'incoming_transfer.dart';

/// «Revisar» del aviso de una transferencia: de qué venta es, y anotarla.
class IncomingTransferPage extends StatefulWidget {
  const IncomingTransferPage({
    super.key,
    required this.id,
    this.service = const IncomingTransferService(),
    this.includeWorkspaceShell = true,
  });

  final String id;
  final IncomingTransferService service;
  final bool includeWorkspaceShell;

  @override
  State<IncomingTransferPage> createState() => _IncomingTransferPageState();
}

class _IncomingTransferPageState extends State<IncomingTransferPage> {
  IncomingTransfer? _transfer;
  TransferSale? _picked;
  VbNotice? _notice;
  bool _reading = true;
  bool _saving = false;

  /// Cerrada como «No es de una venta», y ahora sí es de una.
  bool _reopened = false;

  @override
  void initState() {
    super.initState();
    unawaited(_read());
  }

  /// Otro aviso, tocado con esta página abierta. La venta elegida era de la
  /// anterior: mientras se lee la nueva no queda nada que confirmar.
  @override
  void didUpdateWidget(IncomingTransferPage old) {
    super.didUpdateWidget(old);
    if (old.id == widget.id) return;
    _transfer = null;
    _picked = null;
    _saving = _reopened = false;
    unawaited(_read());
  }

  Future<void> _read() async {
    final id = widget.id;
    setState(() {
      _reading = true;
      _notice = null;
    });
    try {
      final transfer = await widget.service.read(id);
      if (!mounted || id != widget.id) return;
      _show(transfer);
      if (transfer == null) _say('Ya no está', VbNoticeTone.neutral);
    } catch (error) {
      if (!mounted || id != widget.id) return;
      setState(() => _reading = false);
      _say('No se pudo leer: ${errorWords(error)}', VbNoticeTone.danger);
    }
  }

  void _show(IncomingTransfer? transfer) => setState(() {
        _transfer = transfer;
        _picked = transfer?.isSure ?? false ? transfer?.sale : null;
        _reading = _saving = _reopened = false;
      });

  void _say(String words, VbNoticeTone tone) =>
      setState(() => _notice = VbNotice(title: words, tone: tone));

  Future<void> _answer(
    Future<TransferAnswer> Function() ask,
    String failed,
  ) async {
    if (_saving) return;
    final id = widget.id;
    setState(() {
      _saving = true;
      _notice = null;
    });
    final TransferAnswer answer;
    try {
      answer = await ask();
    } catch (error) {
      if (!mounted || id != widget.id) return;
      setState(() => _saving = false);
      _say('$failed: ${errorWords(error)}', VbNoticeTone.danger);
      return;
    }
    // Se lee de nuevo: pudo contestarla otra persona, o cambiar su venta.
    IncomingTransfer? now;
    try {
      now = await widget.service.read(id);
    } catch (_) {
      // Queda dicho con las palabras de la base.
    }
    if (!mounted || id != widget.id) return;
    _show(answer.done ? now : now ?? _transfer);
    if (!answer.done) {
      _say(answer.words, VbNoticeTone.warning);
    } else if (now == null) {
      _say(answer.words, VbNoticeTone.success);
    }
  }

  void _confirm() {
    final sale = _picked;
    if (sale == null) return;
    final transfer = _transfer!;
    unawaited(_answer(
      () => widget.service.note(
        widget.id,
        sale,
        isSure: transfer.isSure && sale == transfer.sale,
      ),
      'No se pudo anotar',
    ));
  }

  void _notASale() => unawaited(_answer(
        () => widget.service.notASale(widget.id),
        'No se pudo guardar',
      ));

  void _close() =>
      ReturnNavigation.close(context, fallbackRoute: '/sales/invoices');

  @override
  Widget build(BuildContext context) {
    const title = 'Transferencia';
    final compact = ResponsiveViewport.usesCompactShell(context);
    final opened = GoRouter.maybeOf(context)?.canPop() ?? false;
    final transfer = _transfer;
    final body = ListView(
      padding: EdgeInsets.fromLTRB(16, compact ? 20 : 4, 16, 32),
      children: [
        if (!compact)
          CashPageHeader(title: title, onBack: opened ? _close : null),
        if (_reading && transfer == null)
          const LinearProgressIndicator(
              semanticsLabel: 'Leyendo la transferencia'),
        if (_notice case final notice?) ...[
          notice,
          const SizedBox(height: 16),
        ],
        if (transfer != null)
          IncomingTransferView(
            transfer: transfer,
            picked: _picked,
            saving: _saving,
            reopened: _reopened,
            onReopen: () => setState(() => _reopened = true),
            onPick: (sale) => setState(() => _picked = sale),
            onConfirm: _confirm,
            onNotASale: _notASale,
            onOpen: (route) => unawaited(context.push<void>(route)),
          )
        else if (!_reading)
          Align(
            alignment: Alignment.centerLeft,
            child: VbButton(label: 'Reintentar', onPressed: _read),
          ),
      ],
    );
    if (!widget.includeWorkspaceShell) return Scaffold(body: body);
    return MainLayout(
      title: title,
      onBackPressed: compact && opened ? _close : null,
      compactHeader:
          compact ? const MainLayoutCompactHeader(title: title) : null,
      body: body,
    );
  }
}

/// Quién pagó, cuánto, y de qué venta es.
class IncomingTransferView extends StatelessWidget {
  const IncomingTransferView({
    super.key,
    required this.transfer,
    required this.picked,
    required this.saving,
    required this.reopened,
    required this.onReopen,
    required this.onPick,
    required this.onConfirm,
    required this.onNotASale,
    required this.onOpen,
  });

  final IncomingTransfer transfer;
  final TransferSale? picked;
  final bool saving;
  final bool reopened;
  final VoidCallback onReopen;
  final ValueChanged<TransferSale> onPick;
  final VoidCallback onConfirm;
  final VoidCallback onNotASale;

  /// Abre la venta o el pedido.
  final ValueChanged<String> onOpen;

  static const double _besideFrom = 860;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) => box.maxWidth < _besideFrom
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _arrived(context),
                  const SizedBox(height: 24),
                  _answer(context),
                ],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 4, child: _arrived(context)),
                  const SizedBox(width: 40),
                  Expanded(flex: 7, child: _answer(context)),
                ],
              ),
      );

  Widget _arrived(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _money(transfer.amount),
          style: TextStyle(
            fontSize: 40,
            height: 1.1,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.8,
            color: scheme.onSurface,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          transfer.payer.isEmpty ? 'Sin nombre' : transfer.payer,
          style: TextStyle(
            fontSize: 18,
            height: 1.3,
            fontWeight: FontWeight.w600,
            color: scheme.onSurface,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          [
            if (transfer.bank case final bank?) bank,
            dayOrMoment(transfer.receivedAt),
          ].join(' · '),
          style: TextStyle(fontSize: 14, color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }

  Widget _answer(BuildContext context) => switch (transfer.state) {
        IncomingTransferState.noted => _answered(
            words: transfer.words ?? 'Pago anotado',
            tone: VbNoticeTone.success,
            action: switch (transfer.sale) {
              final sale? => (
                  'Ver la venta',
                  () => onOpen('/sales/invoices/${sale.id}'),
                ),
              null => null,
            },
          ),
        IncomingTransferState.left when !reopened => _answered(
            words: transfer.words ?? 'No es de una venta',
            tone: VbNoticeTone.neutral,
            action:
                transfer.sales.isEmpty ? null : ('Elegir una venta', onReopen),
          ),
        _ => _choose(context),
      };

  Widget _answered({
    required String words,
    required VbNoticeTone tone,
    required (String, VoidCallback)? action,
  }) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          VbNotice(title: words, tone: tone),
          if (action case (final label, final onPressed)?) ...[
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerLeft,
              child: VbButton(
                label: label,
                variant: VbButtonVariant.secondary,
                onPressed: onPressed,
              ),
            ),
          ],
        ],
      );

  Widget _choose(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sales = transfer.sales;
    final sale = picked;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!transfer.isSure && !reopened) ...[
          VbNotice(
            title: transfer.words ?? 'Ninguna venta por cobrar calza',
            tone: VbNoticeTone.neutral,
          ),
          const SizedBox(height: 16),
        ],
        if (transfer.webOrderId case final order?) ...[
          VbButton(
            label: 'Ver el pedido',
            prominent: true,
            expand: true,
            onPressed: () => onOpen('/website/orders?order=$order'),
          ),
          const SizedBox(height: 16),
        ],
        if (sales.isNotEmpty)
          RadioGroup<TransferSale>(
            groupValue: sale,
            onChanged: (value) {
              if (value != null && !saving) onPick(value);
            },
            child: Column(
              children: [
                for (final one in sales) ...[
                  _SaleTile(
                    sale: one,
                    amount: transfer.amount,
                    isPicked: one == sale,
                    onPick: saving ? null : () => onPick(one),
                  ),
                  const SizedBox(height: 10),
                ],
              ],
            ),
          ),
        if (sales.isNotEmpty) ...[
          const SizedBox(height: 8),
          VbButton(
            label: sale == null
                ? 'Falta elegir la venta'
                : 'Confirmar en ${sale.name}',
            variant: transfer.webOrderId == null
                ? VbButtonVariant.primary
                : VbButtonVariant.secondary,
            prominent: true,
            expand: true,
            busy: saving,
            onPressed: sale == null ? null : onConfirm,
          ),
        ],
        const SizedBox(height: 12),
        Center(
          child: TextButton(
            onPressed: saving ? null : onNotASale,
            style: TextButton.styleFrom(
              foregroundColor: scheme.onSurfaceVariant,
              minimumSize: const Size(48, 48),
            ),
            child: const Text('No es de una venta'),
          ),
        ),
      ],
    );
  }
}

class _SaleTile extends StatelessWidget {
  const _SaleTile({
    required this.sale,
    required this.amount,
    required this.isPicked,
    required this.onPick,
  });

  final TransferSale sale;
  final int amount;
  final bool isPicked;
  final VoidCallback? onPick;

  /// Más de lo que se debe no se anota ahí.
  bool get _isTooMuch => amount > sale.owed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final left = sale.owed - amount;
    return Material(
      color: isPicked ? scheme.primary.withValues(alpha: 0.07) : scheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: isPicked ? scheme.primary : scheme.outlineVariant,
          width: isPicked ? 1.5 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: _isTooMuch ? null : onPick,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 10, 16, 10),
          child: Row(
            children: [
              Radio<TransferSale>(value: sale, enabled: !_isTooMuch),
              const SizedBox(width: 4),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      sale.customer.isEmpty ? sale.name : sale.customer,
                      style: TextStyle(
                        fontSize: 16,
                        height: 1.3,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface,
                      ),
                    ),
                    Text(
                      [
                        sale.name,
                        if (sale.createdAt case final at?)
                          dayOrMoment(at).split(' ').first,
                        if (sale.isDraft) 'en borrador',
                      ].join(' · '),
                      style: TextStyle(
                          fontSize: 14, color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    _money(sale.owed),
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurface,
                    ),
                  ),
                  Text(
                    switch (left) {
                      0 => 'queda pagada',
                      < 0 => 'debe menos',
                      _ => 'quedaría ${_money(left)}',
                    },
                    style:
                        TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String _money(int amount) => ChileanUtils.formatCurrency(amount.toDouble());
