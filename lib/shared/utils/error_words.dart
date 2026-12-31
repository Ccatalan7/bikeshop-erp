import 'dart:async' show TimeoutException;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthException, FunctionException, PostgrestException, StorageException;

import '../services/network/transport_failure.dart';

/// Por qué algo no se pudo, dicho para quien está en la pantalla. Va después
/// de dos puntos: «No se pudo guardar: ya hay uno igual».
///
/// Un solo dueño (2026-12-30). Cada pantalla pegaba la excepción entera
/// («PostgrestException(message: Not authorized for this tenant, code: 42501,
/// details: …)»), y la base contesta en inglés o en clave en tres de cada
/// cuatro de sus rechazos. Si el motivo viene en castellano, se dice tal cual;
/// si no, lo que significa su código. [known]: motivos que una pantalla
/// conoce y cómo se dicen ahí.
///
/// El texto técnico queda en la consola, y los de la base también en sus
/// registros (`scripts/db/hosted_logs.sh`).
String errorWords(Object? error,
    [List<(String, String)> known = const <(String, String)>[]]) {
  if (error is ErpConnectionException) return error.message;
  final text = _bare('$error');
  for (final (part, why) in known) {
    if (text.contains(part)) return why;
  }
  final words = _wordsOf(error, text);
  if (words != text) debugPrint('⚠️ $error');
  return words;
}

/// Lo mismo cuando va solo, sin nada delante: «Ya hay uno igual».
String errorSentence(Object? error,
    [List<(String, String)> known = const <(String, String)>[]]) {
  final words = errorWords(error, known);
  return words.isEmpty ? words : words[0].toUpperCase() + words.substring(1);
}

/// Whether a refusal means that somebody changed the same thing first. The
/// base says it with `PT409` since 2026-12-31. It used to say it with `40001`,
/// which PostgREST takes for a stumble and repeats without limit, so the app
/// got a timeout instead of the answer.
bool changedMeanwhile(String? code) =>
    const {'PT409', '40001'}.contains(code?.toUpperCase());

const _busy = 'la base está ocupada; hay que reintentar';
const _moved = 'cambió en otro equipo; hay que recargar';
const _noPermission = 'esta cuenta no tiene permiso';
const _sessionEnded = 'la sesión venció; hay que entrar de nuevo';
const _gone = 'ya no está';
const _offline = 'sin conexión con el servidor';
const _tooMany = 'son muchos pedidos seguidos; hay que esperar un momento';
const _tooHeavy = 'el archivo pesa demasiado';
const _noAnswer = 'el servidor no respondió';

String _wordsOf(Object? error, String text) {
  if (error is PostgrestException) {
    return _database(error.message, error.code ?? '');
  }
  if (error is FunctionException) {
    return _reasonIn(error.details) ??
        _status(error.status) ??
        'el servicio no lo aceptó';
  }
  if (error is AuthException) return _signIn(error);
  if (error is StorageException) {
    return switch (error.statusCode) {
      '409' => 'ya hay un archivo con ese nombre',
      '404' => 'el archivo ya no está',
      _ => _readable(error.message) ??
          _status(int.tryParse(error.statusCode ?? '')) ??
          'el archivo no llegó',
    };
  }
  if (error is TimeoutException) return _noAnswer;
  if (_lostConnection.hasMatch(text)) return _offline;

  // Un servicio la envolvió: «Error al guardar: PostgrestException(…)».
  final inner = _wrapped.firstMatch(text);
  if (inner != null) return _database(inner[1]!, inner[2] ?? '');

  return _readable(text) ?? 'error del sistema';
}

String _database(String message, String code) =>
    _readable(message) ??
    switch (code) {
      '40P01' || '55P03' || '57014' || '53300' || '53400' => _busy,
      '40001' || 'PT409' => _moved,
      '42501' => _noPermission,
      '23505' => 'ya hay uno igual',
      '23503' => 'otro registro lo está usando',
      '22023' ||
      '22001' ||
      '22003' ||
      '22007' ||
      '22008' ||
      '22P02' ||
      '23502' ||
      '23514' =>
        'falta un dato o hay uno que no corresponde',
      '42883' ||
      '42703' ||
      '42P01' ||
      'PGRST202' ||
      'PGRST204' ||
      'PGRST205' =>
        'hay una versión nueva; hay que actualizar',
      'PGRST116' => _gone,
      'PGRST301' || 'PGRST302' || 'PGRST303' => _sessionEnded,
      _ => _status(int.tryParse(code)) ?? 'la base no lo aceptó',
    };

