import 'dart:async';

import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/vb_button.dart';
import '../services/product_sheet_service.dart';

/// Lo que la lectura de la ficha encontró que no calza: la foto de otra
/// medida, un nombre que contradice a la imagen. Se mira y se deja listo.
class ProductSheetDoubts extends StatelessWidget {
  const ProductSheetDoubts({super.key, required this.doubts, this.onSeen});

  static const Key seenKey = Key('product-sheet-doubts-seen');

  final List<String> doubts;
  final VoidCallback? onSeen;

  @override
  Widget build(BuildContext context) {
    if (doubts.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final tone = VinabikeThemeRoles.of(context).warning;
    final text = theme.textTheme.bodySmall
        ?.copyWith(color: tone.onContainer, height: 1.35);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      decoration: BoxDecoration(
        color: tone.container,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Por revisar',
                    style: text?.copyWith(fontWeight: FontWeight.w700)),
                for (final doubt in doubts)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(doubt, style: text),
                  ),
              ],
            ),
          ),
          if (onSeen != null)
            TextButton(
              key: seenKey,
              onPressed: onSeen,
              style: TextButton.styleFrom(
                foregroundColor: tone.onContainer,
                minimumSize: const Size(48, 40),
              ),
              child: const Text('Listo'),
            ),
        ],
      ),
    );
  }
}

/// La lectura automática de la ficha, dentro del editor del producto: se pide
/// al lado del nombre, se ve en qué va y qué no calzó. Si la tienda no la usa,
/// quedan sólo el nombre y [trailing].
class ProductSheetReadingBar extends StatefulWidget {
  const ProductSheetReadingBar({
    super.key,
    required this.productId,
    required this.onRead,
    required this.title,
    this.trailing,
    this.enabled = true,
    this.status = readProductSheetReading,
    this.ask = askProductSheetReading,
    this.markSeen = markProductSheetDoubtsSeen,
    this.every = const Duration(seconds: 3),
  });

  static const Key readKey = Key('product-sheet-read');

  /// Bajo este ancho las acciones van debajo del nombre.
  static const double besideMinWidth = 560;

  final String productId;
  final Widget title;
  final Widget? trailing;

  /// Terminó y llenó datos: el editor los toma.
  final Future<void> Function(ProductSheetReading reading) onRead;
  final bool enabled;
  final Future<ProductSheetReading?> Function(String productId) status;
  final Future<ProductSheetReading?> Function(String productId) ask;
  final Future<void> Function(String productId) markSeen;
  final Duration every;

  @override
  State<ProductSheetReadingBar> createState() => _ProductSheetReadingBarState();
}

class _ProductSheetReadingBarState extends State<ProductSheetReadingBar> {
  ProductSheetReading? _reading;
  Timer? _next;
  bool _asked = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_follow(widget.status));
  }

  @override
  void didUpdateWidget(covariant ProductSheetReadingBar old) {
    super.didUpdateWidget(old);
    if (old.productId != widget.productId) {
      _next?.cancel();
      _reading = null;
      _asked = false;
      unawaited(_follow(widget.status));
    }
  }

  @override
  void dispose() {
    _next?.cancel();
    super.dispose();
  }

  Future<void> _follow(
      Future<ProductSheetReading?> Function(String productId) call) async {
    final product = widget.productId;
    final wasRunning = _asked || (_reading?.running ?? false);
    try {
      final reading = await call(product);
      if (!mounted || product != widget.productId) return;
      setState(() {
        _reading = reading;
        _failed = false;
      });
      if (reading?.running ?? false) {
        _next = Timer(widget.every, () => _follow(widget.status));
      } else if (wasRunning && (reading?.written ?? 0) > 0) {
        await widget.onRead(reading!);
      }
    } catch (error) {
      debugPrint('product sheet reading: $error');
      if (!mounted || product != widget.productId) return;
      setState(() => _failed = _asked);
    }
  }

  void _ask() {
    setState(() {
      _asked = true;
      _failed = false;
    });
    unawaited(_follow(widget.ask));
  }

  void _seen() {
    final reading = _reading;
    if (reading == null) return;
    setState(() => _reading =
        ProductSheetReading(state: reading.state, written: reading.written));
    unawaited(widget.markSeen(widget.productId).catchError((Object error) {
      debugPrint('product sheet doubts: $error');
    }));
  }

  @override
  Widget build(BuildContext context) {
    final reading = _reading;
    final theme = Theme.of(context);
    final running = reading?.running ?? false;
    final said = _failed || reading?.state == 'failed'
        ? 'No se pudo leer'
        : running || !_asked
            ? null
            : switch (reading?.written ?? 0) {
                0 => 'Sin datos nuevos',
                1 => '1 dato leído',
                final n => '$n datos leídos',
              };
    final actions = <Widget>[
      if (said != null)
        Text(
          said,
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      if (reading != null)
        VbButton(
          key: ProductSheetReadingBar.readKey,
          label: running ? 'Leyendo…' : 'Leer ficha',
          icon: Icons.document_scanner_outlined,
          variant: VbButtonVariant.secondary,
          busy: running,
          onPressed: widget.enabled ? _ask : null,
        ),
      if (widget.trailing != null) widget.trailing!,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(builder: (context, constraints) {
          final beside =
              constraints.maxWidth >= ProductSheetReadingBar.besideMinWidth;
          // En el teléfono el botón va primero y lo que dice, después.
          final row = Wrap(
            spacing: 10,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: beside || said == null
                ? actions
                : [...actions.skip(1), actions.first],
          );
          return beside
              ? Row(children: [
                  Expanded(child: widget.title),
                  const SizedBox(width: 16),
                  row,
                ])
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    widget.title,
                    if (actions.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      row,
                    ],
                  ],
                );
        }),
        if (reading != null && reading.doubts.isNotEmpty) ...[
          const SizedBox(height: 12),
          ProductSheetDoubts(doubts: reading.doubts, onSeen: _seen),
        ],
      ],
    );
  }
}
