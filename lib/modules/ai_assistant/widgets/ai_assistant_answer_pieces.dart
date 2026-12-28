import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../shared/services/right_toolbar_service.dart';
import '../../../shared/services/workspace_manager.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../accounting/models/cash_ahead.dart';
import '../../accounting/services/cash_ahead_service.dart';
import '../../accounting/services/cash_count_service.dart';
import '../../accounting/widgets/cash_ahead_bars.dart';
import '../../accounting/widgets/purchase_budget.dart';
import '../../messaging/providers/chat_provider.dart';
import '../../purchases/services/stock_needs_controller.dart';
import '../../purchases/widgets/stock_order_actions.dart';
import '../../purchases/widgets/stock_order_panel.dart';
import '../models/ai_assistant_answer_blocks.dart';
import 'agent_today_view.dart';
import 'ai_assistant_surfaces.dart';

/// Lo que se puede contestar con un toque. Sólo bajo la última respuesta: una
/// opción de hace tres preguntas ya no significa lo mismo.
class AIAssistantOptionChips extends StatelessWidget {
  const AIAssistantOptionChips({
    super.key,
    required this.labels,
    required this.onPick,
  });

  final List<String> labels;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final touch = MediaQuery.sizeOf(context).width < 900;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: <Widget>[
        for (final label in labels)
          OutlinedButton(
            key: ValueKey<String>('ai-answer-option-$label'),
            onPressed: () => onPick(label),
            style: OutlinedButton.styleFrom(
              foregroundColor: scheme.onSurface,
              backgroundColor: scheme.surface,
              side: BorderSide(color: scheme.outlineVariant),
              minimumSize: Size(0, touch ? 48 : 38),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: VisualDensity.standard,
              padding: const EdgeInsets.symmetric(
                  horizontal: AISurface.inset, vertical: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(11),
              ),
              textStyle: theme.textTheme.labelLarge?.copyWith(
                fontSize: touch ? 14.2 : 13.2,
                height: 1.25,
                letterSpacing: 0,
                fontWeight: FontWeight.w600,
              ),
            ),
            child: Text(label),
          ),
      ],
    );
  }
}

/// El mensaje para un cliente, como le va a llegar. No sale de aquí: queda
/// escrito en su chat, y ahí se corrige y se manda, con todo lo que el chat ya
/// cuida (la ventana de 24 horas, lo que el cliente acaba de decir).
class AIAssistantMessagePiece extends StatelessWidget {
  const AIAssistantMessagePiece({super.key, required this.message});

  final AIAssistantAnswerMessage message;

  void _review(BuildContext context) {
    context.read<ChatProvider>().setConversationDraft(
          message.conversationId,
          message.text,
          title: 'Mensaje para ${message.to}',
          subtitle: 'Sin enviar',
        );
    context.read<RightToolbarService>().openChat(message.conversationId);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AISurface(
      padding:
          const EdgeInsets.fromLTRB(AISurface.inset, 13, AISurface.inset, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  'Para ${message.to}',
                  style: TextStyle(
                    fontSize: 14.4,
                    height: 1.25,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.15,
                    color: scheme.onSurface,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              // No «Sin enviar»: después de mandarlo seguiría diciéndolo.
              Text(
                'Borrador',
                style: TextStyle(
                  fontSize: 12.6,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(11),
            ),
            child: SelectableText(
              message.text,
              style: TextStyle(
                fontSize: 13.8,
                height: 1.45,
                color: scheme.onSurface,
              ),
            ),
          ),
          const SizedBox(height: 12),
          VbButton(
            label: 'Revisar y enviar',
            semanticLabel: 'Revisar y enviar el mensaje para ${message.to}',
            onPressed: () => _review(context),
          ),
        ],
      ),
    );
  }
}

