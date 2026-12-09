import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../shared/services/right_toolbar_service.dart';
import '../../../shared/utils/responsive_viewport.dart';
import '../../messaging/providers/chat_provider.dart';
import '../models/customer_notice_reach.dart';

/// El chat de WhatsApp del cliente, desde la fila de su trabajo: abre —o
/// encuentra— la conversación con su celular en el panel de Mensajería y la
/// deja enlazada al trabajo, el mismo camino que «Mandar por WhatsApp» del QR
/// de cuenta (`openWhatsAppConversationForHandoff`).
///
/// Reemplaza al menú «⋮» de la columna Cliente, que sólo copiaba el teléfono
/// («Llamar») o el correo: en el escritorio no se llama desde la app (dueño,
/// 2026-12-09).
class CustomerWhatsAppChatButton extends StatefulWidget {
  const CustomerWhatsAppChatButton({
    super.key,
    required this.phone,
    required this.customerName,
    this.customerId,
    this.jobId,
  });

  final String phone;
  final String customerName;
  final String? customerId;
  final String? jobId;

  /// Sólo un celular chileno abre chat: la bandeja normaliza todo número a
  /// `569…` (`_normalizeWhatsAppPhone`), así que un fijo o uno extranjero
  /// abriría un chat con un número que no es el suyo.
  static bool reaches(String? phone) => reachesByWorkshopWhatsapp(phone);

  /// Lado del objetivo: compacto en la tabla del escritorio, 48 en una
  /// pantalla táctil.
  static const double desktopSide = 28;
  static const double touchSide = kMinInteractiveDimension;

  @override
  State<CustomerWhatsAppChatButton> createState() =>
      _CustomerWhatsAppChatButtonState();
}

class _CustomerWhatsAppChatButtonState
    extends State<CustomerWhatsAppChatButton> {
  bool _opening = false;

  Future<void> _open() async {
    if (_opening) return;
    final ChatProvider chat;
    final RightToolbarService toolbar;
    try {
      chat = context.read<ChatProvider>();
      toolbar = context.read<RightToolbarService>();
    } on ProviderNotFoundException {
      // Sin bandeja ni rail (una prueba o un host embebido) no hay dónde
      // abrirlo.
      return;
    }
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _opening = true);
    try {
      final jobId = widget.jobId;
      final conversationId = await chat.openWhatsAppConversationForHandoff(
        phoneNumber: widget.phone.trim(),
        contactName: widget.customerName,
        customerId: widget.customerId,
        contextType: jobId == null ? null : 'job',
        contextId: jobId,
      );
      if (!mounted) return;
      toolbar.openConversation(
        tool: ToolbarTool.messages,
        conversationId: conversationId,
      );
    } catch (error) {
      debugPrint('⚠️ [Chat del cliente] no se abrió: $error');
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            error is StateError
                ? error.message.toString()
                : 'No se abrió el chat de WhatsApp. Revisa la conexión.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final touch = ResponsiveViewport.usesCompactShell(context);
    final side = touch
        ? CustomerWhatsAppChatButton.touchSide
        : CustomerWhatsAppChatButton.desktopSide;
    // Un solo nodo que dice de quién es el chat: en una tabla, diez «Chat de
    // WhatsApp» iguales no le sirven a un lector de pantalla.
    return Semantics(
      container: true,
      button: true,
      enabled: !_opening,
      label: 'Chat de WhatsApp de ${widget.customerName}',
      onTap: _opening ? null : _open,
      excludeSemantics: true,
      child: _button(scheme, touch: touch, side: side),
    );
  }

  Widget _button(
    ColorScheme scheme, {
    required bool touch,
    required double side,
  }) {
    return IconButton(
      tooltip: 'Chat de WhatsApp',
      onPressed: _opening ? null : _open,
      iconSize: 16,
      padding: EdgeInsets.zero,
      constraints: BoxConstraints.tightFor(width: side, height: side),
      style: ButtonStyle(
        tapTargetSize: touch
            ? MaterialTapTargetSize.padded
            : MaterialTapTargetSize.shrinkWrap,
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return scheme.onSurfaceVariant.withValues(alpha: 0.6);
          }
          if (states.contains(WidgetState.hovered) ||
              states.contains(WidgetState.focused) ||
              states.contains(WidgetState.pressed)) {
            return scheme.primary;
          }
          return scheme.onSurfaceVariant;
        }),
        overlayColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.pressed)) {
            return scheme.primary.withValues(alpha: 0.14);
          }
          if (states.contains(WidgetState.hovered) ||
              states.contains(WidgetState.focused)) {
            return scheme.primary.withValues(alpha: 0.08);
          }
          return null;
        }),
      ),
      icon: _opening
          ? SizedBox.square(
              dimension: 14,
              child: CircularProgressIndicator(
                strokeWidth: 1.6,
                color: scheme.primary,
              ),
            )
          : const Icon(Icons.chat_bubble_outline_rounded),
    );
  }
}