String? _status(int? status) => switch (status) {
      null => null,
      0 => _offline,
      401 => _sessionEnded,
      403 => _noPermission,
      404 => _gone,
      409 => _moved,
      413 => _tooHeavy,
      429 => _tooMany,
      >= 500 && < 600 => _noAnswer,
      _ => null,
    };

String _signIn(AuthException error) {
  if (_lostConnection.hasMatch(error.message)) return _offline;
  final said = '${error.code ?? ''} ${error.message}'.toLowerCase();
  for (final (part, why) in const [
    ('invalid login', 'el correo o la contraseña no corresponden'),
    ('invalid_credentials', 'el correo o la contraseña no corresponden'),
    ('not confirmed', 'el correo no está confirmado'),
    ('already', 'ese correo ya tiene cuenta'),
    ('weak_password', 'la contraseña es muy fácil'),
    ('password should', 'la contraseña es muy corta'),
    ('rate limit', _tooMany),
    ('jwt', _sessionEnded),
    ('session', _sessionEnded),
    ('expired', _sessionEnded),
  ]) {
    if (said.contains(part)) return why;
  }
  return _readable(error.message) ??
      _status(int.tryParse(error.statusCode ?? '')) ??
      'no se pudo comprobar la cuenta';
}

/// Lo que una función contestó en `error` o `message`, si se entiende.
String? _reasonIn(Object? details) {
  if (details is String) return _readable(details);
  if (details is! Map) return null;
  for (final key in const ['message', 'error', 'detail', 'reason']) {
    final said = details[key];
    if (said is Map) {
      final inner = _reasonIn(said);
      if (inner != null) return inner;
    } else if (said is String) {
      final words = _readable(said);
      if (words != null) return words;
    }
  }
  return null;
}

/// [text] si está en castellano y no trae claves ni código; si no, `null`.
String? _readable(String text) {
  final said = text.trim().replaceAll(RegExp(r'\btenant\b'), 'taller');
  final plain = said.replaceAll(RegExp('WhatsApp|AliExpress|MercadoPago'), '');
  if (said.isEmpty || _code.hasMatch(plain)) return null;
  if (_spanish.allMatches(said).length <= _english.allMatches(said).length) {
    return null;
  }
  return said.length > 280 ? '${said.substring(0, 277)}…' : said;
}

String _bare(String text) {
  var said = text.trim();
  for (var again = true; again;) {
    again = false;
    for (final wrapper in const [
      'Exception: ',
      'Bad state: ',
      'FormatException: ',
      'Invalid argument(s): ',
      'Unsupported operation: ',
      'HttpException: ',
      'Error: ',
    ]) {
      if (said.startsWith(wrapper)) {
        said = said.substring(wrapper.length).trim();
        again = true;
      }
    }
  }
  return said;
}

final _wrapped = RegExp(
  r'PostgrestException\(message: (.*?), code: ([^,)]*)',
  dotAll: true,
);

final _lostConnection = RegExp(
  'SocketException|Failed host lookup|Network is unreachable|'
  'No route to host|Connection (refused|reset|closed)|Broken pipe|'
  'Failed to fetch|XMLHttpRequest|ClientException',
);

/// `snake_case`, `camelCase`, llaves o el nombre de una clase.
final _code = RegExp(
  r'[a-z]_[a-z]|[a-z][A-Z]|Exception|::|[{}]|=>|\bnull\b|JSON|UUID',
);

final _spanish = _anyWord(
  'el|la|los|las|un|una|de|del|que|con|por|para|falta|faltan|debe|deben|ya|'
  'sin|se|su|sus|en|al|y|es|son|este|esta|ese|esa|hay|tiene|tienes|puede|'
  'pueden|permiso|existe|disponible|pertenece|encontrado|encontrada|trabajo|'
  'cliente|factura|pago|producto|compra|venta|taller|proveedor|bicicleta',
  accents: true,
);

final _english = _anyWord(
  'the|is|are|not|must|required|requires|invalid|cannot|can|does|found|for|'
  'and|only|access|denied|missing|be|been|was|has|have|already|of|to|with|'
  'from|by|failed|unexpected|type|value|this|an|exists|allowed|longer|'
  'unauthorized|forbidden|or|without|before|after|same|another|unknown|'
  'payload|request|command|state|row|table|column|function',
);

RegExp _anyWord(String words, {bool accents = false}) => RegExp(
      '${accents ? '[áéíóúñ¿¡]|' : ''}'
      '(?<![a-záéíóúñ])(?:$words)(?![a-záéíóúñ])',
      caseSensitive: false,
    );
