import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:vinabike_public_core/public_store/models/public_product_spec_sheet.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/vb_skeleton.dart';
import '../services/product_sheet_service.dart';

/// La ficha técnica donde se pregunta por la pieza: el panel del producto y la
/// venta rápida. Primero lo que decide si calza, con lo que falta a la vista;
/// lo demás, a un toque.
class ProductSheetBlock extends StatefulWidget {
  const ProductSheetBlock({
    super.key,
    required this.productId,
    this.version,
    this.onComplete,
    this.read = readProductSheet,
  });

  static const Key moreKey = Key('product-sheet-more');
  static const Key completeKey = Key('product-sheet-complete');
  static const Key retryKey = Key('product-sheet-retry');

  final String productId;

  /// Cambia cuando el producto se guardó: la ficha se vuelve a leer.
  final Object? version;

  /// Abre el editor para llenar lo que falta.
  final VoidCallback? onComplete;
  final ProductSheetReader read;

  @override
  State<ProductSheetBlock> createState() => _ProductSheetBlockState();
}

class _ProductSheetBlockState extends State<ProductSheetBlock> {
  ProductSheet? _sheet;
  bool _failed = false;
  bool _all = false;
  int _asked = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant ProductSheetBlock old) {
    super.didUpdateWidget(old);
    if (old.productId != widget.productId) {
      _sheet = null;
      _all = false;
      _load();
    } else if (old.version != widget.version) {
      _load();
    }
  }

  Future<void> _load() async {
    final asked = ++_asked;
    setState(() => _failed = false);
    try {
      final sheet = await widget.read(widget.productId);
      if (!mounted || asked != _asked) return;
      setState(() => _sheet = sheet);
    } catch (error) {
      debugPrint('product sheet did not load: $error');
      if (!mounted || asked != _asked) return;
      setState(() => _failed = _sheet == null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final roles = VinabikeThemeRoles.of(context);
    final sheet = _sheet;
    TextStyle plex(double size, FontWeight weight, Color color) =>
        GoogleFonts.ibmPlexSans(
            fontSize: size, fontWeight: weight, height: 1.45, color: color);
    final title = plex(13.5, FontWeight.w600, theme.colorScheme.onSurface);
    final label = plex(11, FontWeight.w500, theme.colorScheme.onSurfaceVariant);
    final value = plex(12.5, FontWeight.w500, theme.colorScheme.onSurface);
    final missing = plex(12.5, FontWeight.w400, roles.faintForeground);
    final link = plex(12.5, FontWeight.w500, theme.colorScheme.primary);

    // Sin clase de pieza no hay ficha que mostrar: un servicio, un cobro.
    if (sheet != null && sheet.rows.isEmpty) return const SizedBox.shrink();

    Widget action(Key key, String text, VoidCallback onTap) => TextButton(
          key: key,
          onPressed: onTap,
          style: TextButton.styleFrom(
            minimumSize: const Size(0, 34),
            padding: const EdgeInsets.symmetric(horizontal: 8),
            textStyle: link,
          ),
          child: Text(text),
        );

    Widget row(PublicProductSpecRow data) {
      final display = data.display;
      final known = data.value.isNotEmpty;
      return DecoratedBox(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: roles.hairline)),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 34),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                Expanded(flex: 2, child: Text(data.label, style: label)),
                const SizedBox(width: 12),
                Expanded(
                  flex: 3,
                  child: Text(
                    !known
                        ? 'Falta'
                        : [display.text, display.detail]
                            .whereType<String>()
                            .join(' · '),
                    textAlign: TextAlign.right,
                    style: known ? value : missing,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final others = sheet?.others ?? const [];
    final lacking = sheet?.missing ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 34),
          child: Row(
            children: [
              Expanded(child: Text('Ficha técnica', style: title)),
              if (lacking > 0 && widget.onComplete != null)
                action(
                  ProductSheetBlock.completeKey,
                  lacking == 1 ? 'Falta 1 dato' : 'Faltan $lacking datos',
                  widget.onComplete!,
                ),
              if (_failed)
                action(ProductSheetBlock.retryKey, 'Reintentar', _load),
            ],
          ),
        ),
        if (_failed)
          Text('No se pudo leer la ficha', style: missing)
        else if (sheet == null)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: VbSkeletonGroup(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  VbSkeleton.bar(),
                  SizedBox(height: 14),
                  VbSkeleton.bar(),
                ],
              ),
            ),
          )
        else ...[
          for (final data in sheet.deciding) row(data),
          if (_all || sheet.deciding.isEmpty)
            for (final data in others) row(data),
          if (sheet.deciding.isNotEmpty && others.isNotEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: action(
                ProductSheetBlock.moreKey,
                _all ? 'Ver menos' : 'Ver todo (${sheet.rows.length})',
                () => setState(() => _all = !_all),
              ),
            ),
        ],
      ],
    );
  }
}
