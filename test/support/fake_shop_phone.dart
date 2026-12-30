import 'dart:async';

import 'package:vinabike_erp/modules/shop_computer/models/shop_computer.dart';
import 'package:vinabike_erp/modules/shop_computer/services/phone_lock/phone_lock.dart';
import 'package:vinabike_erp/modules/shop_computer/services/phone_sign_in_gateway.dart';

/// Lo que espera en el teléfono de Benito, sin servidor.
PhoneSignIn fakeSignIn(
  String id, {
  List<int> choices = const [12, 47, 83],
  String state = 'asked',
  bool confirms = false,
  List<({String kind, String id})> keys = const [],
}) =>
    PhoneSignIn(
      id: id,
      confirms: confirms,
      askedAt: DateTime.utc(2026, 12, 29, 13, 43),
      choices: choices,
      state: state,
      computer: 'Computador del taller',
      name: 'Benito Ejemplo',
      challenge: 'cmV0by1kZS1wcnVlYmE',
      keys: keys,
    );

class FakePhoneBase implements PhoneSignInGateway {
  @override
  String? userId = 'benito';

  /// Lo que espera ahora.
  PhoneSignIn? asked;

  /// Cómo contesta la función, en orden. La última se repite.
  List<Object> results = ['approved'];

  /// Lo que hace la base cuando llega una respuesta, aunque la vuelta se pierda.
  void Function()? onAnswer;
  List<ShopPhone> phones = const [];
  List<ShopDesk> desks = const [];
  bool on = true, started = true, manages = false;
  bool offline = false;

  final List<Map<String, Object?>> answers = [];
  final List<String> calls = [];

  void _call(String what) {
    calls.add(what);
    if (offline) throw TimeoutException('sin red');
  }

  int asksOf(String what) => calls.where((call) => call == what).length;

  @override
  Future<PhoneSignIn?> waiting([String? id]) async {
    _call('waiting');
    return asked;
  }

  @override
  Future<void> refuse(String id) async => _call('refuse $id');

  @override
  Future<String> answer({
    required String id,
    required int number,
    required String phone,
    required Map<String, String> proof,
  }) async {
    answers.add({'id': id, 'number': number, 'phone': phone, ...proof});
    onAnswer?.call();
    final result = results.length > 1 ? results.removeAt(0) : results.single;
    if (result is! String) throw result;
    return result;
  }

  @override
  Future<ShopDevices> devices() async {
    _call('devices');
    return ShopDevices(
      on: on,
      started: started,
      manages: manages,
      desks: desks,
      phones: phones,
    );
  }

  @override
  Future<void> turn({required bool on}) async {
    _call('turn $on');
    this.on = started = on;
  }

  @override
  Future<void> removePhone(String id) async {
    _call('removePhone $id');
    phones = [
      for (final phone in phones)
        if (phone.id != id) phone,
    ];
  }

  @override
  Future<void> removeDesk(String id) async => _call('removeDesk $id');

  @override
  Future<void> renameDesk(String id, String name) async =>
      _call('renameDesk $id $name');
}

/// La huella: se pide, y la prueba dice cómo salió.
class FakePhoneLock implements PhoneLock {
  PhoneLockKind? opensWith = PhoneLockKind.finger;
  bool known = true;

  /// Nulo: la puso. Si no, por qué no salió.
  PhoneLockTrouble? trouble;

  /// Algo que el teléfono no sabe decir.
  Object? broken;
  final List<({String id, int number, bool activate})> signed = [];

  @override
  Future<PhoneLockKind?> kind() async => opensWith;

  @override
  Future<bool> knows(PhoneSignIn asked, String userId) async => known;

  @override
  Future<Map<String, String>> sign(PhoneSignIn asked, int number,
      {required String userId, required bool activate}) async {
    signed.add((id: asked.id, number: number, activate: activate));
    if (broken case final error?) throw error;
    if (trouble case final trouble?) throw PhoneLockException(trouble);
    return {
      'kind': 'android',
      'credential_id': 'llave-de-$userId',
      'signature': 'firma-$number',
      if (activate) 'public_key': 'llave-nueva',
    };
  }
}
