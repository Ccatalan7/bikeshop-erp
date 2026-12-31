import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../shared/models/product.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../models/job_glance.dart' show jobLineName;
import '../models/job_next_step.dart' show jobStepMoney;
import '../services/job_lines_editor.dart';
import 'job_page_text.dart';

/// «Agregar»: se abre ahí mismo, busca en el catálogo mientras se escribe y
/// agrega con un toque. Queda abierto para agregar otra cosa.
class JobPageAdd extends StatefulWidget {
  const JobPageAdd({
    super.key,
    required this.inset,
    required this.wide,
    required this.search,
    required this.onProduct,
    required this.onText,
    required this.onClose,
    this.seed = '',
    this.onlyParts = false,
  });

  final double inset;
  final bool wide;
  final Future<List<Product>> Function(String text) search;
  final ValueChanged<Product> onProduct;

  /// Lo que no está en el catálogo se agrega como se escribió.
  final ValueChanged<String> onText;
  final VoidCallback onClose;

  /// Lo que se busca apenas se abre.
  final String seed;

  /// Una venta: sin servicios ni texto libre.
  final bool onlyParts;

  @override
  State<JobPageAdd> createState() => _JobPageAddState();
}

class _JobPageAddState extends State<JobPageAdd> {
  late final _text = TextEditingController(text: widget.seed);
  final _focus = FocusNode();
  Timer? _pause;

  /// Lo que se encontró para [_asked]. Nulo mientras no llega.
  List<Product>? _found;
  String _asked = '';
  bool _hasFailed = false;

  @override
  void initState() {
    super.initState();
    if (_written.length >= 2) unawaited(_search());
  }

