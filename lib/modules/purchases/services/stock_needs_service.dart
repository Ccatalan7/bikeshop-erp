import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:flutter/foundation.dart';
import '../../../shared/services/tenant_table_changes.dart';
import '../../../shared/services/tenant_broadcast_channel.dart';
import '../models/part_grade.dart';
import '../models/purchase_card.dart';
import '../models/stock_cart.dart';
import '../models/stock_forecast.dart';
import '../models/stock_need.dart';
import '../models/stock_offer.dart';

/// Lee y decide lo que no puede faltar (20261216190000 y 20261216193000).
/// Ajustar un stock va por el comando de siempre del inventario.
class StockNeedsService {
  StockNeedsService({SupabaseClient? client}) : _client = client;

  final SupabaseClient? _client;

  SupabaseClient get _supabase => _client ?? Supabase.instance.client;

  Future<StockNeeds> load() async {
    final needs = StockNeeds.fromMap(await _supabase.rpc('stock_needs_v1'));
    if (needs == null) throw const FormatException('stock_needs_v1 sin lista');
    return needs;
  }

  /// Lo que falta y cada proveedor también vende, para el pedido que le sale.
  Future<List<StockOffer>> offers() async {
    final data = await _supabase.rpc('stock_order_offers_v1');
    return [
      if (data is List)
        for (final entry in data)
          if (StockOffer.fromMap(entry) case final offer?) offer,
    ];
  }

  Future<StockForecast> detail(String key) async {
    final data =
        await _supabase.rpc('stock_need_detail_v1', params: {'p_key': key});
    if (data is! Map || data['key'] != key || data['weeks'] is! List) {
      throw const FormatException('stock_need_detail_v1 sin detalle');
    }
    return StockForecast.fromMap(data);
  }

  Future<StockEvents> events() async {
    final data = await _supabase.rpc('stock_events_v1');
    if (data is! Map || data['events'] is! List) {
      throw const FormatException('stock_events_v1 sin eventos');
    }
    return StockEvents.fromMap(data);
  }

  Future<void> saveEvent(StockEvent event) =>
      _supabase.rpc('stock_event_save_v1', params: event.params);

  Future<void> dismissEvent(String id) =>
      _supabase.rpc('stock_event_dismiss_v1', params: {'p_id': id});

  Future<void> saveCycle(String supplierId, int everyDays, int leadDays) =>
      _supabase.rpc('stock_supplier_cycle_save_v1', params: {
        'p_supplier_id': supplierId,
        'p_every_days': everyDays,
        'p_lead_days': leadDays,
      });

  /// Sin ritmo, mínimo ni nota vuelve a lo calculado.
  Future<void> decide(
    String key, {
    StockRhythm? rhythm,
    int? minUnits,
    String? note,
  }) =>
      _supabase.rpc('stock_need_decide_v1', params: {
        'p_key': key,
        'p_rhythm': rhythm?.code,
        'p_min_units': minUnits,
        'p_note': note,
      });

  Future<void> check(String key, StockSeen seen) =>
      _supabase.rpc('stock_need_check_v1', params: {
        'p_key': key,
        'p_seen': seen.code,
      });

  /// La nota de calidad de una marca en un tipo de pieza, o de una ficha sola
  /// (20261230010000). Sin [value] vuelve a la que propuso Claude.
  Future<void> saveGrade(
    String kind, {
    String? brandId,
    String? productId,
    double? value,
    String? reason,
  }) =>
      _supabase.rpc('part_grade_save_v1', params: {
        'p_kind': kind,
        'p_brand_id': brandId,
        'p_product_id': productId,
        'p_grade': value,
        'p_reason': reason,
      });

  /// Cómo se elige una cosa que se compra en AliExpress (20270102100000).
  Future<PurchaseCard> card(String key) async =>
      _card(await _supabase.rpc('purchase_card_v1', params: {'p_key': key}));

  /// Lo que alguien decide de una opción. Devuelve la ficha como queda.
  Future<PurchaseCard> sayOption(
          String key, PurchaseOption option, PurchaseSay say) async =>
      _card(await _supabase.rpc('purchase_option_say_v1', params: {
        'p_key': key,
        'p_item_id': option.itemId,
        'p_sku_id': option.skuId,
        'p_rule': say.code,
      }));

  Future<PurchaseCard> retireLesson(String key, String id) async =>
      _card(await _supabase.rpc('purchase_lesson_retire_v1',
          params: {'p_id': id, 'p_key': key}));

  PurchaseCard _card(Object? data) =>
      PurchaseCard.fromMap(data) ??
      (throw const FormatException('purchase_card_v1 sin ficha'));