/// Lo que se lee en vivo: el pedido por proveedor, la lista de «Hoy» y cuánto
/// queda para comprar. Muestra lo de ahora, no lo de cuando se contestó; por eso,
/// bajo una respuesta anterior queda en un renglón que se abre.
class AIAssistantLivePieceView extends StatefulWidget {
  const AIAssistantLivePieceView({
    super.key,
    required this.piece,
    required this.latest,
  });

  final AIAssistantAnswerLivePiece piece;
  final bool latest;

  @override
  State<AIAssistantLivePieceView> createState() =>
      _AIAssistantLivePieceViewState();
}

class _AIAssistantLivePieceViewState extends State<AIAssistantLivePieceView> {
  bool _opened = false;

  @override
  Widget build(BuildContext context) {
    if (widget.latest || _opened) {
      return AISurface(
        child: switch (widget.piece.piece) {
          AIAssistantLivePiece.today => AgentTodayPeek(
              onSeeAll: () => context
                  .read<RightToolbarService>()
                  .selectAssistantTab(AssistantTab.today),
            ),
          AIAssistantLivePiece.order => const AIAssistantOrderPiece(),
          AIAssistantLivePiece.funds =>
            AIAssistantFundsPiece(amount: widget.piece.amount),
        },
      );
    }
    final scheme = Theme.of(context).colorScheme;
    final touch = MediaQuery.sizeOf(context).width < 900;
    return AISurface(
      child: InkWell(
        onTap: () => setState(() => _opened = true),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: AISurface.inset,
            vertical: touch ? 14 : 10,
          ),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  switch (widget.piece.piece) {
                    AIAssistantLivePiece.today => 'Hoy',
                    AIAssistantLivePiece.order => 'Pedido por proveedor',
                    AIAssistantLivePiece.funds => 'Disponible',
                  },
                  style: TextStyle(
                    fontSize: 13.6,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface,
                  ),
                ),
              ),
              Icon(Icons.expand_more, size: 20, color: scheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

/// Lo que falta pedir, por proveedor, con sus cantidades y sus botones: el
/// mismo pedido de «Compras».
class AIAssistantOrderPiece extends StatefulWidget {
  const AIAssistantOrderPiece({super.key, this.controller});

  /// Costura de prueba.
  final StockNeedsController? controller;

  @override
  State<AIAssistantOrderPiece> createState() => _AIAssistantOrderPieceState();
}

class _AIAssistantOrderPieceState extends State<AIAssistantOrderPiece>
    with StockOrderActions {
  static const double _inset = AISurface.inset;

  late final StockNeedsController _controller =
      widget.controller ?? StockNeedsController();

  @override
  StockNeedsController get stockNeeds => _controller;

  @override
  void initState() {
    super.initState();
    unawaited(_controller.load());
  }

  @override
  void dispose() {
    if (widget.controller == null) _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _controller,
        builder: (context, _) => _build(context),
      );

  Widget _build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (_controller.needs == null) {
      return _PieceWaiting(
        failed: _controller.error == null ? null : 'El pedido no cargó',
        onRetry: () => unawaited(_controller.load()),
      );
    }
    final orders = <StockOrder>[
      for (final order in _controller.orders)
        if (order.isNotEmpty) order,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(_inset, 13, _inset, 12),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  orders.isEmpty ? 'Nada por pedir' : 'Falta pedir',
                  style: TextStyle(
                    fontSize: 14.4,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.15,
                    color: scheme.onSurface,
                  ),
                ),
              ),
              if (orders.isNotEmpty && orders.every((o) => o.hasTotal))
                StockNet(StockOrderPanel.netOf(orders),
                    size: 14.4, isFinal: orders.every((o) => o.noTax)),
            ],
          ),
        ),
        for (final order in orders)
          StockSupplierOrder(
            key: ValueKey<String>('ai-stock-order-${order.supplierId}'),
            order: order,
            inset: _inset,
            showsExtras: false,
            onOpen: () => openStockCart(order.supplierId),
            onAdded: _controller.editLine,
            busy: _controller.cartBusy || _controller.isBusy(order.supplierId),
            onQuantity: _controller.setQuantity,
            onJob: _controller.toggleJob,
            onWrite: () => unawaited(writeStockOrder(order)),
            onOrdered: () => unawaited(markStockOrdered(order)),
          ),
        _PieceFooter(
          label: 'Ver todo en Compras',
          onPressed: () => context
              .read<RightToolbarService>()
              .openTool(ToolbarTool.purchases),
        ),
      ],
    );
  }
}

