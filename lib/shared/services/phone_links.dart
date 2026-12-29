import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'tenant_service.dart';
import 'tenant_table_changes.dart';

/// Dónde recuerda este computador a qué celular mandó lo último (`PhoneTarget.id`). El
/// recién vinculado queda puesto.
const lastPhoneKey = 'phone_handoff_last_target';

/// Un computador y un celular que ya se conocen (`phone_links`, 20261222200000). «Seguir
/// en el celular» va a ese aparato, sin importar con qué cuenta está cada uno.
@immutable
class PhoneLink {
  const PhoneLink({
    required this.id,
    required this.computerName,
    this.phoneKey,
    this.phoneName,
    this.opens = false,
    this.linkedAt,
    this.person,
    this.personName,
    this.rings = true,
    this.gone = false,
  });

  factory PhoneLink.fromJson(Map json) => PhoneLink(
      id: json['id'] as String,
      computerName: json['computerName'] as String? ?? 'Computador',
      phoneKey: json['phoneKey'] as String?,
      phoneName: json['phoneName'] as String?,
      opens: json['opens'] == true,
      linkedAt: DateTime.tryParse(json['linkedAt'] as String? ?? ''),
      person: json['person'] as String?,
      personName: json['personName'] as String?,
      rings: json['rings'] != false,
      gone: json['gone'] == true);

  final String id, computerName;

  /// Nulos mientras nadie lee el código.
  final String? phoneKey, phoneName;

  /// En ese celular aceptaron que la tarea se abra sola.
  final bool opens;
  final DateTime? linkedAt;

  /// Quien usa hoy ese celular. Nulo si no se le puede mandar nada.
  final String? person;
  final String? personName;

  /// Le llega la notificación. A un iPhone que entra por la página sólo si activó los
  /// avisos: si no, la tarea se abre leyendo su código (20261230200000).
  final bool rings;

  /// Quien lo usa marcó su salida y hay otra gente en el taller: no viene puesto.
  final bool gone;

  bool get linked => linkedAt != null;
}

/// Este celular acaba de vincularse: lo que el computador estaba por mandarle viene en
/// camino (`PhoneHandoffWatch`).
final phoneJustLinked = ValueNotifier<String?>(null);

abstract class PhoneLinksGateway {
  /// Los celulares de un computador, o los computadores de un celular.
  Future<List<PhoneLink>> of(String device);

  /// Un código nuevo en este computador. Dura diez minutos.
  Future<PhoneLink> offer(String computer, String name);

  /// El vínculo de un código recién leído. Nulo si venció.
  Future<PhoneLink?> look(String id);
  Future<PhoneLink> accept(String id,
      {required String phone, required String name, required bool opens});
  Future<void> change(String id, {bool? opens, bool end = false});

  /// Avisa cuando algo de los vínculos del taller cambió. Devuelve cómo dejar de
  /// escuchar.
  Future<Future<void> Function()> listen(VoidCallback changed);
}

class SupabasePhoneLinks implements PhoneLinksGateway {
  const SupabasePhoneLinks();

  @visibleForTesting
  static PhoneLinksGateway? debugGateway;
  static PhoneLinksGateway get shared =>
      debugGateway ?? const SupabasePhoneLinks();

  SupabaseClient get _client => Supabase.instance.client;

  @override
  Future<List<PhoneLink>> of(String device) async => [
        for (final link in await _client
            .rpc<List<dynamic>>('phone_links_v1', params: {'p_device': device}))
          PhoneLink.fromJson(link as Map)
      ];

  @override
  Future<PhoneLink> offer(String computer, String name) =>
      _call('phone_link_offer_v1', {'p_computer': computer, 'p_name': name});

  @override
  Future<PhoneLink?> look(String id) async {
    final answer = await _client
        .rpc<Map<String, dynamic>?>('phone_link_v1', params: {'p_id': id});
    return answer == null ? null : PhoneLink.fromJson(answer);
  }

  @override
  Future<PhoneLink> accept(String id,
          {required String phone, required String name, required bool opens}) =>
      _call('phone_link_accept_v1', {
        'p_id': id,
        'p_phone': phone,
        'p_name': name,
        'p_opens': opens,
        'p_browser': kIsWeb,
      });

  @override
  Future<void> change(String id, {bool? opens, bool end = false}) => _call(
      'phone_link_change_v1', {'p_id': id, 'p_opens': opens, 'p_end': end});

  Future<PhoneLink> _call(String name, Map<String, dynamic> params) async {
    final answer =
        await _client.rpc<Map<String, dynamic>>(name, params: params);
    if (answer['error'] case final String error) throw StateError(error);
    return PhoneLink.fromJson(answer);
  }

  @override
  Future<Future<void> Function()> listen(VoidCallback changed) async {
    final tenant = await TenantService().getTenantId();
    if (tenant == null) throw StateError('Sin taller');
    final subscription = await TenantTableChanges.instance.listen(
        client: _client,
        tenantId: tenant,
        table: 'phone_links',
        readRows: false,
        onChange: (_) => changed(),
        onReload: changed);
    return subscription.unsubscribe;
  }
}
