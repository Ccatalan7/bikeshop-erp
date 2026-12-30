import 'dart:async';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;

import '../../../shared/services/ocr_file_handoff_service.dart';
import '../../../shared/services/right_toolbar_service.dart';
import '../../../shared/services/workspace_manager.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../accounting/transfer_receipts/models/transfer_receipt.dart';
import '../../accounting/transfer_receipts/services/receipt_image_source.dart';
import '../../accounting/transfer_receipts/services/transfer_receipt_controller.dart';
import '../../accounting/transfer_receipts/services/transfer_receipt_service.dart';
import '../../accounting/transfer_receipts/widgets/transfer_receipt_view.dart';
import '../../messaging/providers/chat_provider.dart';
import '../../messaging/widgets/transfer_receipt_chat.dart';
import '../services/agent_today_controller.dart';
import 'ai_assistant_attachments.dart' show AIDashedBorder;

/// «Esperan la cartola», que además recibe el comprobante: se sube con su botón
/// o se le suelta encima, también con la línea cerrada. Queda leído en su ficha,
/// encima de la lista.
class AgentTodayProofDrop extends StatefulWidget {
  const AgentTodayProofDrop({
    super.key,
    required this.open,
    required this.touch,
    required this.rows,
    this.pick = pickReceiptImage,
  });

  /// La línea está abierta: el botón va a la vista.
  final bool open;
  final bool touch;
  final List<Widget> rows;
  final Future<ReceiptImage?> Function() pick;

  @override
  State<AgentTodayProofDrop> createState() => _AgentTodayProofDropState();
}

class _AgentTodayProofDropState extends State<AgentTodayProofDrop> {
  bool _isOn = false;
  bool _dragging = false;

  @override
  void initState() {
    super.initState();
    unawaited(TransferReceiptService.shared.isOn().then((isOn) {
      if (mounted && isOn) setState(() => _isOn = true);
    }));
  }

  Future<void> _pick() async => _read(await widget.pick());

  Future<void> _drop(DropDoneDetails details) async {
    setState(() => _dragging = false);
    final image = await droppedReceiptImage(details.files);
    if (!mounted) return;
    if (image == null || details.files.length > 1) {
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text(image == null
              ? 'Sólo una foto o un PDF'
              : 'De a uno: se abrió ${image.name}'),
        ));
    }
    _read(image);
  }

  void _read(ReceiptImage? image) {
    if (image == null || !mounted) return;
    context.read<AgentTodayController>().readProof(image);
    context.read<RightToolbarService>().selectAssistantTab(AssistantTab.proof);
  }

  @override
  Widget build(BuildContext context) {
    final rows = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ...widget.rows,
        if (_isOn && (widget.open || _dragging))
          _DropZone(
            dragging: _dragging,
            onPressed: () => unawaited(_pick()),
          ),
      ],
    );
    if (!_isOn || widget.touch) return rows;
    return DropTarget(
      // Con la ficha encima, la lista sigue montada debajo.
      enable: TickerMode.of(context),
      onDragEntered: (_) => setState(() => _dragging = true),
      onDragExited: (_) => setState(() => _dragging = false),
      onDragDone: (details) => unawaited(_drop(details)),
      child: rows,
    );
  }
}

class _DropZone extends StatelessWidget {
  const _DropZone({required this.dragging, required this.onPressed});

  final bool dragging;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final info = VinabikeThemeRoles.of(context).info;
    final color = dragging ? info.onContainer : scheme.onSurface;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
      child: Semantics(
        container: true,
        button: true,
        child: CustomPaint(
          foregroundPainter: AIDashedBorder(
            color: dragging ? info.accent : scheme.outline,
            radius: 12,
            width: 1.5,
          ),
          child: Material(
            color: dragging ? info.container : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: const ValueKey('agent-today-proof'),
              onTap: onPressed,
              child: Container(
                constraints: const BoxConstraints(minHeight: 52),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.file_upload_outlined, size: 20, color: color),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Text(
                        dragging
                            ? 'Suelta el comprobante'
                            : 'Subir un comprobante',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: color,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// El comprobante dentro del Asistente IA: la ficha encima de «Hoy», o la
/// respuesta a una imagen en la conversación ([compact]).
class AgentTodayProof extends StatelessWidget {
  const AgentTodayProof({
    super.key,
    required this.proof,
    this.compact = false,
    this.onClose,
  });

  final TransferReceiptController proof;
  final bool compact;
  final VoidCallback? onClose;

  void _openPayroll(BuildContext context) => unawaited(context
      .read<WorkspaceManager>()
      .pushActiveWorkspace<void>('/hr/payroll'));

  /// La forma de Gastos, con la imagen.
  void _openExpense(BuildContext context) {
    final image = proof.image;
    if (image == null) return;
    final dot = image.name.lastIndexOf('.');
    context.read<OcrFileHandoffService>().queue(
          target: OcrFileHandoffTarget.quickExpense,
          fileName: image.name,
          mimeType: image.mimeType,
          bytes: image.bytes,
          extension: dot < 0 ? '' : image.name.substring(dot + 1).toLowerCase(),
          sourceLabel: 'Comprobante',
        );
    onClose?.call();
    context.read<RightToolbarService>().openTool(ToolbarTool.expenses);
  }

  Future<void> _send(BuildContext context, NotedReceipt receipt) async {
    final image = proof.image;
    if (image == null) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final isOpen = await openTransferReceiptChat(
      chat: context.read<ChatProvider>(),
      toolbar: context.read<RightToolbarService>(),
      receipt: receipt,
      image: image,
    );
    if (!isOpen) {
      messenger?.showSnackBar(
        const SnackBar(content: Text('No se pudo abrir ese chat')),
      );
    }
  }

  @override
  Widget build(BuildContext context) => TransferReceiptView(
        controller: proof,
        compact: compact,
        viewerId: Supabase.instance.client.auth.currentUser?.id,
        onClose: onClose ?? () {},
        onOpenPayroll: () => _openPayroll(context),
        onExpenseForm: () => _openExpense(context),
        onSend: (receipt) => unawaited(_send(context, receipt)),
        menu: [
          (
            label: 'Registrar un gasto',
            icon: Icons.receipt_long_outlined,
            onSelected: () => _openExpense(context),
          ),
        ],
      );
}
