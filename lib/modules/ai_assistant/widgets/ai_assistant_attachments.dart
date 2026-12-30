import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../shared/services/device_identity.dart';
import '../models/ai_assistant_image_attachment.dart';
import 'ai_assistant_references.dart';
import 'ai_assistant_surfaces.dart';

/// Pantallazos en el asistente (lienzo aprobado por el dueño el 2026-12-12).
///
/// Aquí viven las piezas que el lienzo agrega al panel: la caja donde se
/// escribe con sus miniaturas, la zona para soltar archivos, el visor y el
/// bloque «Revisado» con que el asistente dice qué miró. El panel
/// (`ai_chat_bubble.dart`) las arma y es dueño del estado.

/// Si el panel se usa con el dedo: los botones miden 48 y el clip abre
/// «Galería» y «Cámara» en vez del selector de archivos. También en el navegador
/// de un teléfono: el iPhone de un mecánico mostraba «Ctrl+V para pegar».
bool aiAssistantTouchLayout() => DeviceIdentity.isPhone;

/// «⌘V» en Mac y «Ctrl+V» en lo demás; en el teléfono no se ofrece.
String? aiAssistantPasteShortcutLabel() {
  if (aiAssistantTouchLayout()) return null;
  return defaultTargetPlatform == TargetPlatform.macOS ? '⌘V' : 'Ctrl+V';
}