/// Cuánto queda para comprar y, si preguntaron por una compra, si alcanza: la
/// misma cuenta y las mismas barras de Contabilidad › Disponible.
class AIAssistantFundsPiece extends StatefulWidget {
  const AIAssistantFundsPiece({super.key, this.amount, this.service});

  final int? amount;

  /// Costura de prueba.
  final CashAheadService? service;

  @override
  State<AIAssistantFundsPiece> createState() => _AIAssistantFundsPieceState();
}

class _AIAssistantFundsPieceState extends State<AIAssistantFundsPiece> {
  late final CashAheadService _service = widget.service ?? CashAheadService();
  CashAhead? _ahead;
  bool _failed = false;
  int? _week;

  @override
  void initState() {
    super.initState();
    CashCountService.changes.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    CashCountService.changes.removeListener(_load);
    super.dispose();
  }

  void _load() => unawaited(_read());

  Future<void> _read() async {
    if (_failed) setState(() => _failed = false);
    try {
      final ahead = await _service.load();
      if (mounted) setState(() => _ahead = ahead);
    } catch (error) {
      debugPrint('[Ahead] piece not loaded: $error');
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ahead = _ahead;
    if (ahead == null) {
      return _PieceWaiting(
        failed: _failed ? 'Disponible no cargó' : null,
        onRetry: _load,
      );
    }
    final amount = widget.amount ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (ahead.weeks.isEmpty)
          const SizedBox(height: 4)
        else ...<Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(
                AISurface.inset, 13, AISurface.inset, 16),
            child: AheadBudgetSummary(
              ahead: ahead,
              amount: amount,
              label: 'Una compra de',
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
                AISurface.inset, 0, AISurface.inset, 14),
            child: AheadBars(
              ahead: ahead,
              spend: amount,
              selected: _week,
              touch: true,
              onPick: (index) =>
                  setState(() => _week = _week == index ? null : index),
            ),
          ),
          if (_week case final index? when index < ahead.weeks.length)
            AheadWeekDetail(ahead: ahead, index: index, spend: amount),
        ],
        _PieceFooter(
          label: 'Ver todo en Disponible',
          onPressed: () => unawaited(context
              .read<WorkspaceManager>()
              .pushActiveWorkspace<void>('/accounting/available')),
        ),
      ],
    );
  }
}

/// Mientras una pieza carga, o si no cargó.
class _PieceWaiting extends StatelessWidget {
  const _PieceWaiting({required this.failed, required this.onRetry});

  final String? failed;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final text = failed;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AISurface.inset),
      child: SizedBox(
        height: 52,
        child: Row(
          children: <Widget>[
            if (text == null)
              const SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else ...<Widget>[
              Expanded(
                child: Text(
                  text,
                  style: TextStyle(
                    fontSize: 13.5,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              TextButton(
                onPressed: onRetry,
                child: const Text('Reintentar'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Al pie de una pieza: su pantalla completa.
class _PieceFooter extends StatelessWidget {
  const _PieceFooter({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(color: VinabikeThemeRoles.of(context).hairline),
          ),
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: AISurface.inset - 8,
          vertical: 4,
        ),
        alignment: Alignment.centerLeft,
        child: TextButton(
          onPressed: onPressed,
          style: TextButton.styleFrom(
            minimumSize:
                Size(0, MediaQuery.sizeOf(context).width < 900 ? 48 : 34),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            textStyle: Theme.of(context)
                .textTheme
                .labelLarge
                ?.copyWith(fontSize: 13, fontWeight: FontWeight.w600),
          ),
          child: Text(label),
        ),
      );
}
