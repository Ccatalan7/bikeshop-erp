/// Supabase project configuration.
///
/// Provide your Supabase project URL and public anon key here or via
/// Dart-define values when launching the app.
class SupabaseConfig {
  const SupabaseConfig._();

  /// Base URL of your Supabase project, e.g. https://xyzcompany.supabase.co
  static const String url = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://xzdvtzdqjeyqxnkqprtf.supabase.co',
  );

  /// La llave pública con que cada cliente se presenta: viaja en la app y en
  /// cada página de la tienda, y sólo puede lo que las reglas de la base le
  /// permiten a cualquiera. Desde el 2026-12-24 es la moderna
  /// (`sb_publishable_…`), que se cambia sin cerrarle la sesión a nadie.
  static const String anonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue: 'sb_publishable_eLSccr3yALb7otPqdliKaQ_LYWjqazu',
  );

  /// La llave con que el asistente llama a su servidor. Es la misma de arriba:
  /// quien compila puede pasar otra (una base local), pero ninguna versión sale
  /// sin una. La página web se compilaba sin pasarla y el asistente no abría
  /// ahí, mientras el Mac y Android sí la pasaban (2026-12-26).
  static const String publishableKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
    defaultValue: anonKey,
  );

  /// Indicates whether both URL and anon key look configured.
  static bool get isConfigured => url.isNotEmpty && anonKey.isNotEmpty;
}
