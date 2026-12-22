import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:vinabike_erp/modules/bikeshop/services/phone_handoff.dart';

/// El servidor de los traspasos, de mentira y compartido: el computador y el
/// teléfono de una prueba miran el mismo, como en la vida real.
class FakePhoneHandoffs implements PhoneHandoffGateway {
  List<PhoneTarget> phones = const [
    PhoneTarget(
        userId: 'yo', name: 'Vicente', device: 'Galaxy S23', mine: true),
    PhoneTarget(userId: 'otro', name: 'Braulio', mine: false),
  ];
  final rows = <String, PhoneHandoff>{};
  final sentTo = <String>[];
  final moves = <String>[];
  final _ears = <(String, VoidCallback)>[];
  int get listening => _ears.length;

  /// Falla lo que se le pida mientras no sea nulo.
  Object? failure;

  /// Los traspasos que no se pueden mover.
  final failing = <String>{};
  String customer = 'Camila Rojas';

  void _check() {
    if (failure case final error?) throw error;
  }

  PhoneHandoff _put(PhoneHandoff row) {
    rows[row.id] = row;
    for (final (id, changed) in List.of(_ears)) {
      if (id == row.id) scheduleMicrotask(changed);
    }
    return row;
  }

  @override
  Future<List<PhoneTarget>> targets() async => phones;

  @override
  Future<PhoneHandoff> start(String id,
      {required String toUser,
      String? bikeId,
      String? customerId,
      bool canReview = false,
      String? jobBikeId}) async {
    _check();
    sentTo.add(toUser);
    return _put(PhoneHandoff(
        id: id,
        bikeId: bikeId ?? 'bici-de-$jobBikeId',
        state: PhoneHandoffState.sent,
        customerName: customer,
        canReview: canReview,
        jobBikeId: jobBikeId,
        isReview: jobBikeId != null));
  }

  @override
  Future<PhoneHandoff?> look(String id) async => rows[id];

  @override
  Future<PhoneHandoff> move(String id, String to,
      {String? setId, String? jobBikeId}) async {
    _check();
    if (failing.contains(id)) throw StateError('handoff_not_found');
    final now = rows[id]!;
    if (now.state.over) return now;
    moves.add(to);
    final state = switch (to) {
      'saved' => now.state,
      'open' when now.state != PhoneHandoffState.sent => now.state,
      'photo' when now.state == PhoneHandoffState.review => now.state,
      _ => PhoneHandoffState.values.byName(to),
    };
    return _put(PhoneHandoff(
        id: id,
        bikeId: now.bikeId,
        state: state,
        customerName: now.customerName,
        setId: setId ?? now.setId,
        jobBikeId: jobBikeId ?? now.jobBikeId,
        canReview: now.canReview,
        isReview: now.isReview));
  }

  @override
  Future<Future<void> Function()> listen(
      String id, VoidCallback changed) async {
    final ear = (id, changed);
    _ears.add(ear);
    return () async => _ears.remove(ear);
  }
}
