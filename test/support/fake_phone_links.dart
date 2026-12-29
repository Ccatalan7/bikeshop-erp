import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:vinabike_erp/shared/services/phone_links.dart';

/// Los vínculos del taller, de mentira y compartidos: el computador y el celular de una
/// prueba miran los mismos.
class FakePhoneLinks implements PhoneLinksGateway {
  final rows = <String, PhoneLink>{};
  final changes = <String>[];
  final _ears = <VoidCallback>[];
  int offers = 0;

  /// Falla lo que se le pida mientras no sea nulo.
  Object? failure;

  void _check() {
    if (failure case final error?) throw error;
  }

  PhoneLink put(PhoneLink row) {
    rows[row.id] = row;
    for (final changed in List.of(_ears)) {
      scheduleMicrotask(changed);
    }
    return row;
  }

  PhoneLink known(String id,
          {String computer = 'iMac del taller',
          String phone = 'Galaxy S23 Ultra',
          String? key,
          bool opens = true,
          String? person = 'ella',
          String? personName = 'Camila',
          bool rings = true}) =>
      put(PhoneLink(
          id: id,
          computerName: computer,
          phoneKey: key,
          phoneName: phone,
          opens: opens,
          linkedAt: DateTime.utc(2026, 12, 22, 12),
          person: person,
          personName: personName,
          rings: rings));

  @override
  Future<List<PhoneLink>> of(String device) async {
    _check();
    return [
      for (final row in rows.values)
        if (row.linked) row
    ];
  }

  @override
  Future<PhoneLink> offer(String computer, String name) async {
    _check();
    rows.removeWhere((_, row) => !row.linked);
    final id = 'codigo-${++offers}';
    return rows[id] = PhoneLink(id: id, computerName: name);
  }

  @override
  Future<PhoneLink?> look(String id) async {
    _check();
    return rows[id];
  }

  @override
  Future<PhoneLink> accept(String id,
      {required String phone,
      required String name,
      required bool opens}) async {
    _check();
    final row = rows[id];
    if (row == null) throw StateError('code_expired');
    return known(id,
        computer: row.computerName, phone: name, key: phone, opens: opens);
  }

  @override
  Future<void> change(String id, {bool? opens, bool end = false}) async {
    _check();
    changes.add(end ? 'fin $id' : 'sola $id $opens');
    final row = rows[id]!;
    if (end) {
      rows.remove(id);
      return;
    }
    known(id,
        computer: row.computerName,
        phone: row.phoneName!,
        key: row.phoneKey,
        opens: opens!);
  }

  @override
  Future<Future<void> Function()> listen(VoidCallback changed) async {
    _ears.add(changed);
    return () async => _ears.remove(changed);
  }
}
