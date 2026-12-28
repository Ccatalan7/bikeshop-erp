import 'package:flutter/widgets.dart';

import '../../../shared/services/tenant_service.dart';
import '../../website/catalog/catalog_web_models.dart';
import '../../website/catalog/catalog_web_service.dart';

/// Qué le falta a un producto para tener página en la tienda, con el código de
/// la regla. Nulo si la tiene.
typedef ProductStoreBlockReader = Future<String?> Function(String productId);

Future<String?> readProductStoreBlock(String productId) async {
  final tenantId = await TenantService().getTenantId();
  if (tenantId == null) throw StateError('sin taller');
  return CatalogWebService()
      .loadWebBlock(tenantId: tenantId, productId: productId);
}

enum ProductStorePresence {
  loading,

  /// No se pudo preguntar: sólo se sabe si «Publicado» está encendido.
  unread,

  /// Tiene página, también si está agotado.
  shown,

  /// «Publicado» apagado, inactivo o del taller.
  off,

  /// Encendido, pero la tienda no lo muestra.
  blocked,
}

class ProductStoreState {
  const ProductStoreState(this.presence, [this.block]);

  ProductStoreState.of(String? block)
      : this(
          switch (block) {
            null => ProductStorePresence.shown,
            'web_off' ||
            'inactive' ||
            'workshop_consumable' =>
              ProductStorePresence.off,
            _ => ProductStorePresence.blocked,
          },
          block,
        );

  final ProductStorePresence presence;
  final String? block;

  /// «falta foto», para seguir una frase.
  String get reason => _lower(CatalogReasons.block(block));

  /// «sin foto», para una etiqueta.
  String get shortReason => _lower(CatalogReasons.blockShort(block ?? ''));

  static String _lower(String text) =>
      text.isEmpty ? text : text[0].toLowerCase() + text.substring(1);
}

/// En qué está un producto en la tienda, como lo decide la base: la misma regla
/// de «Catálogo» y de la tienda. El interruptor «Publicado» solo no alcanza: el
/// 2026-12-28 había 215 encendidos sin página, por falta de foto o por un precio
/// bajo el costo, y su ficha ofrecía un enlace que no existe.
class ProductStoreStateBuilder extends StatefulWidget {
  const ProductStoreStateBuilder({
    super.key,
    required this.productId,
    required this.builder,
    this.version,
    this.read = readProductStoreBlock,
  });

  /// Nulo si todavía no se guarda o no está publicado: no hay qué preguntar.
  final String? productId;

  /// Cambia cuando el producto se guardó: se vuelve a preguntar.
  final Object? version;
  final ProductStoreBlockReader read;
  final Widget Function(BuildContext context, ProductStoreState store) builder;

  @override
  State<ProductStoreStateBuilder> createState() =>
      _ProductStoreStateBuilderState();
}

class _ProductStoreStateBuilderState extends State<ProductStoreStateBuilder> {
  ProductStoreState _store = const ProductStoreState(ProductStorePresence.off);
  int _asked = 0;

  @override
  void initState() {
    super.initState();
    _ask();
  }

  @override
  void didUpdateWidget(ProductStoreStateBuilder old) {
    super.didUpdateWidget(old);
    if (old.productId != widget.productId || old.version != widget.version) {
      _ask();
    }
  }

  Future<void> _ask() async {
    final turn = ++_asked;
    final id = widget.productId;
    if (id == null) {
      _store = const ProductStoreState(ProductStorePresence.off);
      return;
    }
    _store = const ProductStoreState(ProductStorePresence.loading);
    ProductStoreState answer;
    try {
      answer = ProductStoreState.of(await widget.read(id));
    } catch (error) {
      debugPrint('store state not read: $error');
      answer = const ProductStoreState(ProductStorePresence.unread);
    }
    if (mounted && turn == _asked) setState(() => _store = answer);
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _store);
}
