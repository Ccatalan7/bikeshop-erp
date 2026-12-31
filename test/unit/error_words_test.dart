import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/shared/services/network/transport_failure.dart';
import 'package:vinabike_erp/shared/utils/error_words.dart';

void main() {
  PostgrestException base(String message, [String? code]) =>
      PostgrestException(message: message, code: code, details: 'Bad Request');

  test('lo que la base dice en castellano pasa tal cual', () {
    for (final said in const [
      'Ese presupuesto no existe.',
      'Esta compra está pagada: primero se deshace su pago.',
      'El chat no tiene un número de WhatsApp.',
      'No tienes permiso para descartar facturas.',
      'Fila inválida',
    ]) {
      expect(errorWords(base(said, 'P0001')), said);
    }
    expect(
      errorWords(base('Producto no disponible para este tenant', '42501')),
      'Producto no disponible para este taller',
    );
  });

  test('lo que dice en inglés o en clave se explica por su código', () {
    expect(errorWords(base('Not authorized for this tenant', '42501')),
        'esta cuenta no tiene permiso');
    expect(errorWords(base('Document type and folio are required', '22023')),
        'falta un dato o hay uno que no corresponde');
    expect(
        errorWords(base(
            'duplicate key value violates unique constraint "x"', '23505')),
        'ya hay uno igual');
    for (final code in ['PT409', '40001']) {
      expect(
          errorWords(base(
              'Bicycle changed since it was loaded; reload before saving',
              code)),
          'cambió en otro equipo; hay que recargar');
      expect(changedMeanwhile(code), isTrue);
      // La nómina compara los códigos en minúsculas.
      expect(changedMeanwhile(code.toLowerCase()), isTrue);
    }
    expect(changedMeanwhile(null), isFalse);
    expect(changedMeanwhile('55P03'), isFalse);
    expect(
        errorWords(
            base('canceling statement due to statement timeout', '57014')),
        'la base está ocupada; hay que reintentar');
    expect(errorWords(base('chat_review_not_allowed', 'P0001')),
        'la base no lo aceptó');
    expect(
        errorWords(base(
            'Active reservation no longer matches its order item', 'P0001')),
        'la base no lo aceptó');
  });

  test('nunca se ve el nombre de una excepción ni su código', () {
    final errors = <Object>[
      base('relation "x" does not exist', '42P01'),
      const FunctionException(status: 500, reasonPhrase: 'Internal'),
      const FunctionException(status: 429),
      const AuthException('Invalid login credentials', statusCode: '400'),
      const StorageException('Payload too large', statusCode: '413'),
      TimeoutException('x', const Duration(seconds: 3)),
      StateError('No element'),
      const FormatException('Unexpected character'),
      Exception('SocketException: Failed host lookup: x.supabase.co'),
      Exception('Error al guardar: ${base('Invalid notify choice', '22023')}'),
      ArgumentError.value(3, 'cantidad', 'must be positive'),
      TypeError(),
    ];
    final technical = RegExp(
      r'Exception|Error\b|null|code|status|[{}()]|_|supabase|Invalid|State',
    );
    for (final error in errors) {
      expect(errorWords(error), isNot(matches(technical)), reason: '$error');
      expect(errorWords(error), isNotEmpty);
    }
    expect(errorWords(errors[1]), 'el servidor no respondió');
    expect(errorWords(errors[3]), 'el correo o la contraseña no corresponden');
    expect(errorWords(errors[4]), 'el archivo pesa demasiado');
    expect(errorWords(errors[8]), 'sin conexión con el servidor');
    // Entrar sin internet no es una contraseña mala.
    for (final said in const [
      'ClientException with SocketException: Failed host lookup: x.co',
      'ClientException: Failed to fetch, uri=https://x.co/auth/v1/token',
    ]) {
      expect(errorWords(AuthRetryableFetchException(message: said)),
          'sin conexión con el servidor');
    }
    expect(errorWords(errors[9]), 'falta un dato o hay uno que no corresponde');
  });

  test('una función que explica el motivo se escucha', () {
    expect(
      errorWords(const FunctionException(
        status: 422,
        details: {
          'error': {'message': 'La foto no se puede leer.'}
        },
      )),
      'La foto no se puede leer.',
    );
    expect(
      errorWords(const FunctionException(
        status: 403,
        details: {'error': 'forbidden_role'},
      )),
      'esta cuenta no tiene permiso',
    );
  });

  test('un motivo escrito por el ERP pierde sólo su envoltorio', () {
    expect(errorWords(Exception('No hay una tienda activa en la sesión.')),
        'No hay una tienda activa en la sesión.');
    expect(errorWords(StateError('Falta el precio de una línea')),
        'Falta el precio de una línea');
    expect(errorWords('El archivo no trae filas'), 'El archivo no trae filas');
  });

  test('la conexión se dice como la dice el transporte', () {
    final lost = ErpConnectionException(
      'Sin conexión: quedó en este equipo y se envía solo.',
      Uri.parse('https://ejemplo.cl'),
      cause: 'x',
      notSent: true,
      kept: true,
    );
    expect(errorWords(lost), lost.message);
  });

  test('una pantalla puede decir a su manera un motivo que conoce', () {
    const known = [('job_total_changed', 'cambió el monto del trabajo')];
    expect(errorWords(base('job_total_changed'), known),
        'cambió el monto del trabajo');
    expect(errorSentence(base('job_total_changed'), known),
        'Cambió el monto del trabajo');
  });
}
