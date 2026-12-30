import 'package:supabase_flutter/supabase_flutter.dart';

import '../../hr/models/staff_clock.dart';
import '../models/shop_computer.dart';

/// Quién es este computador: el número de la instalación y su secreto.
typedef ShopComputerKey = ({String key, String secret});

/// Lo que contestó pedir una entrada.
sealed class ShopAsk {
  const ShopAsk();
}

class ShopAsked extends ShopAsk {
  const ShopAsked({required this.id, required this.number});
  final String id;

  /// El que hay que tocar en el teléfono.
  final int number;
}

/// No se le puede pedir: `no_account`, `refused` («No fui yo» hace poco) o `too_many`.
class ShopAskRefused extends ShopAsk {
  const ShopAskRefused(this.why);
  final String why;
}

/// La base no lo aceptó: hay que confirmarse de otra forma.
class ShopNotConfirmed implements Exception {
  const ShopNotConfirmed();
}

/// Este equipo ya no es del taller, o el cambio de cuenta está apagado.
class ShopComputerUnknown implements Exception {
  const ShopComputerUnknown();
}

/// Lo que el computador le dice a la base (20261231090000) y a la función
/// `shift-session`. Lo del teléfono está en `PhoneSignInGateway`.
abstract class ShopComputerGateway {
  /// Con [secret], vale sin ninguna sesión abierta.
  Future<ShopComputer> read(String key, String? secret);
  Future<ShopComputer> add(String key, String name, String secretHash);

  Future<ShopAsk> ask(ShopComputerKey computer,
      {required String userId, required String claimHash, bool confirm});
  Future<ShopAskState> state(ShopComputerKey computer, String id);

  /// Cobra lo que confirmó el teléfono: un ingreso de un solo uso. Nulo si no había nada
  /// que cobrar.
  Future<String?> claim(ShopComputerKey computer,
      {required String id, required String claim});
  Future<String?> email(ShopComputerKey computer, String userId);

  Future<ShopComputer> entered(ShopComputerKey computer, ShopEntry how,
      {String? signInId});
  Future<ShopComputer> confirmed(ShopComputerKey computer,
      {required String id, required String claim});
  Future<({ClockMark mark, ShopComputer computer})> mark(
      ShopComputerKey computer, String employeeId,
      {required bool leaving, DateTime? leftAt});
  Future<ShopComputer> close(ShopComputerKey computer);
  Future<ShopComputer> out(ShopComputerKey computer, String userId);
}

class SupabaseShopComputerGateway implements ShopComputerGateway {
  const SupabaseShopComputerGateway([this._given]);

  final SupabaseClient? _given;
  SupabaseClient get _client => _given ?? Supabase.instance.client;

  Future<Map<String, dynamic>> _call(
      String name, Map<String, dynamic> params) async {
    try {
      final answer = await _client.rpc<dynamic>(name, params: params);
      return Map<String, dynamic>.from(answer as Map);
    } on PostgrestException catch (error) {
      throw switch (error.message) {
        'shop_computer_unknown' => const ShopComputerUnknown(),
        'shop_computer_not_confirmed' ||
        'shop_computer_session' =>
          const ShopNotConfirmed(),
        _ => error,
      };
    }
  }

  static Map<String, dynamic> _as(ShopComputerKey computer) =>
      {'p_key': computer.key, 'p_secret': computer.secret};

  @override
  Future<ShopComputer> read(String key, String? secret) async =>
      ShopComputer.fromJson(
          await _call('shop_computer_v1', {'p_key': key, 'p_secret': secret}));

  @override
  Future<ShopComputer> add(String key, String name, String secretHash) async =>
      ShopComputer.fromJson(await _call('shop_computer_add_v1',
          {'p_key': key, 'p_name': name, 'p_secret_hash': secretHash}));

  @override
  Future<ShopAsk> ask(ShopComputerKey computer,
      {required String userId,
      required String claimHash,
      bool confirm = false}) async {
    final answer = await _call('shop_sign_in_ask_v1', {
      ..._as(computer),
      'p_user': userId,
      'p_claim_hash': claimHash,
      'p_kind': confirm ? 'confirm' : 'enter',
    });
    if (answer['error'] case final String why) return ShopAskRefused(why);
    return ShopAsked(
      id: answer['id'] as String,
      number: (answer['number'] as num).toInt(),
    );
  }

  @override
  Future<ShopAskState> state(ShopComputerKey computer, String id) async =>
      ShopAskState.fromJson(
          await _call('shop_sign_in_state_v1', {..._as(computer), 'p_id': id}));

  @override
  Future<String?> claim(ShopComputerKey computer,
      {required String id, required String claim}) async {
    try {
      final answer = await _client.functions.invoke('shift-session', body: {
        'action': 'claim',
        'key': computer.key,
        'secret': computer.secret,
        'id': id,
        'claim': claim,
      });
      final data = answer.data;
      return data is Map ? data['token_hash'] as String? : null;
    } on FunctionException catch (error) {
      if (error.status == 409) return null;
      rethrow;
    }
  }

  @override
  Future<String?> email(ShopComputerKey computer, String userId) async =>
      await _client.rpc<String?>('shop_computer_email_v1',
          params: {..._as(computer), 'p_user': userId});

  @override
  Future<ShopComputer> entered(ShopComputerKey computer, ShopEntry how,
          {String? signInId}) async =>
      ShopComputer.fromJson(await _call('shop_computer_entered_v1',
          {..._as(computer), 'p_how': how.name, 'p_sign_in': signInId}));

  @override
  Future<ShopComputer> confirmed(ShopComputerKey computer,
          {required String id, required String claim}) async =>
      ShopComputer.fromJson(await _call('shop_computer_confirmed_v1',
          {..._as(computer), 'p_sign_in': id, 'p_claim': claim}));

  @override
  Future<({ClockMark mark, ShopComputer computer})> mark(
      ShopComputerKey computer, String employeeId,
      {required bool leaving, DateTime? leftAt}) async {
    final answer = await _call('shop_clock_v1', {
      ..._as(computer),
      'p_employee': employeeId,
      'p_way': leaving ? 'out' : 'in',
      if (leftAt != null) 'p_left_at': leftAt.toUtc().toIso8601String(),
    });
    return (
      mark: ClockMark.fromJson(answer),
      computer: ShopComputer.fromJson(
          Map<String, dynamic>.from(answer['computer'] as Map)),
    );
  }

  @override
  Future<ShopComputer> close(ShopComputerKey computer) async =>
      ShopComputer.fromJson(
          await _call('shop_computer_close_v1', _as(computer)));

  @override
  Future<ShopComputer> out(ShopComputerKey computer, String userId) async =>
      ShopComputer.fromJson(await _call(
          'shop_computer_out_v1', {..._as(computer), 'p_user': userId}));
}
