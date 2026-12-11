import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../shared/widgets/safe_layout_builder.dart';
import '../models/website_editor_capability.dart';
import '../services/website_background_removal_processor.dart';
import '../services/website_background_removal_service.dart';
import '../services/website_service.dart';
import 'website_editor_dialog.dart';
import 'website_editor_look.dart';

class WebsiteBackgroundRemovalSelection {
  final Uint8List? pngBytes;
  final String? imageUrl;
  final String method;

  const WebsiteBackgroundRemovalSelection.local(this.pngBytes)
      : imageUrl = null,
        method = 'local';

  const WebsiteBackgroundRemovalSelection.smart(this.imageUrl)
      : pngBytes = null,
        method = 'remove-bg';
}

Future<WebsiteBackgroundRemovalSelection?> showWebsiteBackgroundRemovalDialog({
  required BuildContext context,
  required String imageUrl,
  String? tenantId,
  WebsiteBackgroundRemovalService? service,
  WebsiteEditorRemoteWriteAuthority? Function()? remoteWriteAuthority,
}) {
  return showWebsiteEditorDialog<WebsiteBackgroundRemovalSelection>(
    context,
    dismissible: false,
    builder: (_) => WebsiteBackgroundRemovalDialog(
      imageUrl: imageUrl,
      tenantId: tenantId,
      service: service,
      remoteWriteAuthority: remoteWriteAuthority,
    ),
  );
}

class WebsiteBackgroundRemovalDialog extends StatefulWidget {
  final String imageUrl;
  final String? tenantId;
  final WebsiteBackgroundRemovalService? service;
  final WebsiteEditorRemoteWriteAuthority? Function()? remoteWriteAuthority;

  const WebsiteBackgroundRemovalDialog({
    super.key,
    required this.imageUrl,
    this.tenantId,
    this.service,
    this.remoteWriteAuthority,
  });

  @override
  State<WebsiteBackgroundRemovalDialog> createState() =>
      _WebsiteBackgroundRemovalDialogState();
}

