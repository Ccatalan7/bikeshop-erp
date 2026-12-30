import 'package:flutter_test/flutter_test.dart';

import 'package:vinabike_erp/modules/messaging/utils/team_wants.dart';

/// Cuándo un mensaje ofrece anotar un repuesto, y con qué se busca.
void main() {
  test('dice qué hay que pedir', () {
    for (final (text, title, search) in [
      ('¿Quedó lista? Hay que pedirle dos cámaras.', '2 cámaras', 'cámara'),
      ('Hay que pedirle 2 cámaras aro 20', '2 cámaras aro 20', 'cámara 20'),
      (
        'hay que pedir un neumático 29 para la roja',
        'Neumático 29',
        'neumático 29'
      ),
      ('Pídele dos piñones a Andes', '2 piñones', 'piñón'),
      (
        'Falta comprar pastillas de freno.',
        'Pastillas de freno',
        'pastilla freno'
      ),
      (
        'La verde está lista, pero hay que encargarle el sillín',
        'Sillín',
        'sillín'
      ),
      (
        'Hay que pedirle un par de cámaras y un cassette',
        '2 cámaras',
        'cámara'
      ),
      (
        'Tenemos que pedir la cadena de 9 mañana mismo',
        'Cadena de 9',
        'cadena 9'
      ),
    ]) {
      final wanted = teamWantsPart(text);
      expect((wanted?.title, wanted?.search), (title, search), reason: text);
    }
  });

  test('no dice qué hay que pedir', () {
    for (final text in [
      '¿Quedó lista?',
      'Mañana llega una caja',
      'Hay que pedir hora',
      'Hay que pedirle perdón',
      'Hay que pedir.',
      'Las cámaras ya están pedidas',
      'Hay que revisarle los frenos',
      'Falta pedir algo más',
      '',
    ]) {
      expect(teamWantsPart(text)?.title, isNull, reason: text);
    }
  });
}
