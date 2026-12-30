import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/shop_computer.dart';

/// Lo que el teléfono de cada uno le dice a la base (20261231090000) y a la función
/// `shift-session`, con su propia sesión.
abstract class PhoneSignInGateway {
  /// De quién es la sesión de este teléfono.
  String? get userId;

  /// Lo que espera ahora a esta persona; si no hay nada, el pedido [id] como quedó.
  Future<PhoneSignIn?> waiting([String? id]);

  /// «No fui yo.»
  Future<void> refuse(String id);

  /// `approved`, `number`, `proof`, `expired` o `no_key`: ya entra con otro teléfono.
  Future<String> answer({
    required String id,
    required int number,
    required String phone,
    required Map<String, String> proof,
  });

  Future<ShopDevices> devices();

  /// Encender o apagar el cambio de turno en todo el taller.
  Future<void> turn({required bool on});
  Future<void> removePhone(String id);
  Future<void> removeDesk(String id);
  Future<void> renameDesk(String id, String name);
}

class SupabasePhoneSignInGateway implements PhoneSignInGateway {
  const SupabasePhoneSignInGateway();

  SupabaseClient get _client => Supabase.instance.client;

  @override
  String? get userId => _client.auth.currentUser?.id;

  @override
  Future<PhoneSignIn?> waiting([String? id]) async {
    final answer = await _client
        .rpc<Map<String, dynamic>?>('shop_sign_in_v1', params: {'p_id': id});
    return answer == null ? null : PhoneSignIn.fromJson(answer);
  }

  @override
  Future<void> refuse(String id) =>
      _client.rpc<void>('shop_sign_in_refuse_v1', params: {'p_id': id});

  @override
  Future<String> answer({
    required String id,
    required int number,
    required String phone,
    required Map<String, String> proof,
  }) async {
    final answer = await _client.functions.invoke('shift-session', body: {
      'action': 'answer',
      'id': id,
      'number': number,
      'phone': phone,
      'proof': proof,
    });
    final data = answer.data;
    return (data is Map ? data['result'] as String? : null) ?? 'expired';
  }

  @override
  Future<ShopDevices> devices() async => ShopDevices.fromJson(
      await _client.rpc<Map<String, dynamic>>('shop_computers_v1'));

  @override
  Future<void> turn({required bool on}) =>
      _client.rpc<void>('shift_session_set_mode_v1',
          params: {'p_mode': on ? 'on' : 'off'});

  @override
  Future<void> removePhone(String id) =>
      _client.rpc<void>('person_phone_key_remove_v1', params: {'p_id': id});

  @override
  Future<void> removeDesk(String id) =>
      _client.rpc<void>('shop_computer_remove_v1', params: {'p_id': id});

  @override
  Future<void> renameDesk(String id, String name) => _client
      .rpc<void>('shop_computer_name_v1', params: {'p_id': id, 'p_name': name});
}