/// La caja del mensaje: miniaturas arriba, el texto y una fila con el clip,
/// cuántas van, el dictado y enviar. En el teléfono, con el clip abierto,
/// «Galería» y «Cámara» quedan dentro de la misma caja.
class AIAssistantComposer extends StatelessWidget {
  const AIAssistantComposer({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.enabled,
    required this.canSend,
    required this.hintText,
    required this.images,
    required this.canAttach,
    required this.attachOptionsOpen,
    required this.preparingImages,
    required this.isListening,
    required this.voiceLabel,
    required this.voiceTooltip,
    required this.voiceBlocked,
    required this.onSend,
    required this.onToggleVoice,
    required this.onAttach,
    required this.onPickGallery,
    required this.onPickCamera,
    required this.onRemoveImage,
    required this.onOpenImage,
    required this.onPasteImages,
    required this.onInsertedContent,
    this.onSubmit,
    this.onCite,
    this.citing = false,
    this.citedLabels = const <String>[],
    this.listKeys = const <ShortcutActivator, VoidCallback>{},
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool enabled;
  final bool canSend;
  final String hintText;
  final List<AIAssistantImageAttachment> images;
  final bool canAttach;
  final bool attachOptionsOpen;
  final bool preparingImages;
  final bool isListening;
  final String voiceLabel;
  final String voiceTooltip;
  final bool voiceBlocked;
  final VoidCallback onSend;
  final VoidCallback onToggleVoice;
  final VoidCallback onAttach;
  final VoidCallback onPickGallery;
  final VoidCallback onPickCamera;
  final void Function(int index) onRemoveImage;
  final void Function(AIAssistantImageAttachment image) onOpenImage;

  /// Lee el portapapeles al apretar ⌘V. Devuelve true si había imagen y la
  /// tomó; si no, se pega el texto como siempre.
  final Future<bool> Function() onPasteImages;

  /// Lo que pega el teclado del teléfono (Gboard, Samsung): una imagen del
  /// portapapeles llega como contenido insertado, no como texto.
  final void Function(KeyboardInsertedContent content) onInsertedContent;

  /// Enter o el «enviar» del teclado, que con la lista abierta eligen una fila.
  /// La flecha siempre manda ([onSend]). Sin esto, el teclado también manda.
  final VoidCallback? onSubmit;

  /// Abre o cierra la lista para citar; null si este motor no lleva citas.
  final VoidCallback? onCite;

  /// La lista está abierta.
  final bool citing;

  /// Lo citado en la caja, para el lector de pantalla: en el campo es una pieza
  /// y no texto.
  final List<String> citedLabels;

  /// Las teclas de la lista mientras está abierta (flechas, Tab y Esc).
  final Map<ShortcutActivator, VoidCallback> listKeys;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final touch = aiAssistantTouchLayout();
    final target = touch ? 48.0 : 44.0;
    final highlighted = images.isNotEmpty || preparingImages;
    final count = images.length;
    final cited = switch (controller) {
      final AIAssistantReferenceTextController cited => cited,
      _ => null,
    };

    final field = Actions(
      actions: <Type, Action<Intent>>{
        PasteTextIntent: _PasteImagesOrTextAction(onPasteImages),
        if (cited != null)
          CopySelectionTextIntent: _CopyReadableTextAction(cited),
      },
      child: CallbackShortcuts(
        bindings: <ShortcutActivator, VoidCallback>{
          const SingleActivator(LogicalKeyboardKey.enter): onSubmit ?? onSend,
          const SingleActivator(LogicalKeyboardKey.numpadEnter):
              onSubmit ?? onSend,
          ...listKeys,
        },
        child: TextField(
          key: const ValueKey<String>('ai-assistant-message-input'),
          controller: controller,
          focusNode: focusNode,
          minLines: 1,
          maxLines: 4,
          enabled: enabled,
          inputFormatters: [
            if (cited != null) AIAssistantReferenceFormatter(cited),
          ],
          contextMenuBuilder: (context, field) =>
              AdaptiveTextSelectionToolbar.buttonItems(
            anchors: field.contextMenuAnchors,
            buttonItems: [
              for (final item in field.contextMenuButtonItems)
                if (cited != null &&
                    (item.type == ContextMenuButtonType.copy ||
                        item.type == ContextMenuButtonType.cut))
                  item.copyWith(
                    onPressed: () => _copyReadable(
                      cited,
                      () => item.onPressed?.call(),
                    ),
                  )
                else
                  item,
            ],
          ),
          textInputAction: TextInputAction.send,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: scheme.onSurface,
            height: 1.45,
          ),
          contentInsertionConfiguration: canAttach
              ? ContentInsertionConfiguration(
                  allowedMimeTypes: const <String>[
                    'image/png',
                    'image/jpeg',
                    'image/webp',
                    'image/gif',
                  ],
                  onContentInserted: onInsertedContent,
                )
              : null,
          decoration: InputDecoration(
            isCollapsed: true,
            // La caja ya es el fondo: el relleno del tema se veía como un
            // rectángulo dentro de ella en el oscuro.
            filled: false,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 4,
              vertical: 12,
            ),
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            disabledBorder: InputBorder.none,
            hintText: hintText,
            hintStyle: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          onSubmitted: (_) => (onSubmit ?? onSend)(),
        ),
      ),
    );

    // Los botones de la caja son parte del campo: tocarlos no le quita el foco
    // ni cierra el teclado.
    return TextFieldTapRegion(
        child: Semantics(
            container: true,
            explicitChildNodes: true,
            label: citedLabels.isEmpty
                ? null
                : 'Citado: ${citedLabels.join(', ')}',
            child: Container(
              key: const ValueKey<String>('ai-assistant-composer'),
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerLowest,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: highlighted ? scheme.primary : scheme.outlineVariant,
                  width: highlighted ? 1.5 : 1,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (images.isNotEmpty || preparingImages)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(2, 2, 2, 6),
                      child: Semantics(
                        container: true,
                        label: 'Pantallazos adjuntos',
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (var index = 0; index < images.length; index++)
                              AIAssistantImageThumb(
                                key: ValueKey<String>(
                                    'ai-assistant-pending-image-$index'),
                                image: images[index],
                                width: touch ? 112 : 132,
                                height: touch ? 63 : 76,
                                semanticLabel: 'Pantallazo ${index + 1}',
                                onOpen: () => onOpenImage(images[index]),
                                onRemove: () => onRemoveImage(index),
                                removeLabel: 'Quitar pantallazo ${index + 1}',
                                touch: touch,
                              ),
                            if (preparingImages)
                              SizedBox(
                                width: touch ? 112 : 132,
                                height: touch ? 63 : 76,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(9),
                                    border: Border.all(
                                        color: scheme.outlineVariant),
                                  ),
                                  child: const Center(
                                    child: SizedBox.square(
                                      dimension: 18,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  if (touch && attachOptionsOpen && canAttach)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(
                        children: [
                          Expanded(
                            child: _AttachOption(
                              key: const ValueKey<String>(
                                  'ai-assistant-attach-gallery'),
                              icon: Icons.image_outlined,
                              label: 'Galería',
                              onPressed: count <
                                      AIAssistantImageAttachment.maxPerMessage
                                  ? onPickGallery
                                  : null,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _AttachOption(
                              key: const ValueKey<String>(
                                  'ai-assistant-attach-camera'),
                              icon: Icons.photo_camera_outlined,
                              label: 'Cámara',
                              onPressed: count <
                                      AIAssistantImageAttachment.maxPerMessage
                                  ? onPickCamera
                                  : null,
                            ),
                          ),
                        ],
                      ),
                    ),
                  field,
                  Row(
                    children: [
                      if (canAttach)
                        _ComposerIconButton(
                          key: const ValueKey<String>('ai-assistant-attach'),
                          size: target,
                          tooltip: touch
                              ? (attachOptionsOpen
                                  ? 'Cerrar adjuntar'
                                  : 'Adjuntar pantallazo')
                              : 'Adjuntar pantallazo',
                          icon: Icons.attach_file_rounded,
                          outlined: true,
                          active: touch && attachOptionsOpen,
                          onPressed: enabled &&
                                  (touch ||
                                      count <
                                          AIAssistantImageAttachment
                                              .maxPerMessage)
                              ? onAttach
                              : null,
                        ),
                      if (onCite case final cite?) ...[
                        if (canAttach) const SizedBox(width: 8),
                        _ComposerIconButton(
                          key: const ValueKey<String>('ai-assistant-cite'),
                          size: target,
                          tooltip:
                              citing ? 'Cerrar la lista' : 'Citar un registro',
                          icon: Icons.tag_rounded,
                          outlined: true,
                          active: citing,
                          onPressed: enabled ? cite : null,
                        ),
                      ],
                      if (count > 0)
                        Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: Text(
                            '$count de ${AIAssistantImageAttachment.maxPerMessage}',
                            key: const ValueKey<String>(
                                'ai-assistant-image-count'),
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: scheme.onSurfaceVariant,
                              fontWeight: FontWeight.w700,
                              fontFeatures: const <FontFeature>[
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      const Spacer(),
                      _ComposerIconButton(
                        key: const ValueKey<String>('ai-assistant-voice-input'),
                        size: target,
                        tooltip: voiceTooltip,
                        semanticLabel: voiceLabel,
                        icon: isListening
                            ? Icons.stop_circle_outlined
                            : Icons.mic_none_rounded,
                        color: isListening
                            ? scheme.error
                            : voiceBlocked
                                ? theme.disabledColor
                                : scheme.onSurfaceVariant,
                        onPressed: enabled ? onToggleVoice : null,
                      ),
                      const SizedBox(width: 4),
                      Semantics(
                        button: true,
                        enabled: enabled,
                        label: 'Enviar mensaje al asistente',
                        child: _SendButton(
                          size: target,
                          enabled: enabled,
                          ready: canSend,
                          onPressed: onSend,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            )));
  }
}

/// ⌘V con una imagen en el portapapeles la adjunta; sin imagen, se pega el
/// texto con la acción de siempre del campo.
class _PasteImagesOrTextAction extends ContextAction<PasteTextIntent> {
  _PasteImagesOrTextAction(this.onPasteImages);

  final Future<bool> Function() onPasteImages;

  @override
  Object? invoke(PasteTextIntent intent, [BuildContext? context]) {
    // La acción del campo sólo está a mano durante esta llamada.
    final fallback = callingAction;
    unawaited(() async {
      bool handled;
      try {
        handled = await onPasteImages();
      } catch (_) {
        handled = false;
      }
      if (!handled) fallback?.invoke(intent);
    }());
    return null;
  }
}

/// Copiar o cortar con el nombre de lo citado: su carácter no dice nada fuera de
/// la caja.
class _CopyReadableTextAction extends ContextAction<CopySelectionTextIntent> {
  _CopyReadableTextAction(this.controller);

  final AIAssistantReferenceTextController controller;

  @override
  Object? invoke(CopySelectionTextIntent intent, [BuildContext? context]) {
    final copy = callingAction;
    _copyReadable(controller, () => copy?.invoke(intent));
    return null;
  }
}

void _copyReadable(
  AIAssistantReferenceTextController controller,
  VoidCallback copy,
) {
  final selection = controller.selection;
  final selected =
      selection.isValid ? selection.textInside(controller.text) : '';
  copy();
  final readable = controller.readable(selected);
  if (readable == selected) return;
  unawaited(Clipboard.setData(ClipboardData(text: readable)));
}

class _ComposerIconButton extends StatelessWidget {
  const _ComposerIconButton({
    super.key,
    required this.size,
    required this.tooltip,
    required this.icon,
    required this.onPressed,
    this.semanticLabel,
    this.outlined = false,
    this.active = false,
    this.color,
  });

  final double size;
  final String tooltip;
  final String? semanticLabel;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool outlined;
  final bool active;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final enabled = onPressed != null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: semanticLabel ?? tooltip,
      excludeSemantics: true,
      onTap: onPressed,
      child: Tooltip(
        message: tooltip,
        child: SizedBox.square(
          dimension: size,
          child: Material(
            color: active ? scheme.surfaceContainerHigh : Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: outlined
                  ? BorderSide(color: scheme.outlineVariant)
                  : BorderSide.none,
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onPressed,
              child: Icon(
                icon,
                size: 19,
                color: !enabled
                    ? Theme.of(context).disabledColor
                    : active
                        ? scheme.primary
                        : color ?? scheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SendButton extends StatelessWidget {
  const _SendButton({
    required this.size,
    required this.enabled,
    required this.ready,
    required this.onPressed,
  });

  final double size;

  /// Responde al toque: la sesión acepta mensajes. Un envío vacío no hace
  /// nada, así que no hace falta esperar un cuadro después de escribir.
  final bool enabled;

  /// Hay algo que mandar (texto o un pantallazo): se pinta encendido.
  final bool ready;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: 'Enviar mensaje',
      child: SizedBox.square(
        key: const ValueKey<String>('ai-assistant-send-message'),
        dimension: size,
        child: Material(
          color:
              enabled && ready ? scheme.primary : scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(10),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: enabled ? onPressed : null,
            child: Icon(
              Icons.arrow_forward_rounded,
              size: 19,
              color: enabled && ready
                  ? scheme.onPrimary
                  : Theme.of(context).disabledColor,
            ),
          ),
        ),
      ),
    );
  }
}

class _AttachOption extends StatelessWidget {
  const _AttachOption({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return SizedBox(
      height: 52,
      child: Material(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 18, color: scheme.primary),
              const SizedBox(width: 10),
              Text(
                label,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: scheme.onSurface,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Una miniatura: se abre con un toque y, si se puede quitar, lleva su
/// botón en la esquina (48 de alto en el teléfono aunque se vea chico).
class AIAssistantImageThumb extends StatelessWidget {
  const AIAssistantImageThumb({
    super.key,
    required this.image,
    required this.width,
    required this.height,
    required this.semanticLabel,
    required this.onOpen,
    this.onRemove,
    this.removeLabel,
    this.touch = false,
    this.radius = 9,
  });

  final AIAssistantImageAttachment image;
  final double width;
  final double height;
  final String semanticLabel;
  final VoidCallback onOpen;
  final VoidCallback? onRemove;
  final String? removeLabel;
  final bool touch;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // Cada miniatura es su propio botón para el lector de pantalla.
    final thumb = Semantics(
      container: true,
      button: true,
      label: 'Ver $semanticLabel',
      excludeSemantics: true,
      onTap: onOpen,
      child: Material(
        color: scheme.surfaceContainerLowest,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
          side: BorderSide(color: scheme.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onOpen,
          child: Image.memory(
            image.bytes,
            width: width,
            height: height,
            fit: BoxFit.cover,
            alignment: Alignment.topLeft,
            gaplessPlayback: true,
            cacheWidth: (width * 2).round(),
          ),
        ),
      ),
    );
    if (onRemove == null) {
      return SizedBox(width: width, height: height, child: thumb);
    }
    final hit = touch ? 48.0 : 32.0;
    return SizedBox(
      width: width,
      height: height,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(child: thumb),
          Positioned(
            top: touch ? -14 : -3,
            right: touch ? -14 : -3,
            child: Semantics(
              container: true,
              button: true,
              label: removeLabel,
              excludeSemantics: true,
              onTap: onRemove,
              child: SizedBox.square(
                dimension: hit,
                child: InkResponse(
                  onTap: onRemove,
                  radius: hit / 2,
                  child: Center(
                    child: Container(
                      width: 26,
                      height: 26,
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHighest,
                        shape: BoxShape.circle,
                        border: Border.all(color: scheme.outline),
                      ),
                      child: Icon(
                        Icons.close_rounded,
                        size: 14,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// El pantallazo entero, encima del panel. Se cierra con el botón, Escape o
/// tocando afuera.
Future<void> showAIAssistantImageViewer(
  BuildContext context,
  AIAssistantImageAttachment image, {
  required String title,
}) {
  return showDialog<void>(
    context: context,
    barrierLabel: 'Cerrar $title',
    builder: (dialogContext) {
      final theme = Theme.of(dialogContext);
      final scheme = theme.colorScheme;
      return Dialog(
        insetPadding: const EdgeInsets.all(24),
        clipBehavior: Clip.antiAlias,
        backgroundColor: scheme.surfaceContainerLowest,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Text(
                    '${image.width} × ${image.height}',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Cerrar',
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            Flexible(
              child: InteractiveViewer(
                maxScale: 4,
                child: Image.memory(image.bytes, fit: BoxFit.contain),
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// La zona para soltar, encima de la conversación mientras se arrastra un
/// archivo sobre el panel.
class AIAssistantDropOverlay extends StatelessWidget {
  const AIAssistantDropOverlay({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      container: true,
      label: 'Soltar para adjuntar',
      child: CustomPaint(
        foregroundPainter: AIDashedBorder(color: scheme.primary),
        child: Container(
          key: const ValueKey<String>('ai-assistant-drop-overlay'),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLowest.withValues(alpha: 0.94),
            borderRadius: BorderRadius.circular(16),
          ),
          alignment: Alignment.center,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(16),
                ),
                child:
                    Icon(Icons.image_outlined, size: 26, color: scheme.primary),
              ),
              const SizedBox(height: 12),
              Text(
                'Soltar para adjuntar',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: scheme.onSurface,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'PNG · JPG · hasta ${AIAssistantImageAttachment.maxPerMessage}',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// El borde de una zona donde se suelta un archivo.
class AIDashedBorder extends CustomPainter {
  const AIDashedBorder({required this.color, this.radius = 16, this.width = 2});

  final Color color;
  final double radius;
  final double width;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width;
    final path = Path()
      ..addRRect(RRect.fromRectAndRadius(
        Offset.zero & size,
        Radius.circular(radius),
      ));
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        canvas.drawPath(metric.extractPath(distance, distance + 7), paint);
        distance += 12;
      }
    }
  }

  @override
  bool shouldRepaint(covariant AIDashedBorder oldDelegate) =>
      oldDelegate.color != color;
}

/// De dónde sale una fila de «Revisado».
enum AIAssistantCheckedSource { screenshot, data, guide }

@immutable
class AIAssistantCheckedRow {
  const AIAssistantCheckedRow({
    required this.source,
    required this.label,
    required this.detail,
    this.screenshot,
  });

  final AIAssistantCheckedSource source;
  final String label;
  final String detail;

  /// El número del pantallazo en la conversación («Pantallazo 2» → 2).
  final int? screenshot;
}

/// La respuesta del asistente separada de su cierre «Revisado».
///
/// El modelo termina con un bloque de forma fija (instrucción
/// `SCREENSHOTS_INSTRUCTION` del gateway): una línea «Revisado» y una fila por
/// fuente. Si el cierre no tiene exactamente esa forma, no se toca: la
/// respuesta se muestra entera, como texto, y no se pierde nada.
@immutable
class AIAssistantCheckedReply {
  const AIAssistantCheckedReply({required this.body, required this.rows});

  final String body;
  final List<AIAssistantCheckedRow> rows;

  static final RegExp _heading =
      RegExp(r'^\**\s*revisado\s*:?\s*\**$', caseSensitive: false);
  static final RegExp _row = RegExp(
    r'^[-•*]\s+(Pantallazo\s+(\d{1,2})|Base,\s*ahora|Base|Guía del ERP|Guía)\s*[·:—-]\s*(.+)$',
    caseSensitive: false,
  );

  static AIAssistantCheckedReply parse(String text) {
    final lines = text.trimRight().split('\n');
    var headingIndex = -1;
    for (var index = lines.length - 1; index >= 0; index--) {
      if (_heading.hasMatch(lines[index].trim())) {
        headingIndex = index;
        break;
      }
    }
    if (headingIndex < 0) {
      return AIAssistantCheckedReply(body: text, rows: const []);
    }
    final rows = <AIAssistantCheckedRow>[];
    for (final raw in lines.skip(headingIndex + 1)) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      final match = _row.firstMatch(line);
      if (match == null || rows.length == 4) {
        return AIAssistantCheckedReply(body: text, rows: const []);
      }
      final source = match.group(1)!.toLowerCase();
      final detail = match.group(3)!.trim();
      if (source.startsWith('pantallazo')) {
        final number = int.parse(match.group(2)!);
        rows.add(AIAssistantCheckedRow(
          source: AIAssistantCheckedSource.screenshot,
          label: 'Pantallazo $number',
          detail: detail,
          screenshot: number,
        ));
      } else if (source.startsWith('base')) {
        rows.add(AIAssistantCheckedRow(
          source: AIAssistantCheckedSource.data,
          label: 'Base, ahora',
          detail: detail,
        ));
      } else {
        rows.add(AIAssistantCheckedRow(
          source: AIAssistantCheckedSource.guide,
          label: 'Guía del ERP',
          detail: detail,
        ));
      }
    }
    if (rows.isEmpty) {
      return AIAssistantCheckedReply(body: text, rows: const []);
    }
    return AIAssistantCheckedReply(
      body: lines.take(headingIndex).join('\n').trimRight(),
      rows: List<AIAssistantCheckedRow>.unmodifiable(rows),
    );
  }
}

/// «Revisado»: una fila por fuente, con la miniatura del pantallazo o el
/// ícono de la base o de la guía.
class AIAssistantCheckedBlock extends StatelessWidget {
  const AIAssistantCheckedBlock({
    super.key,
    required this.rows,
    required this.screenshotAt,
    required this.onOpenImage,
  });

  final List<AIAssistantCheckedRow> rows;

  /// El pantallazo N de la conversación, si la app todavía lo tiene.
  final AIAssistantImageAttachment? Function(int number) screenshotAt;
  final void Function(AIAssistantImageAttachment image, String title)
      onOpenImage;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      container: true,
      label: 'Revisado',
      child: AISurface(
        key: const ValueKey<String>('ai-assistant-checked'),
        padding:
            const EdgeInsets.fromLTRB(AISurface.inset, 13, AISurface.inset, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Revisado',
              style: TextStyle(
                fontSize: 12.8,
                fontWeight: FontWeight.w600,
                color: scheme.onSurfaceVariant,
              ),
            ),
            for (final row in rows) ...[
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  _sourceMark(context, row),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: row.label,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          TextSpan(
                            text: ' · ${row.detail}',
                            style: TextStyle(
                              color: scheme.onSurfaceVariant,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurface,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _sourceMark(BuildContext context, AIAssistantCheckedRow row) {
    final scheme = Theme.of(context).colorScheme;
    final number = row.screenshot;
    final image = number == null ? null : screenshotAt(number);
    if (image != null) {
      return AIAssistantImageThumb(
        image: image,
        width: 44,
        height: 25,
        radius: 5,
        semanticLabel: row.label,
        onOpen: () => onOpenImage(image, row.label),
      );
    }
    return Container(
      width: 44,
      height: 25,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(5),
      ),
      child: Icon(
        switch (row.source) {
          AIAssistantCheckedSource.screenshot => Icons.image_outlined,
          AIAssistantCheckedSource.data => Icons.storage_rounded,
          AIAssistantCheckedSource.guide => Icons.menu_book_outlined,
        },
        size: 14,
        color: scheme.primary,
      ),
    );
  }
}
