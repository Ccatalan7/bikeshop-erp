import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:provider/provider.dart';

import '../../../shared/services/image_service.dart';
import '../../../shared/services/tenant_service.dart';
import '../../../shared/utils/readable_image_bytes.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_segmented.dart' show VbDensity;
import '../config/bike_colors.dart';
import '../models/bikeshop_models.dart';
import '../services/bike_model_images.dart';
import 'bike_color_field.dart';

/// Bake orientation, drop EXIF (including location) and contain the entire
/// bike in a new 3:2 frame. Only this preview is sent to the public bucket.
Uint8List frameBikeReference(Uint8List bytes) {
  final source = img.decodeImage(bytes);
  if (source == null || source.numFrames != 1) throw const FormatException();
  final picture = img.bakeOrientation(source);
  final canvas = img.Image(width: 1200, height: 800);
  img.fill(canvas, color: img.ColorRgb8(255, 255, 255));
  final scale = (1200 / picture.width).clamp(0.0, 800 / picture.height);
  final fit = img.copyResize(picture,
      width: (picture.width * scale).round(),
      height: (picture.height * scale).round(),
      interpolation: img.Interpolation.linear);
  img.compositeImage(canvas, fit, center: true);
  return img.encodeJpg(canvas, quality: 88);
}

class BikeModelImageEditor extends StatefulWidget {
  const BikeModelImageEditor(
      {super.key, required this.model, required this.brand});
  final BikeModel model;
  final String brand;

  @override
  State<BikeModelImageEditor> createState() => _BikeModelImageEditorState();
}

class _BikeModelImageEditorState extends State<BikeModelImageEditor> {
  String? _color;
  late Future<BikeModelImages> _images;
  Uint8List? _preview;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _images = _read();
  }

  Future<BikeModelImages> _read() =>
      BikeModelImages.load(widget.model.tenantId, modelId: widget.model.id);

  Future<void> _pick() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final selected = await ImageService.pickImage();
      if (selected == null) return;
      final framed = await compute(
          frameBikeReference, await readableImageBytes(selected.bytes));
      if (mounted) setState(() => _preview = framed);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Imagen no válida · JPG, PNG o WebP');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    final preview = _preview;
    if (_busy || preview == null) return;
    final key = bikeColorKey(_color);
    if (key.isEmpty || key.length > 128) {
      setState(() => _error = 'Color no válido');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final tenant = await context.read<TenantService>().getTenantId();
      if (!mounted) return;
      if (tenant != widget.model.tenantId) throw StateError('Taller distinto');
      await BikeModelImages.replace(widget.model, key, preview);
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      if (mounted) setState(() => _error = 'Imagen sin guardar');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        title: Text('${widget.brand} ${widget.model.name}'),
        content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: FutureBuilder<BikeModelImages>(
                  future: _images,
                  builder: (context, state) {
                    if (state.hasError) {
                      return VbButton(
                          label: 'Reintentar',
                          onPressed: () => setState(() => _images = _read()));
                    }
                    if (!state.hasData) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    final variants =
                        state.requireData.variants(widget.model.id!);
                    final current = bikeColorKey(_color);
                    final path = variants[current];
                    return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('Imagen referencial',
                              style: Theme.of(context).textTheme.titleMedium),
                          const SizedBox(height: 8),
                          if (variants.isNotEmpty)
                            Wrap(spacing: 6, children: [
                              for (final key in variants.keys)
                                ChoiceChip(
                                  label: key == 'sin-color'
                                      ? const Text('Sin color')
                                      : BikeColorLabel(key.replaceAll('-', ' '),
                                          dot: 14),
                                  selected: key == current,
                                  visualDensity: VisualDensity.standard,
                                  materialTapTargetSize:
                                      MaterialTapTargetSize.padded,
                                  onSelected: _busy || _preview != null
                                      ? null
                                      : (_) => setState(() {
                                            _color = key == 'sin-color'
                                                ? null
                                                : bikeColorLabel(
                                                    key.replaceAll('-', ' '));
                                          }),
                                ),
                            ]),
                          const SizedBox(height: 14),
                          BikeColorField(
                              value: _color,
                              enabled: !_busy && _preview == null,
                              decoration: const InputDecoration(
                                  labelText: 'Color',
                                  border: OutlineInputBorder()),
                              onChanged: (color) => setState(() {
                                    _color = color;
                                    _error = null;
                                  })),
                          const SizedBox(height: 12),
                          if (_preview != null || path != null)
                            AspectRatio(
                                aspectRatio: 1.5,
                                child: _preview != null
                                    ? Image.memory(_preview!,
                                        fit: BoxFit.contain)
                                    : Image.network(BikeModelImages.url(path!),
                                        fit: BoxFit.contain,
                                        errorBuilder: (_, __, ___) =>
                                            const Center(
                                                child: Text(
                                                    'Imagen no disponible')))),
                          Text('Catálogo público · Sin datos personales',
                              style: TextStyle(
                                  fontSize: 13,
                                  color: colors.onSurfaceVariant)),
                          const SizedBox(height: 10),
                          VbButton(
                              label: _preview != null
                                  ? 'Elegir otra'
                                  : path == null
                                      ? 'Agregar imagen'
                                      : 'Cambiar imagen',
                              icon: Icons.add_photo_alternate_outlined,
                              variant: VbButtonVariant.secondary,
                              density: VbDensity.touch,
                              onPressed: _busy ? null : _pick),
                          if (_preview != null)
                            VbButton(
                                label: 'Descartar selección',
                                variant: VbButtonVariant.text,
                                density: VbDensity.touch,
                                onPressed: _busy
                                    ? null
                                    : () => setState(() {
                                          _preview = null;
                                          _error = null;
                                        })),
                          if (_error != null)
                            Text(_error!,
                                style: TextStyle(color: colors.error)),
                        ]);
                  }),
            )),
        actions: [
          VbButton(
              label: 'Cancelar',
              variant: VbButtonVariant.text,
              density: VbDensity.touch,
              onPressed: _busy ? null : () => Navigator.of(context).pop()),
          if (_preview != null)
            VbButton(
                label: 'Guardar imagen',
                density: VbDensity.touch,
                busy: _busy,
                onPressed: _save),
        ],
      ),
    );
  }
}
