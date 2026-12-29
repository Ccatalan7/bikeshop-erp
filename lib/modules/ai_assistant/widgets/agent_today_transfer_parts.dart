import 'package:flutter/material.dart';

import '../../../shared/utils/clp_amount_input_formatter.dart';
import '../../accounting/models/cash_count_copy.dart' show cashMoney;
import '../../messaging/models/message.dart';
import '../../messaging/services/chat_media_cache.dart';
import '../../messaging/services/messaging_attachment_service.dart';
import '../../messaging/widgets/chat_attachment_viewer.dart';
import '../../messaging/widgets/chat_media_thumbnail.dart';
import '../../purchases/models/supplier_transfer.dart';
import 'agent_today_sheet_parts.dart';
import 'ai_assistant_surfaces.dart';
import 'ai_row_button.dart';

// Lo que sólo usa la ficha de «Transferir a un proveedor».

/// «Copiar», escrito junto a lo que se lleva al banco: es a lo que se vino.
class TransferCopyLink extends StatelessWidget {
  const TransferCopyLink({
    super.key,
    required this.what,
    required this.isDone,
    required this.onPressed,
  });

  /// `el monto`, `los datos de su cuenta`.
  final String what;
  final bool isDone;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final touch = MediaQuery.sizeOf(context).width < 900;
    return Semantics(
      container: true,
      button: true,
      label: isDone ? 'Copiado' : 'Copiar $what',
      onTap: onPressed,
      excludeSemantics: true,
      child: TextButton.icon(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          minimumSize: Size(0, touch ? 48 : 34),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.standard,
          padding: const EdgeInsets.symmetric(horizontal: AILink.padding),
          textStyle: aiButtonText(context, 14.5, FontWeight.w700),
        ),
        icon: Icon(isDone ? Icons.check : Icons.copy_rounded, size: 17),
        label: Text(isDone ? 'Copiado' : 'Copiar'),
      ),
    );
  }
}

/// Lo que no calza, uno por renglón: qué es, y a la derecha cuánto falta o
/// cuánto subió.
class TransferLines extends StatelessWidget {
  const TransferLines({super.key, required this.lines});

  final List<({String name, String note})> lines;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = TextStyle(
      fontSize: 13.5,
      height: 1.35,
      color: scheme.onSurface,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          AISurface.inset, 0, AISurface.inset + AgentTodaySheetMark.width, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final line in lines)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: Text(line.name, style: style)),
                  const SizedBox(width: 12),
                  Text(
                    line.note,
                    style: style.copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Lo que trae el pedido, con su foto y su precio neto.
class TransferProducts extends StatelessWidget {
  const TransferProducts({super.key, required this.lines});

  final List<SupplierTransferLine> lines;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Column(children: [
          for (final line in lines)
            AgentTodaySheetRow(
              leading: _Photo(url: line.image),
              title: line.name,
              detail: line.unit == null
                  ? '${line.quantity}'
                  : '${line.quantity} × ${cashMoney(line.unit!)} neto',
              value: line.unit == null
                  ? null
                  : cashMoney(line.unit! * line.quantity),
            ),
        ]),
      );
}

class _Photo extends StatelessWidget {
  const _Photo({required this.url});

  final String? url;

  static const double _size = 40;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final empty = Icon(Icons.inventory_2_outlined,
        size: 18, color: scheme.onSurfaceVariant);
    return ExcludeSemantics(
      child: Container(
        width: _size,
        height: _size,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(9),
        ),
        child: url == null
            ? empty
            : Image.network(
                url!,
                fit: BoxFit.cover,
                cacheWidth: 120,
                errorBuilder: (_, __, ___) => empty,
              ),
      ),
    );
  }
}

/// Los datos de su cuenta, como los mandó.
class TransferAccount extends StatelessWidget {
  const TransferAccount({
    super.key,
    required this.account,
    required this.when,
    required this.isCopied,
    required this.onCopy,
  });

  final SupplierBankAccount account;
  final String when;
  final bool isCopied;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          AISurface.inset, 0, AISurface.inset - AILink.padding, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SelectableText(
            account.text,
            style: TextStyle(
              fontSize: 14,
              height: 1.45,
              color: scheme.onSurface,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          Row(children: [
            Expanded(
              child: Text(
                when,
                style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
              ),
            ),
            TransferCopyLink(
              what: 'los datos de su cuenta',
              isDone: isCopied,
              onPressed: onCopy,
            ),
          ]),
        ],
      ),
    );
  }
}

