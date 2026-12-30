import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/chilean_utils.dart';
import '../../../shared/utils/shop_time.dart';
import '../models/online_order_transfer.dart';
import '../models/website_models.dart';
import '../services/website_service.dart';
import 'online_order_sheet.dart';

/// Conserva la ficha y el pago manual en sombra. Al activar, el pie ofrece
/// el paso que falta y el cuerpo muestra el resultado de la misma operación.
class OnlineOrderTransferFlow extends StatefulWidget {
  const OnlineOrderTransferFlow({
    super.key,
    required this.order,
    required this.service,
    required this.builder,
    required this.manual,
    this.onOpenMail,
  });

  final OnlineOrder order;
  final WebsiteService service;
  final Widget Function(Widget? panel, OnlineOrderSheetAction? action) builder;
  final OnlineOrderSheetAction? manual;
  final ValueChanged<String>? onOpenMail;

  @override
  State<OnlineOrderTransferFlow> createState() =>
      _OnlineOrderTransferFlowState();
}

class _OnlineOrderTransferFlowState extends State<OnlineOrderTransferFlow> {
  OnlineOrderTransfer? _state;
  bool _busy = false;
  String? _error;
  int _ticket = 0;

  @override
  void initState() {
    super.initState();
    _request();
  }

  @override
  void didUpdateWidget(covariant OnlineOrderTransferFlow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.order.id != widget.order.id ||
        oldWidget.order.tenantId != widget.order.tenantId ||
        oldWidget.service != widget.service) {
      _state = null;
      _error = null;
      _busy = false;
      _request();
    } else if (oldWidget.order.updatedAt != widget.order.updatedAt && !_busy) {
      _request();
    }
  }

  // Sin [write] sólo lee. La RPC de escritura vuelve a calcular el stock bajo
  // bloqueo. El dato mostrado nunca autoriza el envío.
  Future<void> _request(
      [Future<OnlineOrderTransfer?> Function()? write]) async {
    if (_busy) return;
    final ticket = ++_ticket;
    setState(() => _busy = true);
    try {
      final result = await (write == null
          ? widget.service.getOrderTransfer(widget.order)
          : write());
      if (!mounted || ticket != _ticket) return;
      _state = result;
      _error = switch (result?.error) {
        'email_unavailable' =>
          'El correo no salió. Hay que revisar la dirección del cliente y la configuración del correo.',
        'stock_moved' => 'El stock cambió. Hay que contar de nuevo.',
        'held_elsewhere' =>
          'Hay unidades apartadas para otro pedido o trabajo.',
        null => null,
        _ => 'No se pudo completar. Hay que revisar el pedido.',
      };
    } catch (_) {
      if (!mounted || ticket != _ticket) return;
      _error = write == null
          ? 'No se pudo consultar el stock del pedido.'
          : 'No se sabe si quedó hecho. Hay que mirar el estado antes de repetirlo.';
    } finally {
      if (mounted && ticket == _ticket) setState(() => _busy = false);
    }
  }

  /// Lo que hay en el estante, escrito por quien lo está mirando. Corrige la
  /// ficha con su ajuste y vuelve a consultar el pedido. Si es lo único que
  /// lleva, contarlo es haberlo visto: se confirma ahí mismo. En dos pasos, el
  /// segundo quedó sin hacer y el cliente esperando (2026-12-23).
  Future<void> _count(String name, String productId, int seen) async {
    final alone = _state?.confirmedAt == null &&
        _state?.shelf.length == 1 &&
        widget.order.items.length == 1;
    final answer = await showDialog<({int count, bool confirm})>(
      context: context,
      builder: (_) => _ShelfCountDialog(
        name: name,
        seen: seen,
        confirmFrom: alone ? widget.order.items.single.quantity : null,
        email: widget.order.customerEmail,
      ),
    );
    if (answer == null || !mounted) return;
    await _request(() => widget.service.countOrderProduct(widget.order,
        productId: productId, seen: seen, count: answer.count));
    final counted = _state;
    if (!answer.confirm ||
        !mounted ||
        _error != null ||
        counted == null ||
        !counted.active ||
        counted.confirmedAt != null ||
        counted.missing.isNotEmpty) {
      return;
    }
    await _confirm(notifyShortage: false);
  }

  Future<void> _confirm({required bool notifyShortage}) =>
      _request(() => widget.service
          .confirmOrderStock(widget.order, notifyShortage: notifyShortage));

  /// Un producto del pedido y «Contar», que lo corrige con lo que hay.
  Widget _shelfRow(String text, TextStyle? style,
          {required String name, String? productId, int? stock}) =>
      Row(
        children: [
          Expanded(child: Text(text, style: style)),
          if ((productId, stock) case (final String id, final int seen))
            TextButton(
              style: TextButton.styleFrom(minimumSize: const Size(88, 48)),
              onPressed: _busy ? null : () => _count(name, id, seen),
              child: const Text('Contar'),
            ),
        ],
      );

  String _date(DateTime instant) => DateFormat('d MMM, HH:mm', 'es')
      .format(shopTime(instant))
      .replaceAll('.', '');

  String _day(DateTime day) =>
      DateFormat('d MMM', 'es').format(day).replaceAll('.', '');

  @override
  Widget build(BuildContext context) {
    final state = _state;
    final fallback = widget.manual;
    if (state == null || !state.active) {
      return widget.builder(
        _error == null ? null : _failure(context),
        fallback,
      );
    }

    final manual = fallback == null || widget.order.salesInvoiceId == null
        ? null
        : OnlineOrderSheetAction(
            label: 'Confirmar transferencia',
            icon: fallback.icon,
            onPressed: fallback.onPressed,
          );
    final confirmed = state.confirmedAt;
    final missing = state.missing.isNotEmpty;
    final theme = Theme.of(context);
    final warning = VinabikeThemeRoles.of(context).warning;
    final attention = missing || state.review || state.phoneToConfirm;
    final color = attention ? warning.onContainer : theme.colorScheme.onSurface;
    final panel = Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color:
            attention ? warning.container : theme.colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            confirmed != null
                ? [
                    'Stock confirmado',
                    _date(confirmed),
                    if (state.automatic) 'automático',
                  ].join(' · ')
                : missing
                    ? 'Falta stock'
                    : 'Stock por confirmar',
            style: theme.textTheme.titleSmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          if (state.phoneToConfirm)
            Text('Celular por confirmar',
                style: theme.textTheme.bodyMedium?.copyWith(color: color)),
          for (final item in state.missing)
            _shelfRow(
              '${item.quantity == 1 ? 'Falta' : 'Faltan'} ${item.quantity} u. · ${item.name}',
              theme.textTheme.bodyMedium?.copyWith(color: color),
              name: item.name,
              productId: item.productId,
              stock: item.stock,
            ),
          for (final item in state.shelf)
            if (!state.missing.any((gone) => gone.productId == item.productId))
              _shelfRow(
                'ERP: ${item.stock} u. · ${item.name}',
                theme.textTheme.bodyMedium?.copyWith(color: color),
                name: item.name,
                productId: item.productId,
                stock: item.stock,
              ),
          if (state.notifiedAt case final notified? when missing)
            Text('Aviso de faltante en cola desde ${_date(notified)}',
                style: theme.textTheme.bodyMedium?.copyWith(color: color)),
          if (state.review) ...[
            const SizedBox(height: 6),
            Text(
              'Comprobante por revisar',
              style: theme.textTheme.bodyMedium?.copyWith(color: color),
            ),
            if (state.reviewMailId != null && widget.onOpenMail != null)
              TextButton.icon(
                onPressed: () => widget.onOpenMail!(state.reviewMailId!),
                icon: const Icon(Icons.mail_outline_rounded),
                label: const Text('Ver comprobante en Correo'),
              ),
          ],
          if (state.bankThrough case final through?)
            Text(
              switch (state.bankCredit) {
                final credit? =>
                  'Abono de ${ChileanUtils.formatCurrency(widget.order.total)} en la cartola · ${_day(credit)}',
                null =>
                  'Sin abono de ${ChileanUtils.formatCurrency(widget.order.total)} en la cartola · al ${_day(through)}',
              },
              style: theme.textTheme.bodyMedium?.copyWith(color: color),
            ),
          if (_error != null) _failure(context),
          if (confirmed == null) ...[
            if (!missing)
              Text(
                'Al confirmar, datos de transferencia a ${widget.order.customerEmail}',
                style: theme.textTheme.bodyMedium?.copyWith(color: color),
              ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                if (missing && state.notifiedAt == null)
                  OutlinedButton.icon(
                    onPressed:
                        _busy ? null : () => _confirm(notifyShortage: true),
                    icon: const Icon(Icons.mail_outline_rounded),
                    label: const Text('Avisar al cliente'),
                  ),
                if (manual != null)
                  TextButton(
                    onPressed: _busy ? null : manual.onPressed,
                    child: Text(manual.label),
                  ),
              ],
            ),
          ] else ...[
            if (state.reservedUntil case final until?)
              Text('Apartado hasta el ${_date(until)}',
                  style: theme.textTheme.bodyMedium?.copyWith(color: color)),
            Text('Datos de transferencia a ${widget.order.customerEmail}',
                style: theme.textTheme.bodyMedium?.copyWith(color: color)),
            if (state.remindedAt case final reminded?)
              Text('Recordatorio · ${_date(reminded)}',
                  style: theme.textTheme.bodyMedium?.copyWith(color: color)),
          ],
        ],
      ),
    );
    return widget.builder(
      panel,
      confirmed == null
          ? OnlineOrderSheetAction(
              label: 'Confirmar pedido',
              icon: Icons.inventory_2_outlined,
              onPressed: () => _confirm(notifyShortage: false),
            )
          : manual,
    );
  }

  Widget _failure(BuildContext context) => Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        children: [
          Text(_error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error)),
          TextButton(
            onPressed: _busy ? null : () => _request(),
            child: const Text('Consultar estado'),
          ),
        ],
      );
}

