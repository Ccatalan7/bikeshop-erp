import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

/// Qué versión corre en este equipo y qué detiene a la que ya está bajada.
///
/// Antes sólo se sabía de rebote, por la versión que mandaba cada comando del
/// taller, y un Mac pegado en una versión vieja no se notaba hasta que alguien
/// preguntaba por algo que no aparecía.
class AppInstallationService {
  AppInstallationService({SupabaseClient? client}) : _client = client;

  final SupabaseClient? _client;

  SupabaseClient get _supabase => _client ?? Supabase.instance.client;

  static const String _idKey = 'vinabike_installation_id_v1';

  /// Lo anota y devuelve si el taller deja que la app se actualice sola
  /// (`company_settings.desktop_auto_update`). `null`: no hubo respuesta.
  Future<bool?> checkin({
    required String version,
    String? readyVersion,
    String? waitingFor,
  }) async {
    try {
      final answer = await _supabase.rpc(
        'app_installation_checkin_v1',
        params: {
          'p_installation_id': await _installationId(),
          'p_platform': defaultTargetPlatform.name.toLowerCase(),
          'p_version': version,
          'p_ready_version': readyVersion,
          'p_waiting_for': waitingFor,
        },
      );
      return answer is Map && answer['auto_update'] == true;
    } catch (error) {
      debugPrint('La versión de este equipo no se pudo anotar: $error');
      return null;
    }
  }

  Future<String> _installationId() async {
    final prefs = await SharedPreferences.getInstance();
    final known = prefs.getString(_idKey);
    if (known != null) return known;
    final id = const Uuid().v4();
    await prefs.setString(_idKey, id);
    return id;
  }
}