/// Unas pocas opciones, dentro del renglón que se abrió.
class TransferChoices extends StatelessWidget {
  const TransferChoices({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
        padding:
            const EdgeInsets.fromLTRB(AISurface.inset, 2, AISurface.inset, 14),
        child: Wrap(spacing: 8, runSpacing: 8, children: children),
      );
}

class TransferAmountField extends StatelessWidget {
  const TransferAmountField({
    super.key,
    required this.controller,
    required this.onDone,
  });

  final TextEditingController controller;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) => Padding(
        padding:
            const EdgeInsets.fromLTRB(AISurface.inset, 4, AISurface.inset, 14),
        child: Row(children: [
          Expanded(
            child: TextField(
              key: const ValueKey('agent-today-transfer-amount-field'),
              controller: controller,
              autofocus: true,
              keyboardType: TextInputType.number,
              inputFormatters: const [ClpAmountInputFormatter()],
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => onDone(),
              decoration: const InputDecoration(
                labelText: 'Monto',
                prefixText: '\$ ',
                isDense: true,
                border: OutlineInputBorder(),
              ),
            ),
          ),
          const SizedBox(width: 12),
          AgentTodaySheetButton(label: 'Listo', onPressed: onDone),
        ]),
      );
}

/// La imagen que salió por su chat, a la vista: es lo que se mira para saber si
/// de verdad fue la transferencia. Tocarla la abre entera.
class TransferSentProof extends StatelessWidget {
  const TransferSentProof({
    super.key,
    required this.proof,
    required this.chatId,
    required this.when,
    required this.onChat,
  });

  final SupplierTransferProof proof;
  final String? chatId;
  final String when;
  final VoidCallback? onChat;

  /// Un comprobante es la captura de un teléfono, más alta que ancha: el banco
  /// pone arriba el monto y a quién.
  static double _heightFor(double width) => (width * 0.86).clamp(200, 340);

  Message get _message => Message(
        id: proof.id,
        conversationId: chatId ?? '',
        content: '',
        type: proof.isImage ? 'image' : 'file',
        metadata: proof.media,
        createdAt: proof.at,
      );

  Future<String?> _url() =>
      MessagingAttachmentService().createCachedPreviewSignedUrl(_message);

  Future<void> _open(BuildContext context) async {
    final message = _message;
    final key = ChatMediaCache.keyFor(message);
    String? url;
    try {
      url = await _url();
    } catch (error) {
      debugPrint('[AgentToday] proof url: $error');
    }
    if (!context.mounted) return;
    await ChatAttachmentViewer.show(
      context,
      url: url ?? '',
      fileName: proof.fileName ?? 'Comprobante',
      extension: proof.extension,
      contentType: proof.contentType ?? '',
      isImage: proof.isImage,
      loadBytes: key == null ? null : () => ChatMediaCache.instance.read(key),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final touch = MediaQuery.sizeOf(context).width < 900;
    void open() => _open(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          container: true,
          button: true,
          label: proof.isImage ? 'Ver la imagen entera' : 'Ver el archivo',
          onTap: open,
          excludeSemantics: true,
          child: GestureDetector(
            onTap: open,
            child: proof.isImage
                ? LayoutBuilder(
                    builder: (context, constraints) => ChatMediaThumbnail(
                      message: _message,
                      resolveUrl: _url,
                      width: constraints.maxWidth,
                      height: _heightFor(constraints.maxWidth),
                      alignment: Alignment.topCenter,
                      borderRadius: 0,
                      placeholderColor: scheme.surfaceContainerHigh,
                      unavailable: (retry) => _Unavailable(
                        height: _heightFor(constraints.maxWidth),
                        onRetry: retry,
                      ),
                    ),
                  )
                : AgentTodaySheetRow(
                    leading: Icon(Icons.picture_as_pdf_outlined,
                        size: 22, color: scheme.onSurfaceVariant),
                    title: proof.fileName ?? 'Archivo',
                    trailing: const AgentTodaySheetMark.goes(),
                  ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(
              left: AISurface.inset, right: AISurface.inset - AILink.padding),
          child: Row(children: [
            Expanded(
              child: Text(
                when,
                style: TextStyle(
                  fontSize: 13.5,
                  color: scheme.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            if (onChat != null)
              AILink(label: 'Ver chat', touch: touch, onPressed: onChat),
          ]),
        ),
      ],
    );
  }
}

class _Unavailable extends StatelessWidget {
  const _Unavailable({required this.height, required this.onRetry});

  final double height;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ColoredBox(
      color: scheme.surfaceContainerHigh,
      child: SizedBox(
        height: height,
        child: Center(
          child: TextButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh, size: 18),
            label: const Text('No cargó la imagen'),
          ),
        ),
      ),
    );
  }
}
