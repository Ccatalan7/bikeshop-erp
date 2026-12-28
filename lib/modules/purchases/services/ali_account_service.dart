import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// La cuenta con que el taller compra en AliExpress, autorizada para leer
/// precios y pedidos por la vía oficial (20261228070000). La contraseña se
/// escribe en AliExpress y no pasa por aquí.
@immutable
class AliAccount {
  const AliAccount({required this.state, this.until, this.canConnect = false});

  final AliAccountState state;

  /// Hasta cuándo se renueva sola. Después hay que autorizar otra vez.
  final DateTime? until;
  final bool canConnect;

  /// Con los mismos diez días con que avisa la campana.
  bool needsPerson(DateTime now) =>
      state != AliAccountState.active ||
      (until != null && until!.isBefore(now.add(const Duration(days: 10))));

  static AliAccount fromMap(Object? raw) {
    if (raw is! Map) throw const FormatException('Conexión sin estado');
    return AliAccount(
      state: switch (raw['state']) {
        'none' => AliAccountState.none,
        'active' => AliAccountState.active,
        'ended' => AliAccountState.ended,
        _ => throw const FormatException('Conexión sin estado'),
      },
      until: DateTime.tryParse(raw['until']?.toString() ?? ''),
      canConnect: raw['can_connect'] == true,
    );
  }
}

enum AliAccountState { none, active, ended }

/// Por qué no se pudo empezar, en una etiqueta.
class AliAccountException implements Exception {
  const AliAccountException(this.label);

  final String label;

  @override
  String toString() => label;
}

class AliAccountService {
  SupabaseClient get _supabase => Supabase.instance.client;

  Future<AliAccount> load() async =>
      AliAccount.fromMap(await _supabase.rpc('aliexpress_connection_v1'));

  /// La página de AliExpress donde una persona autoriza con la cuenta con que
  /// se compra. Sirve una vez y dura quince minutos.
  Future<Uri> authorizationUrl() async {
    String? reason;
    try {
      final response = await _supabase.functions
          .invoke('aliexpress-oauth', body: {'action': 'start'});
      final url = (response.data as Map?)?['url'] as String?;
      if (url != null) return Uri.parse(url);
    } on FunctionException catch (error) {
      if (error.details case final Map details) {
        reason = details['error'] as String?;
      }
    } catch (error) {
      debugPrint('[AliAccount] start failed: $error');
    }
    throw AliAccountException(switch (reason) {
      'app_key_missing' => 'Falta la clave de la aplicación de AliExpress',
      'not_allowed' => 'Sin permiso para editar ajustes',
      _ => 'No se pudo abrir AliExpress',
    });
  }
}
