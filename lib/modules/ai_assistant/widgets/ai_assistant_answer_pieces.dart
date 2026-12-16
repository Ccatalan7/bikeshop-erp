import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../shared/services/right_toolbar_service.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../messaging/providers/chat_provider.dart';
import '../../purchases/services/stock_needs_controller.dart';
import '../../purchases/widgets/stock_order_actions.dart';
import '../../purchases/widgets/stock_order_panel.dart';
import '../models/ai_assistant_answer_blocks.dart';
import 'agent_today_view.dart';

/// El recuadro de una pieza dentro de la respuesta: un borde y nada más.
class AIAssistantPieceBox extends StatelessWidget {
  const AIAssistantPieceBox({
    super.key,
    required this.child,
    this.padding = EdgeInsets.zero,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: Padding(padding: padding, child: child),
    );
  }
}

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
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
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
    return AIAssistantPieceBox(
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 14),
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

/// Lo que se lee en vivo: el pedido por proveedor y la lista de «Hoy». Muestra
/// lo de ahora, no lo de cuando se contestó; por eso, bajo una respuesta
/// anterior queda en un renglón que se abre.
class AIAssistantLivePieceView extends StatefulWidget {
  const AIAssistantLivePieceView({
    super.key,
    required this.piece,
    required this.latest,
  });

  final AIAssistantLivePiece piece;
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
      return AIAssistantPieceBox(
        child: switch (widget.piece) {
          AIAssistantLivePiece.today => AgentTodayPeek(
              onSeeAll: () => context
                  .read<RightToolbarService>()
                  .selectAssistantTab(AssistantTab.today),
            ),
          AIAssistantLivePiece.order => const AIAssistantOrderPiece(),
        },
      );
    }
    final scheme = Theme.of(context).colorScheme;
    final touch = MediaQuery.sizeOf(context).width < 900;
    return AIAssistantPieceBox(
      child: InkWell(
        onTap: () => setState(() => _opened = true),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: 14,
            vertical: touch ? 14 : 10,
          ),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  switch (widget.piece) {
                    AIAssistantLivePiece.today => 'Hoy',
                    AIAssistantLivePiece.order => 'Pedido por proveedor',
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
  static const double _inset = 14;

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
    final quiet = TextStyle(fontSize: 13.5, color: scheme.onSurfaceVariant);
    if (_controller.needs == null) {
      final failed = _controller.error != null;
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: _inset),
        child: SizedBox(
          height: 52,
          child: Row(
            children: <Widget>[
              if (failed)
                Expanded(child: Text('El pedido no cargó', style: quiet))
              else
                const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              if (failed)
                TextButton(
                  onPressed: () => unawaited(_controller.load()),
                  child: const Text('Reintentar'),
                ),
            ],
          ),
        ),
      );
    }
    final orders = <StockOrder>[
      for (final order in _controller.orders)
        if (order.lines.isNotEmpty) order,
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
              if (orders.isNotEmpty)
                StockNet(StockOrderPanel.netOf(orders), size: 14.4),
            ],
          ),
        ),
        for (final order in orders)
          StockSupplierOrder(
            key: ValueKey<String>('ai-stock-order-${order.supplierId}'),
            order: order,
            inset: _inset,
            showsExtras: false,
            busy: _controller.isBusy(order.supplierId),
            onQuantity: _controller.setQuantity,
            onWrite: () => unawaited(writeStockOrder(order)),
            onOrdered: () => unawaited(markStockOrdered(order)),
          ),
        Container(
          decoration: BoxDecoration(
            border: Border(
              top: BorderSide(color: VinabikeThemeRoles.of(context).hairline),
            ),
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: _inset - 8,
            vertical: 4,
          ),
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => context
                .read<RightToolbarService>()
                .openTool(ToolbarTool.purchases),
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
            child: const Text('Ver todo en Compras'),
          ),
        ),
      ],
    );
  }
}
