import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/supplier_box.dart';

/// Lo que dice el papel que viene en la caja.
typedef SupplierBoxPaper = ({String? number, DateTime on, int total});

/// Lee la caja de un pedido y la ingresa (20261218020000, 20261218021000).
class SupplierBoxService {
  SupplierBoxService({SupabaseClient? client}) : _client = client;

  final SupabaseClient? _client;

  SupabaseClient get _supabase => _client ?? Supabase.instance.client;

  /// Sube con cada caja que entra: «Hoy» y las compras se leen de nuevo.
  static final ValueNotifier<int> changes = ValueNotifier<int>(0);

  Future<SupplierBox> box(String orderId) async =>
      SupplierBox.fromMap(await _supabase.rpc<Object?>(
        'supplier_order_box_v1',
        params: {'p_order_id': orderId},
      ));

  /// Las que ya están en el taller sin ingresar, y lo que viene en camino.
  Future<SupplierBoxes> waiting() async {
    final raw = await _supabase.rpc<Object?>('supplier_orders_in_transit_v1');
    return (
      here: SupplierBoxArrived.listFrom(raw),
      coming: SupplierBoxComing.listFrom(raw),
    );
  }

  /// Los productos del catálogo que calzan con esas palabras.
  Future<List<SupplierBoxProduct>> products(String text) async =>
      SupplierBoxProduct.listFrom(await _supabase.rpc<Object?>(
        'supplier_box_products_v1',
        params: {'p_text': text},
      ));

  /// Dice qué trae cada paquete de una línea (`supplier_order_pack_v1`,
  /// 20261228220000). La próxima compra de esa variante ya lo trae.
  Future<void> pack(String lineId, List<SupplierPackPart> parts) =>
      _supabase.rpc<void>('supplier_order_pack_v1', params: {
        'p_line_id': lineId,
        'p_parts': [for (final part in parts) part.toMap()],
      });

  /// Los trabajos que esperaban algo de lo que llegó en esa compra.
  Future<List<SupplierBoxJob>> jobs(String purchaseId) async =>
      SupplierBoxJob.listFrom(await _supabase.rpc<Object?>(
        'supplier_box_jobs_v1',
        params: {'p_purchase_id': purchaseId},
      ));

  /// La ingresa entera o nada. Un pedido entra una vez: el segundo envío recibe
  /// la compra que ya existe.
  Future<SupplierBoxEntered> receive({
    required String orderId,
    required List<SupplierBoxCheck> lines,
    required SupplierBoxPaper paper,
  }) async {
    final entered = SupplierBoxEntered.fromMap(await _supabase.rpc<Object?>(
      'supplier_order_receive_v1',
      params: {
        'p_order_id': orderId,
        'p_lines': [for (final line in lines) line.toMap()],
        'p_document': {
          if (paper.number case final number?) 'number': number,
          'on': paper.on.toIso8601String().substring(0, 10),
          'total': paper.total,
        },
      },
    ));
    changes.value++;
    return entered;
  }
}