class _ShelfCountDialog extends StatefulWidget {
  const _ShelfCountDialog({
    required this.name,
    required this.seen,
    required this.confirmFrom,
    required this.email,
  });

  final String name;
  final int seen;

  /// Desde cuántas unidades alcanza para confirmar el pedido. Nulo si lleva
  /// otra cosa que mirar, o si ya está confirmado.
  final num? confirmFrom;
  final String email;

  @override
  State<_ShelfCountDialog> createState() => _ShelfCountDialogState();
}

class _ShelfCountDialogState extends State<_ShelfCountDialog> {
  final _controller = TextEditingController();

  int? get _count {
    final value = int.tryParse(_controller.text.trim());
    return value == null || value < 0 ? null : value;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// Lo contado alcanza y no queda nada más que mirar.
  bool get _confirms => switch ((widget.confirmFrom, _count)) {
        (final num from, final int count) => count >= from,
        _ => false,
      };

  void _save({required bool confirm}) {
    if (_count case final count?) {
      Navigator.pop(context, (count: count, confirm: confirm));
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        scrollable: true,
        title: Text(widget.name),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _controller,
              autofocus: true,
              keyboardType: TextInputType.number,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _save(confirm: _confirms),
              decoration: InputDecoration(
                labelText: 'En el estante',
                suffixText: 'u.',
                helperText: 'ERP: ${widget.seen} u.',
                border: const OutlineInputBorder(),
              ),
            ),
            if (_confirms) ...[
              const SizedBox(height: 12),
              Text('Al confirmar, datos de transferencia a ${widget.email}'),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Volver'),
          ),
          if (_confirms)
            TextButton(
              onPressed: () => _save(confirm: false),
              child: const Text('Sólo guardar'),
            ),
          FilledButton(
            onPressed: _count == null ? null : () => _save(confirm: _confirms),
            child: Text(_confirms ? 'Guardar y confirmar' : 'Guardar'),
          ),
        ],
      );
}
