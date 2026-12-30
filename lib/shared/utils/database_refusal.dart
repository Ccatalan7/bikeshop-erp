import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

/// Por qué la base no dejó, en una línea. [known]: lo que todavía responde en
/// inglés, y cómo se dice.
String databaseRefusal(Object error,
    [List<(String, String)> known = const []]) {
  if (error is! PostgrestException) {
    return '$error'.replaceFirst('Exception: ', '');
  }
  // Otra operación la tenía tomada, o esperarla se demoró más de la cuenta.
  if (const {'40P01', '55P03', '57014'}.contains(error.code)) {
    return 'la base está ocupada, inténtalo de nuevo';
  }
  for (final (part, why) in known) {
    if (error.message.contains(part)) return why;
  }
  return error.message;
}
