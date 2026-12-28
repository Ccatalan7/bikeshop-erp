import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:vinabike_erp/modules/bikeshop/services/phone_handoff.dart';

/// El servidor de los traspasos, de mentira y compartido: el computador y el
/// teléfono de una prueba miran el mismo, como en la vida real.
class FakePhoneHandoffs implements PhoneHandoffGateway {
  /// No se pudo saber a qué celulares se puede mandar.
  bool blind = false;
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

  /// A cuántos teléfonos llega la notificación. Nulo: todavía no se sabe.
  int? rang = 1;

  /// Los traspasos que no se pueden mover.
  final failing = <String>{};
  String customer = 'Camila Rojas';

  void _check() {
    if (failure case final error?) throw error;
  }

  /// La recepción con condiciones está encendida: el cliente puede firmar en el
  /// celular (`canSign`), en el mismo ingreso que admite el diagnóstico.
  bool signs = false;

  PhoneHandoff _put(PhoneHandoff said) {
    final row = PhoneHandoff(
        id: said.id,
        bikeId: said.bikeId,
        state: said.state,
        customerName: said.customerName,
        setId: said.setId,
        rang: said.rang,
        said: said.said,
        canReview: said.canReview,
        canSign: signs && said.canReview,
        jobBikeId: said.jobBikeId,
        jobId: said.jobBikeId == null ? null : 'trabajo-de-${said.jobBikeId}',
        isReview: said.isReview);
    rows[row.id] = row;
    for (final (id, changed) in List.of(_ears)) {
      if (id == row.id) scheduleMicrotask(changed);
    }
    return row;
  }

  @override
  Future<PhoneHandoff> say(String id, Map<String, String> said) async {
    _check();
    final now = rows[id]!;
    return _put(PhoneHandoff(
        id: id,
        bikeId: now.bikeId,
        state: now.state,
        customerName: now.customerName,
        setId: now.setId,
        rang: now.rang,
        said: {...now.said, ...said},
        canReview: now.canReview,
        jobBikeId: now.jobBikeId,
        isReview: now.isReview));
  }

  @override
  Future<List<PhoneTarget>> targets() async =>
      blind ? throw StateError('sin red') : phones;

  @override
  Future<PhoneHandoff> start(String id,
      {required PhoneTarget to,
      String? bikeId,
      String? customerId,
      bool canReview = false,
      String? jobBikeId}) async {
    _check();
    sentTo.add(to.id);
    // Como el servidor: el que ya había de esa bici queda sin efecto.
    for (final old in List.of(rows.values)) {
      if (!old.state.over && old.bikeId == (bikeId ?? 'bici-de-$jobBikeId')) {
        await move(old.id, 'back');
        moves.removeLast();
        await Future<void>.delayed(Duration.zero);
      }
    }
    return _put(PhoneHandoff(
        id: id,
        bikeId: bikeId ?? 'bici-de-$jobBikeId',
        state: PhoneHandoffState.sent,
        customerName: customer,
        rang: rang,
        canReview: canReview,
        jobBikeId: jobBikeId,
        isReview: jobBikeId != null));
  }

  /// Quien la manda anotó si llegó.
  void ring(String id, int phones) {
    final now = rows[id]!;
    _put(PhoneHandoff(
        id: id,
        bikeId: now.bikeId,
        state: now.state,
        customerName: now.customerName,
        rang: phones,
        said: now.said,
        canReview: now.canReview,
        jobBikeId: now.jobBikeId,
        isReview: now.isReview));
  }

  @override
  Future<PhoneHandoff?> look(String id) async => rows[id];

  /// Cuántas veces preguntó el celular si algo lo espera.
  int asked = 0;

  @override
  Future<PhoneHandoff?> waiting() async {
    asked++;
    _check();
    return rows.values
        .where((row) => row.state == PhoneHandoffState.sent)
        .lastOrNull;
  }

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
        rang: now.rang,
        said: now.said,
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