  /// Cómo le ha ido a esa marca, o a esa ficha, en los trabajos.
  Future<PartGradeRecord?> gradeRecord(
    String kind, {
    String? brandId,
    String? productId,
  }) async =>
      PartGradeRecord.fromMap(
        await _supabase.rpc('part_grade_record_v1', params: {
          'p_kind': kind,
          'p_brand_id': brandId,
          'p_product_id': productId,
        }),
      );

  /// El aviso del taller invalida los datos, no transporta la línea.
  Future<AsyncCallback> watchCart(String tenantId, VoidCallback refresh) async {
    final listener = await TenantTableChanges.instance.listen(
      client: _supabase,
      tenantId: tenantId,
      table: 'stock_cart_lines',
      readRows: false,
      onChange: (_) => refresh(),
      onReload: refresh,
    );
    return () async {
      await listener.unsubscribe();
    };
  }

  /// Sólo se escucha si un borrador todavía depende del envío. El tema ya
  /// lo comparte la bandeja y el evento no trae el cuerpo del mensaje.
  Future<AsyncCallback> watchDrafts(
      String tenantId, ValueChanged<String?> sent) async {
    final chat = await TenantBroadcastHub.instance.listen(
      client: _supabase,
      topic: messagingTopic(tenantId),
      onEvent: (event) {
        if (event['table'] == 'messages' &&
            event['operation'] == 'insert' &&
            event['conversation_id'] is String) {
          sent(event['conversation_id'] as String);
        }
      },
      onStatus: (status, _) {
        if (status == TenantBroadcastStatus.subscribed) sent(null);
      },
    );
    return chat.cancel;
  }

  Future<StockCartSave> saveCart(StockCartLine line) async {
    final result = await _supabase.rpc('stock_cart_save_v1', params: {
      'p_line': line.payload,
      'p_revision': line.revision,
    });
    if (result is! Map || result['ok'] is! bool) {
      throw const FormatException('stock_cart_save_v1 sin resultado');
    }
    final saved = result['line'];
    return (
      ok: result['ok'] as bool,
      line: saved is Map ? StockCartLine.fromMap(saved) : null
    );
  }

  /// Olvida lo decidido de una necesidad: vuelve a lo que propone la lista, a su
  /// proveedor. Sacarla con cero sería decidir que no se pide.
  Future<StockCartSave> releaseCart(StockCartLine line) async {
    final result = await _supabase.rpc('stock_cart_release_v1', params: {
      'p_need_key': line.needKey,
      'p_revision': line.revision,
    });
    if (result is! Map || result['ok'] is! bool) {
      throw const FormatException('stock_cart_release_v1 sin resultado');
    }
    final seen = result['line'];
    return (
      ok: result['ok'] as bool,
      line: seen is Map ? StockCartLine.fromMap(seen) : null
    );
  }

  Future<void> removeCart(List<StockCartLine> lines) =>
      _supabase.rpc('stock_cart_remove_v1', params: {
        'p_lines': [
          for (final line in lines) line.edit(units: 0).checked,
        ]
      });

  /// El servidor verifica la revisión de cada decisión. Una sugerencia
  /// intacta llega con revisión cero y no se convierte en línea guardada.
  Future<List<String>> ask(
    String supplierId,
    List<StockCartLine> lines, {
    String? conversationId,
  }) async {
    final ids = await _supabase.rpc('stock_cart_ask_v1', params: {
      'p_supplier_id': supplierId,
      'p_lines': [for (final line in lines) line.checked],
      'p_conversation_id': conversationId,
    });
    if (ids is! List || ids.isEmpty) {
      throw const FormatException('Pedido sin respaldo');
    }
    return [for (final id in ids) id.toString()];
  }

  /// Una persona dice si una publicación encontrada es la misma cosa. Con nulo
  /// se olvida lo que dijo (20261231238000).
  Future<void> decideFind(
      String productId, String itemId, String skuId, bool? same) async {
    final result = await _supabase.rpc('aliexpress_find_decide_v1', params: {
      'p_product_id': productId,
      'p_item_id': itemId,
      'p_sku_id': skuId,
      'p_same': same,
    });
    if (result is! Map || result['ok'] != true) {
      throw const FormatException('aliexpress_find_decide_v1 sin publicación');
    }
  }

  Future<void> cancelAsks(List<String> ids) =>
      _supabase.rpc('stock_need_ask_cancel_v1', params: {'p_ids': ids});

  /// Un pedido que no va a llegar deja de esperarse. Con [reopen], se espera de
  /// nuevo.
  Future<void> closeOrder(String orderId, {bool reopen = false}) =>
      _supabase.rpc('supplier_order_close_v1', params: {
        'p_order_id': orderId,
        'p_reason': reopen ? null : 'not_coming',
      });
}
