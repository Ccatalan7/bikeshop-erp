import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_public_core/public_store/models/public_product_spec_sheet.dart';

/// La ficha técnica de un producto para quien atiende: lo que decide si calza,
/// también cuando falta, y lo demás. La arma `product_sheet_v1` con el mismo
/// lector y las mismas palabras que la tienda.
class ProductSheet {
  const ProductSheet({this.familyName, this.rows = const []});

  factory ProductSheet.fromJson(Object? json) {
    final map = json is Map ? json : const {};
    return ProductSheet(
      familyName: map['family_name']?.toString(),
      rows: [
        for (final row in (map['rows'] as List?) ?? const [])
          PublicProductSpecRow.fromJson(Map<String, dynamic>.from(row as Map)),
      ],
    );
  }

  final String? familyName;
  final List<PublicProductSpecRow> rows;

  /// Lo que decide, en su orden. Un valor vacío es un dato que falta.
  List<PublicProductSpecRow> get deciding =>
      rows.where((row) => row.highlightRank != null).toList()
        ..sort((a, b) => a.highlightRank!.compareTo(b.highlightRank!));

  List<PublicProductSpecRow> get others =>
      rows.where((row) => row.highlightRank == null).toList();

  int get missing => deciding.where((row) => row.value.isEmpty).length;
}

typedef ProductSheetReader = Future<ProductSheet> Function(String productId);

Future<ProductSheet> readProductSheet(String productId) async =>
    ProductSheet.fromJson(await Supabase.instance.client
        .rpc('product_sheet_v1', params: {'p_product_id': productId}));
