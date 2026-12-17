import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import '../models/shop_manual.dart';

/// Lee el manual del taller y guarda lo que una persona decide de cada regla
/// (20261216130000, 20261217234000).
class ShopManualService {
  ShopManualService({SupabaseClient? client}) : _client = client;

  final SupabaseClient? _client;

  SupabaseClient get _supabase => _client ?? Supabase.instance.client;

  /// Sube con cada decisión: «Hoy» y la pantalla del manual pueden estar a la
  /// vista a la vez y dicen lo mismo.
  static final ValueNotifier<int> changes = ValueNotifier<int>(0);

  /// La llave de un guardado: se saca una vez y vale para todos sus intentos.
  static String newOperationKey() => const Uuid().v4();

  /// El manual entero; con [query], lo que responde esa frase, en orden.
  Future<ShopManual> load({String query = ''}) async {
    final asked = query.trim();
    final manual = ShopManual.fromMap(await _supabase.rpc(
      'shop_manual_v1',
      params: {'p_query': asked.isEmpty ? null : asked},
    ));
    if (manual == null) {
      throw const FormatException('shop_manual_v1 sin reglas');
    }
    return manual;
  }

  /// «Así es».
  Future<ShopManualEntry> confirm(String id) => _review(id, 'confirm');

  /// Sale del manual. [restore] la devuelve.
  Future<ShopManualEntry> retire(String id) => _review(id, 'retire');
  Future<ShopManualEntry> restore(String id) => _review(id, 'restore');

  Future<ShopManualEntry> _review(String id, String decision) async {
    final saved = _entry(await _supabase.rpc(
      'review_shop_manual_entry_v1',
      params: {'p_id': id, 'p_decision': decision},
    ));
    changes.value++;
    return saved;
  }

  /// Agrega una regla o, con [replaces], la corrige: la anterior queda
  /// guardada y deja de mostrarse. Lo que no viene en la corrección se conserva.
  Future<ShopManualEntry> save({
    required String operationKey,
    String? replaces,
    ShopManualArea? area,
    String? title,
    String? body,
    String? why,
  }) async {
    final saved = _entry(await _supabase.rpc(
      'save_shop_manual_entry_v1',
      params: {
        'p_entry': {
          if (area != null) 'area': area.code,
          if (title != null) 'title': title.trim(),
          if (body != null) 'body': body.trim(),
          if (why != null) 'why': why.trim(),
        },
        'p_replaces': replaces,
        'p_operation_key': operationKey,
      },
    ));
    changes.value++;
    return saved;
  }

  /// La respuesta entra al manual como se dijo.
  Future<void> answer(String questionId, String answer) async {
    await _supabase.rpc('answer_shop_manual_question_v1', params: {
      'p_id': questionId,
      'p_answer': answer.trim(),
    });
    changes.value++;
  }

  /// No corresponde: la pregunta no vuelve. [reopen] la devuelve.
  Future<void> drop(String questionId) async {
    await _supabase.rpc('answer_shop_manual_question_v1', params: {
      'p_id': questionId,
      'p_answer': null,
    });
    changes.value++;
  }

  Future<void> reopen(String questionId) async {
    await _supabase.rpc(
      'reopen_shop_manual_question_v1',
      params: {'p_id': questionId},
    );
    changes.value++;
  }

  /// «Otra»: queda para otro día, sin decidir.
  Future<void> skip(String id) =>
      _supabase.rpc('skip_shop_manual_v1', params: {'p_id': id});

  /// Ya la decidieron en otro equipo: se lee de nuevo y no es una falla.
  static bool isGone(Object error) =>
      error is PostgrestException && error.code == 'P0002';

  static ShopManualEntry _entry(Object? raw) {
    final entry = ShopManualEntry.fromMap(raw);
    if (entry == null) throw const FormatException('el manual sin la regla');
    return entry;
  }
}
