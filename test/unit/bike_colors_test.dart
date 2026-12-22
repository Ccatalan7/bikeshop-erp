import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/config/bike_colors.dart';

List<String> names(String? text) =>
    [for (final color in BikeColors.read(text).all) color.name];

void main() {
  test('lee el color como lo escribió el taller', () {
    // Lo que había en producción el 2026-12-22.
    const written = {
      'NEGRA': ['Negro'],
      'ploma': ['Gris'],
      'Negra/Verde': ['Negro', 'Verde'],
      'Negra con Rosado': ['Negro', 'Rosado'],
      'negra azul': ['Negro', 'Azul'],
      'Plmomo con Naranjo': ['Gris', 'Naranjo'],
      'Negro azukl': ['Negro', 'Azul'],
      'Black/White': ['Negro', 'Blanco'],
      'Azul Marino': ['Azul marino'],
      'Azul, Negro': ['Azul', 'Negro'],
      'Rojo Vino': ['Burdeo'],
      'Verde Calipso': ['Calipso'],
      'Verde Fosforecente': ['Verde limón'],
      'Roja': ['Rojo'],
      'Rosa': ['Rosado'],
      'Café/Bronce': ['Café', 'Bronce'],
    };
    for (final MapEntry(:key, :value) in written.entries) {
      expect(names(key), value, reason: key);
      expect(BikeColors.read(key).whole, isTrue, reason: key);
    }
  });

  test('lo que dice algo más que colores se muestra como se escribió', () {
    const more = {
      'Negro con Letras Verdes': ['Negro', 'Verde'],
      'Negra con detalles en Rojo': ['Negro', 'Rojo'],
      'Rojo Metálico': ['Rojo'],
      'Azul Cromado': ['Azul'],
      'naranjo flúor': ['Naranjo'],
      'EXPERT': <String>[],
      '27.5': <String>[],
      'con calcomanías': <String>[],
    };
    for (final MapEntry(:key, :value) in more.entries) {
      expect(names(key), value, reason: key);
      expect(BikeColors.read(key).whole, isFalse, reason: key);
    }
    expect(
        bikeColorLabel('negro con letras verdes'), 'Negro con letras verdes');
    expect(bikeColorLabel('Azul QA'), 'Azul QA');
  });

  test('una palabra exacta nunca se lee como su vecina', () {
    expect(names('lila'), ['Lila']);
    expect(names('lima'), ['Verde limón']);
    expect(names('verde/lila'), ['Verde', 'Lila']);
    expect(names('roja'), isNot(names('rosa')));
    expect(names('dorada'), ['Dorado']);
  });

  test('se escribe siempre igual, con el principal primero', () {
    expect(bikeColorLabel('negra'), 'Negro');
    expect(bikeColorLabel('ROJA/negra'), 'Rojo y negro');
    expect(bikeColorLabel('rojo, NEGRO, blanca'), 'Rojo, negro y blanco');
    expect(bikeColorLabel('azul marino/blanco'), 'Azul marino y blanco');
    expect(bikeColorLabel(null), isNull);
    expect(bikeColorLabel('  '), isNull);
  });

  test('cada nombre de la paleta se vuelve a leer a sí mismo', () {
    for (final color in kBikeColors) {
      expect(names(color.name), [color.name]);
      expect(bikeColorLabel(color.name), color.name);
    }
    expect({for (final color in kBikeColors) color.swatch}.length,
        kBikeColors.length);
  });

  test('quien lee la foto conoce los mismos colores', () {
    final server =
        File('supabase/functions/_shared/bike_colors.ts').readAsStringSync();
    final list = server.substring(
        server.indexOf('bikeColors = ['), server.indexOf('] as const'));
    expect([for (final match in RegExp('"([^"]+)"').allMatches(list)) match[1]],
        [for (final color in kBikeColors) color.name]);
  });
}
