import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'tenant_service.dart';

/// Las pantallas rehechas que el dueño mira antes que el equipo (2026-12-29:
/// «te muestro el antes y el después antes de cambiar lo que ya usan»).
///
/// `company_settings.new_screens` nombra las que ya usa el taller, separadas por
/// comas («cobrar,gastos»); vacío, todos siguen con la de siempre. Se enciende y
/// se apaga sin publicar la app. En la app de prueba salen todas: ahí las mira.
///
/// `company_settings.new_things_for` nombra las cuentas que las ven todas antes
/// que el equipo, desde la app de siempre: el dueño prueba un día en su teléfono
/// (20261231231000, que hace lo mismo con lo que se apaga en la base).
///
/// Cuando una queda, se borran su nombre de aquí y la pantalla vieja.
class NewScreens {
  NewScreens._();

  static final shared = NewScreens._();

  static const _freshFor = Duration(minutes: 10);

  String? _tenantId;
  DateTime? _readAt;
  Set<String> _on = const {};

  /// Las cuentas que ven todo lo nuevo.
  Set<String> _first = const {};

  @visibleForTesting
  static Set<String> parse(String? value) => {
        for (final name in (value ?? '').split(','))
          if (name.trim().isNotEmpty) name.trim(),
      };

  /// Para probar la de siempre: en una prueba salen las nuevas.
  @visibleForTesting
  static bool showsNew = kDebugMode;

  /// Lo último que se supo, sin esperar: la primera imagen ya es la que toca.
  /// Nulo si de este taller todavía no se ha leído.
  bool? known(String name) => showsNew
      ? true
      : kDebugMode
          ? false
          : tenantIdMatches
              ? _has(name)
              : null;

  bool _has(String name) => _on.contains(name) || _first.contains(_accountId);

  static String? get _accountId =>
      Supabase.instance.client.auth.currentUser?.id.toLowerCase();

  bool seemsOn(String name) => known(name) ?? false;

  /// Sin red, la de siempre: una pantalla conocida es mejor que ninguna.
  Future<bool> isOn(String name) async {
    if (showsNew) return true;
    if (kDebugMode) return false;
    try {
      final tenantId = await TenantService().getTenantId();
      if (tenantId == null) return false;
      final readAt = _readAt;
      if (tenantId != _tenantId ||
          readAt == null ||
          DateTime.now().difference(readAt) > _freshFor) {
        final rows = await Supabase.instance.client
            .from('company_settings')
            .select('key, value')
            .eq('tenant_id', tenantId)
            .inFilter('key', ['new_screens', 'new_things_for']);
        String? valueOf(String key) =>
            rows.where((row) => row['key'] == key).firstOrNull?['value']
                as String?;
        _tenantId = tenantId;
        _readAt = DateTime.now();
        _on = parse(valueOf('new_screens'));
        _first = parse(valueOf('new_things_for')?.toLowerCase());
      }
      return _has(name);
    } catch (error) {
      debugPrint('new screens read failed: $error');
      return tenantIdMatches && _has(name);
    }
  }

  @visibleForTesting
  bool get tenantIdMatches =>
      _tenantId != null && _tenantId == TenantService().currentTenantId;
}
