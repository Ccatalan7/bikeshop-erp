import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_public_core/public_store/models/public_product_spec_sheet.dart';

/// La ficha técnica de un producto para quien atiende: lo que decide si calza,
/// también cuando falta, y lo demás. La arma `product_sheet_v1` con el mismo
/// lector y las mismas palabras que la tienda.
class ProductSheet {
  const ProductSheet({this.familyName, this.rows = const [], this.reading});

  factory ProductSheet.fromJson(Object? json) {
    final map = json is Map ? json : const {};
    return ProductSheet(
      familyName: map['family_name']?.toString(),
      reading: ProductSheetReading.fromJson(map['reading']),
      rows: [
        for (final row in (map['rows'] as List?) ?? const [])
          PublicProductSpecRow.fromJson(Map<String, dynamic>.from(row as Map)),
      ],
    );
  }

  final String? familyName;
  final List<PublicProductSpecRow> rows;

  /// En qué va la lectura automática; nulo si la tienda no la usa.
  final ProductSheetReading? reading;

  /// Lo que decide, en su orden. Un valor vacío es un dato que falta.
  List<PublicProductSpecRow> get deciding =>
      rows.where((row) => row.highlightRank != null).toList()
        ..sort((a, b) => a.highlightRank!.compareTo(b.highlightRank!));

  List<PublicProductSpecRow> get others =>
      rows.where((row) => row.highlightRank == null).toList();

  int get missing => deciding.where((row) => row.value.isEmpty).length;
}

/// La lectura automática de la ficha (20261223530000): el servidor lee el
/// nombre, la descripción y la foto al crear el producto, llena lo que es
/// seguro y anota lo que no calza.
class ProductSheetReading {
  const ProductSheetReading({
    this.state,
    this.written = 0,
    this.model,
    this.doubts = const [],
  });

  static ProductSheetReading? fromJson(Object? json) => json is! Map
      ? null
      : ProductSheetReading(
          state: json['state']?.toString(),
          written: (json['written'] as num?)?.toInt() ?? 0,
          model: json['model']?.toString(),
          doubts: [
            for (final doubt in (json['doubts'] as List?) ?? const [])
              doubt.toString(),
          ],
        );

  /// `queued`, `reading`, `done`, `failed`, o nulo si nunca se leyó.
  final String? state;

  /// Cuántos datos llenó la última lectura.
  final int written;

  /// El modelo que anotó, si el producto no tenía.
  final String? model;

  /// Lo que una persona tiene que mirar: «La foto muestra un 9 velocidades».
  final List<String> doubts;

  bool get running => state == 'queued' || state == 'reading';
}

typedef ProductSheetReader = Future<ProductSheet> Function(String productId);

Future<ProductSheet> readProductSheet(String productId) async =>
    ProductSheet.fromJson(await Supabase.instance.client
        .rpc('product_sheet_v1', params: {'p_product_id': productId}));

/// Pide leer la ficha ahora. Devuelve en qué quedó.
Future<ProductSheetReading?> askProductSheetReading(String productId) async =>
    ProductSheetReading.fromJson(await Supabase.instance.client
        .rpc('product_sheet_read_ask_v1', params: {'p_product_id': productId}));

Future<ProductSheetReading?> readProductSheetReading(String productId) async =>
    ProductSheetReading.fromJson(await Supabase.instance.client.rpc(
        'product_sheet_read_status_v1',
        params: {'p_product_id': productId}));

/// Alguien ya miró lo que no calzaba; con [seen] en falso vuelve a la lista.
Future<void> markProductSheetDoubtsSeen(String productId, {bool seen = true}) =>
    Supabase.instance.client.rpc('product_sheet_doubts_seen_v1',
        params: {'p_product_id': productId, 'p_seen': seen});

/// Un producto de la bodega con algo que no calza con su foto o su nombre.
class ProductToLookAt {
  const ProductToLookAt({
    required this.id,
    required this.name,
    this.sku,
    this.stock = 0,
    this.image,
    this.place = '',
    this.doubts = const [],
  });

  factory ProductToLookAt.fromJson(Map<String, dynamic> json) =>
      ProductToLookAt(
        id: json['id'].toString(),
        name: json['name']?.toString().replaceAll(RegExp(r'\s+'), ' ').trim() ??
            '',
        sku: json['sku']?.toString(),
        stock: (json['stock'] as num?)?.toInt() ?? 0,
        image: json['image']?.toString(),
        place: json['place']?.toString() ?? '',
        doubts: [
          for (final doubt in (json['doubts'] as List?) ?? const [])
            doubt.toString(),
        ],
      );

  final String id;
  final String name;
  final String? sku;
  final int stock;
  final String? image;

  /// Dónde se busca: «Frenos», «Ruedas».
  final String place;
  final List<String> doubts;
}

/// Lo que hay que mirar en la bodega, por lugar (20261223580000).
Future<List<ProductToLookAt>> readProductsToLookAt() async => [
      for (final row in await Supabase.instance.client
          .rpc('product_sheet_doubts_v1') as List)
        ProductToLookAt.fromJson(Map<String, dynamic>.from(row as Map)),
    ];