  @override
  void dispose() {
    _pause?.cancel();
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  String get _written => _text.text.trim();

  void _onText(String _) {
    _pause?.cancel();
    setState(() {
      if (_written.length < 2) _found = null;
      _hasFailed = false;
    });
    if (_written.length < 2) return;
    _pause = Timer(const Duration(milliseconds: 250), _search);
  }

  Future<void> _search() async {
    final text = _written;
    List<Product>? found;
    try {
      found = await widget.search(text);
    } catch (error) {
      debugPrint('[JobPageAdd] search: $error');
    }
    // Mientras tanto siguió escribiendo: vale la búsqueda que viene.
    if (!mounted || text != _written) return;
    setState(() {
      _found = found;
      _asked = text;
      _hasFailed = found == null;
    });
  }

  /// «Enter». La pistola manda el código y el «Enter» juntos, antes de que se
  /// busque: lo que tiene ese código se agrega solo. Lo demás, si ya se veía y no
  /// hay otra cosa.
  Future<void> _submit() async {
    _focus.requestFocus();
    final text = _written;
    if (text.length < 2) return;
    final isSeen = _found != null && _asked == text;
    if (!isSeen) {
      _pause?.cancel();
      await _search();
    }
    if (!mounted || text != _written || text != _asked) return;
    final found = _found ?? const <Product>[];
    final coded = found.where((product) => product.matchesCode(text));
    if (coded.length == 1) {
      _choose(coded.single);
    } else if (isSeen && found.length == 1) {
      _choose(found.single);
    }
  }

  void _choose(Product product) {
    widget.onProduct(product);
    _text.clear();
    setState(() => _found = null);
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final style = jobPageStrong(context)
        ?.copyWith(fontSize: 16, fontWeight: FontWeight.w400);
    OutlineInputBorder border(double width) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: scheme.primary, width: width),
        );
    final found = _found ?? const <Product>[];
    final hasWords = _written.length >= 2;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): widget.onClose,
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(widget.inset, 8, widget.inset, 8),
            child: TextField(
              key: const ValueKey('job-page-search'),
              controller: _text,
              focusNode: _focus,
              autofocus: true,
              style: style,
              textInputAction: TextInputAction.search,
              textCapitalization: TextCapitalization.sentences,
              // En el teléfono sube hasta dejar ver lo que encuentra.
              scrollPadding: EdgeInsets.only(bottom: widget.wide ? 80 : 280),
              onChanged: _onText,
              onSubmitted: (_) => unawaited(_submit()),
              decoration: InputDecoration(
                isDense: true,
                filled: true,
                fillColor: scheme.surface,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                constraints: const BoxConstraints(minHeight: 48),
                hintText: widget.onlyParts
                    ? 'Producto del catálogo'
                    : 'Servicio, repuesto o texto libre',
                hintStyle: style?.copyWith(color: scheme.onSurfaceVariant),
                border: border(1),
                enabledBorder: border(1),
                focusedBorder: border(1.6),
                suffixIcon: IconButton(
                  key: const ValueKey('job-page-search-close'),
                  tooltip: 'Cerrar',
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: widget.onClose,
                ),
              ),
            ),
          ),
          for (final (at, product) in found.indexed) ...[
            if (at > 0) _rule(context),
            _product(context, product),
          ],
          if (found.isNotEmpty && !widget.onlyParts) _rule(context),
          if (hasWords && _hasFailed)
            JobPageRow(
              key: const ValueKey('job-page-search-again'),
              inset: widget.inset,
              wide: widget.wide,
              name: 'No se pudo buscar',
              detail: TextSpan(
                text: 'Reintentar',
                style: TextStyle(
                    color: scheme.primary, fontWeight: FontWeight.w600),
              ),
              onTap: _search,
            )
          else if (hasWords && widget.onlyParts && _found?.isEmpty == true)
            JobPageRow(
              inset: widget.inset,
              wide: widget.wide,
              name: 'No está en el catálogo',
            ),
          if (hasWords && !widget.onlyParts)
            JobPageRow(
              key: const ValueKey('job-page-add-text'),
              inset: widget.inset,
              wide: widget.wide,
              name: '«$_written»',
              adds: true,
              detail: TextSpan(
                  text: _found?.isEmpty == true
                      ? 'No está en el catálogo · texto libre'
                      : 'Texto libre'),
              onTap: () => widget.onText(_written),
            ),
        ],
      ),
    );
  }

  Widget _rule(BuildContext context) => Divider(
        height: 1,
        indent: widget.inset,
        endIndent: widget.inset,
        color: VinabikeThemeRoles.of(context).hairline,
      );

  Widget _product(BuildContext context, Product product) {
    final there = product.availableStockQuantity;
    final counts = product.tracksInventory;
    return JobPageRow(
      key: ValueKey('job-page-found-${product.id}'),
      inset: widget.inset,
      wide: widget.wide,
      name: jobLineName(product.name),
      adds: true,
      detail: TextSpan(
        text: product.isService
            ? 'Servicio'
            : !counts
                ? 'Repuesto'
                : there > 0
                    ? '$there en stock'
                    : 'Sin stock',
        style: counts && there <= 0
            ? TextStyle(
                color: jobPageWarnInk(context), fontWeight: FontWeight.w700)
            : null,
      ),
      amount: jobStepMoney(product.price),
      onTap: () => _choose(product),
    );
  }
}

/// Lo que acaba de pasar, con «Deshacer» a la mano.
class JobPageNotice extends StatelessWidget {
  const JobPageNotice(this.notice, {super.key});

  final JobLinesNotice notice;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      liveRegion: true,
      container: true,
      child: Material(
        key: const ValueKey('job-page-notice'),
        color: scheme.inverseSurface,
        elevation: 6,
        borderRadius: BorderRadius.circular(12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Row(children: [
            const SizedBox(width: 16),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  notice.text,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(fontSize: 15, color: scheme.onInverseSurface),
                ),
              ),
            ),
            if (notice.action case final action?)
              TextButton(
                key: const ValueKey('job-page-notice-action'),
                onPressed: notice.onAction,
                style: TextButton.styleFrom(
                  // La de los avisos de la app: sobre ese fondo, la del tema
                  // invertida no se lee en oscuro.
                  foregroundColor: theme.snackBarTheme.actionTextColor ??
                      scheme.onInverseSurface,
                  minimumSize: const Size(72, 48),
                  textStyle: theme.textTheme.bodyMedium
                      ?.copyWith(fontSize: 15, fontWeight: FontWeight.w700),
                ),
                child: Text(action),
              )
            else
              const SizedBox(width: 16),
            const SizedBox(width: 4),
          ]),
        ),
      ),
    );
  }
}
