import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:vinabike_erp/modules/messaging/utils/team_asks.dart';

/// Cuándo «Espera respuesta» viene puesto. Dictado, casi nunca trae signos.
void main() {
  test('pregunta', () {
    for (final text in [
      '¿Quedó lista?',
      'Quedó lista la verde?',
      'cuanto le falta a la roja',
      'Cuánto le falta a la roja',
      'Oye cuándo llega la caja',
      'Hola, dónde quedó la llave',
      'Ya. Quién abre mañana',
      'por qué no arrancó',
      'como va la crown',
      'Cómo dejo el almuerzo',
      'puedes revisar los frenos de la verde',
      'Podrías mandarle el presupuesto',
      'dime cuál falta',
      'Mándame una foto del piñón',
      'necesito saber si llegaron las cámaras',
      'avísame quién lo retiró',
      'me dices cuánto cobraste',
      'La verde está en el pasillo.\ncuál es la otra',
    ]) {
      expect(teamAsks(text), isTrue, reason: text);
    }
  });

  test('no pregunta', () {
    for (final text in [
      'Mañana llega una caja',
      'Cuando llegue la caja, revísala',
      'Hay que pedirle dos cámaras',
      'Lista. Las cámaras ya están anotadas',
      'me avisas cuando llegue',
      'Revísala apenas llegue y me dices si falta algo',
      'Como te dije, la roja va primero',
      'Que quede bien apretado',
      'Gracias',
      'Quedó en cualquier parte',
      'Se puede entregar hoy',
      '',
    ]) {
      expect(teamAsks(text), isFalse, reason: text);
    }
  });

  test('preguntar de vuelta no es contestar', () {
    for (final text in [
      '¿Cuál?',
      'cuál de las dos',
      '¿la verde?',
      'la verde?'
    ]) {
      expect(teamAsksBack(text), isTrue, reason: text);
    }
    for (final text in [
      'Lista, ¿le aviso?',
      'Sí. ¿Le cobro ahora?',
      'Sí, quedó lista',
      'mañana',
    ]) {
      expect(teamAsksBack(text), isFalse, reason: text);
    }
  });

  // Una nota de voz se lee en la base, después de enviada: el mismo mensaje no
  // puede esperar respuesta escrito y no esperarla dictado.
  test('la base pregunta con el mismo patrón', () {
    final sql = File('supabase/migrations/'
            '20261231047000_a_question_said_aloud_waits_too.sql')
        .readAsStringSync();
    final patterns = [
      for (final match
          in RegExp(r'\$re\$(.*?)\$re\$', dotAll: true).allMatches(sql))
        match.group(1),
    ];
    expect(patterns, [teamAsksPattern]);
  });
}