class _WebsiteBackgroundRemovalDialogState
    extends State<WebsiteBackgroundRemovalDialog> {
  late final WebsiteBackgroundRemovalService _service;
  Uint8List? _originalBytes;
  WebsiteBackgroundRemovalResult? _localResult;
  String? _smartResultUrl;
  String? _error;
  int _tolerance = 34;
  int _requestVersion = 0;
  bool _loading = true;
  bool _smartLoading = false;

  @override
  void initState() {
    super.initState();
    _service = widget.service ?? WebsiteBackgroundRemovalService();
    _loadAndProcess();
  }

  Future<void> _loadAndProcess() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      _originalBytes = await _service.downloadImage(widget.imageUrl);
      await _processLocal();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = _friendlyError(error);
      });
    }
  }

  Future<void> _processLocal() async {
    final bytes = _originalBytes;
    if (bytes == null) return;
    final version = ++_requestVersion;
    setState(() {
      _loading = true;
      _error = null;
      _smartResultUrl = null;
    });
    try {
      final result = await _service.removeUniformBackground(
        bytes,
        tolerance: _tolerance,
      );
      if (!mounted || version != _requestVersion) return;
      setState(() {
        _localResult = result;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || version != _requestVersion) return;
      setState(() {
        _loading = false;
        _error = _friendlyError(error);
      });
    }
  }

  Future<void> _processSmart() async {
    setState(() {
      _smartLoading = true;
      _error = null;
    });
    try {
      final authority = widget.remoteWriteAuthority?.call();
      if (widget.remoteWriteAuthority != null && authority == null) {
        throw const WebsiteEditorWriteSupersededException(
          'La sesión del editor cambió antes de quitar el fondo.',
        );
      }
      final writeGuard = authority?.claimForWrite();
      final result = await _service.removeSmartBackground(
        imageUrl: widget.imageUrl,
        tenantId: authority?.tenantId ?? widget.tenantId,
        writeGuard: writeGuard,
      );
      authority?.ensureCurrent();
      if (!mounted) return;
      setState(() {
        _smartResultUrl = result.imageUrl;
        _smartLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _smartLoading = false;
        _error = _friendlyError(error);
      });
    }
  }

  String _friendlyError(Object error) {
    return error
        .toString()
        .replaceFirst('Exception: ', '')
        .replaceFirst('FormatException: ', '');
  }

  void _apply() {
    final smartUrl = _smartResultUrl;
    if (smartUrl != null) {
      Navigator.of(context).pop(
        WebsiteBackgroundRemovalSelection.smart(smartUrl),
      );
      return;
    }
    final result = _localResult;
    if (result != null && result.isUseful) {
      Navigator.of(context).pop(
        WebsiteBackgroundRemovalSelection.local(result.pngBytes),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final local = _localResult;
    final busy = _loading || _smartLoading;
    final alreadyTransparent = local?.alreadyTransparent == true;
    final useful = _smartResultUrl != null || (local?.isUseful ?? false);
    final original = _PreviewPanel(
      label: 'Original',
      child: Image.network(
        widget.imageUrl,
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) => const _PreviewError(),
      ),
    );
    final result = _PreviewPanel(
      label: alreadyTransparent ? 'Ya no tiene fondo' : 'Sin fondo',
      checkerboard: true,
      child: busy
          ? const Center(child: CircularProgressIndicator())
          : _smartResultUrl != null
              ? Image.network(_smartResultUrl!, fit: BoxFit.contain)
              : local != null
                  ? Image.memory(
                      local.pngBytes,
                      fit: BoxFit.contain,
                      gaplessPlayback: true,
                    )
                  : const _PreviewError(),
    );
    return WebsiteEditorDialog(
      title: 'Quitar fondo',
      width: 760,
      closable: !_smartLoading,
      actions: [
        TextButton(
          onPressed: _smartLoading ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          key: const ValueKey('background_removal_apply'),
          onPressed: useful && !busy ? _apply : null,
          child: const Text('Usar'),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          ConstraintLayoutBuilder(
            builder: (context, constraints) => constraints.maxWidth < 560
                ? Column(
                    children: [original, const SizedBox(height: 12), result],
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: original),
                      const SizedBox(width: 12),
                      Expanded(child: result),
                    ],
                  ),
          ),
          const SizedBox(height: 14),
          if (!alreadyTransparent)
            Row(
              children: [
                Text('Tolerancia', style: WebsiteEditorLook.label(context)),
                const SizedBox(width: 12),
                Expanded(
                  child: SliderTheme(
                    data: WebsiteEditorLook.slider(context),
                    child: Slider(
                      value: _tolerance.toDouble(),
                      min: 8,
                      max: 80,
                      divisions: 36,
                      onChanged: busy
                          ? null
                          : (value) =>
                              setState(() => _tolerance = value.round()),
                      onChangeEnd: busy ? null : (_) => _processLocal(),
                    ),
                  ),
                ),
                SizedBox(
                  width: 30,
                  child: Text(
                    '$_tolerance',
                    textAlign: TextAlign.end,
                    style: WebsiteEditorLook.value(context),
                  ),
                ),
                const SizedBox(width: 16),
                Tooltip(
                  message: 'Para un fondo con detalle. Gasta un crédito.',
                  child: OutlinedButton.icon(
                    key: const ValueKey('background_removal_smart'),
                    onPressed: busy ? null : _processSmart,
                    icon: const Icon(Icons.auto_awesome_rounded, size: 16),
                    label: const Text('Con IA · 1 crédito'),
                  ),
                ),
              ],
            ),
          if (_error case final error?) ...[
            const SizedBox(height: 10),
            Text(
              error,
              style: WebsiteEditorLook.value(context).copyWith(
                color: colors.error,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PreviewPanel extends StatelessWidget {
  final String label;
  final Widget child;
  final bool checkerboard;

  const _PreviewPanel({
    required this.label,
    required this.child,
    this.checkerboard = false,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: WebsiteEditorLook.label(context)),
        const SizedBox(height: 6),
        Container(
          height: 280,
          width: double.infinity,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: const Color(0xFFF2F2F2),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.black12),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (checkerboard)
                const CustomPaint(painter: _CheckerboardPainter()),
              Padding(padding: const EdgeInsets.all(10), child: child),
            ],
          ),
        ),
      ],
    );
  }
}

class _PreviewError extends StatelessWidget {
  const _PreviewError();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Icon(Icons.broken_image_outlined, color: Colors.black38, size: 34),
    );
  }
}

class _CheckerboardPainter extends CustomPainter {
  const _CheckerboardPainter();

  @override
  void paint(Canvas canvas, Size size) {
    const cell = 14.0;
    final light = Paint()..color = const Color(0xFFF7F7F7);
    final dark = Paint()..color = const Color(0xFFE5E5E5);
    for (var y = 0.0; y < size.height; y += cell) {
      for (var x = 0.0; x < size.width; x += cell) {
        final alternate = ((x / cell).floor() + (y / cell).floor()).isOdd;
        canvas.drawRect(
          Rect.fromLTWH(x, y, cell, cell),
          alternate ? dark : light,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _CheckerboardPainter oldDelegate) => false;
}
