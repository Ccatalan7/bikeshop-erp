import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../../../shared/utils/row_search.dart';

/// Un color con que se anota una bici.
@immutable
class BikeColor {
  const BikeColor(this.name, this.swatch, [this.words = const []]);

  final String name;
  final Color swatch;

  /// De qué otras formas se ha escrito, sin tildes y en masculino.
  final List<String> words;
}

/// La paleta, por familia: siete por fila en el computador, cuatro en el teléfono.
///
/// El 2026-12-22 había 466 bicis con su color escrito a mano de 109 formas: «Negra»,
/// «NEGRO», «plmomo», y también «27.5» y «EXPERT». El dueño, ese día: «un field que
/// podría uno escribir cualquier weá. Debería ser un color picker».
///
/// Quien lee la foto anota sólo estos nombres: `_shared/bike_colors.ts` lleva los
/// mismos, en el mismo orden (`test/unit/bike_colors_test.dart` lo comprueba).
const kBikeColors = <BikeColor>[
  BikeColor('Negro', Color(0xFF25282D), ['black']),
  BikeColor('Grafito', Color(0xFF4A4F57), ['gris grafito', 'gris oscuro']),
  BikeColor('Gris', Color(0xFF8D939B), ['plomo', 'grey', 'gray']),
  BikeColor('Plateado', Color(0xFFC3C9D0),
      ['plata', 'silver', 'cromado', 'aluminio', 'gris plata', 'gris claro']),
  BikeColor('Blanco', Color(0xFFFAFAF8), ['white']),
  BikeColor('Crema', Color(0xFFE9DFC8), ['beige', 'hueso', 'marfil']),
  BikeColor('Café', Color(0xFF7A5230), ['marron', 'chocolate', 'caramelo']),
  BikeColor('Rojo', Color(0xFFD0342C), ['red']),
  BikeColor('Burdeo', Color(0xFF7A1F2B),
      ['granate', 'vino', 'rojo vino', 'rojo oscuro']),
  BikeColor('Naranjo', Color(0xFFF07A28), ['anaranjado', 'mandarina']),
  BikeColor('Mostaza', Color(0xFFCB9A1E)),
  BikeColor('Amarillo', Color(0xFFF4CF1F), ['yellow']),
  BikeColor('Dorado', Color(0xFFBFA05A), ['oro']),
  BikeColor('Bronce', Color(0xFFA9683F), ['cobre']),
  BikeColor('Rosado', Color(0xFFF09ABB), ['rosa', 'pink']),
  BikeColor('Fucsia', Color(0xFFD6338A), ['magenta']),
  BikeColor('Morado', Color(0xFF6E3FA8), ['violeta', 'purpura', 'purple']),
  BikeColor('Lila', Color(0xFFB39ADB), ['lavanda']),
  BikeColor('Azul marino', Color(0xFF1F2F5C), ['azul oscuro']),
  BikeColor('Azul', Color(0xFF2B5DB8), ['blue']),
  BikeColor('Azul eléctrico', Color(0xFF1F78FF), ['azul rey']),
  BikeColor(
      'Celeste', Color(0xFF7CC4EC), ['azul claro', 'azul cielo', 'azul bebe']),
  BikeColor('Calipso', Color(0xFF22B5BF),
      ['turquesa', 'cyan', 'cian', 'verde calipso']),
  BikeColor('Verde agua', Color(0xFF7ED6BC), ['menta', 'verde menta']),
  BikeColor('Verde limón', Color(0xFFA6D62B), [
    'lima',
    'fluor',
    'fosforescente',
    'verde lima',
    'verde manzana',
    'verde fluor',
    'verde fosforescente',
  ]),
  BikeColor('Verde', Color(0xFF2E9455), ['green']),
  BikeColor('Verde oscuro', Color(0xFF1F4D33), ['verde botella']),
  BikeColor('Verde oliva', Color(0xFF6F7438), ['oliva', 'verde militar']),
];

/// Los colores que nombra un texto, el principal primero.
@immutable
class BikeColors {
  const BikeColors(this.all, {this.whole = true});

  /// Lee «negra/verde», «plmomo con naranjo» o «Rojo, negro y blanco»: sin importar
  /// género, mayúsculas ni una letra cambiada.
  factory BikeColors.read(String? text) {
    final words = [
      for (final word in foldSearchText(text).split(RegExp('[^a-z0-9]+')))
        if (word.isNotEmpty) _plain(word),
    ];
    final found = <BikeColor>[];
    var whole = true;
    for (var at = 0; at < words.length; at++) {
      final pair =
          at + 1 < words.length ? _pair(words[at], words[at + 1]) : null;
      // «Naranjo flúor» es un naranjo, no un naranjo y un verde limón.
      final finish = found.isNotEmpty &&
          _finishes.any((finish) => _oneLetterAway(words[at], finish));
      final color = pair ?? (finish ? null : _spelled(words[at]));
      if (pair != null) at++;
      if (color == null) {
        whole = whole && _joining.contains(words[at]);
      } else if (!found.contains(color)) {
        found.add(color);
      }
    }
    return BikeColors(found, whole: whole && found.isNotEmpty);
  }

  final List<BikeColor> all;

  /// El texto son sólo colores: con sus nombres se dice lo mismo. «Negro con letras
  /// verdes» y «Rojo metálico» dicen algo más.
  final bool whole;

  /// Con más, una bici ya no se reconoce por su color.
  static const most = 4;

  /// «Rojo», «Rojo y negro», «Rojo, negro y blanco».
  String get text {
    if (all.isEmpty) return '';
    final rest = [for (final color in all.skip(1)) color.name.toLowerCase()];
    if (rest.isEmpty) return all.first.name;
    final last = rest.removeLast();
    return '${[all.first.name, ...rest].join(', ')} y $last';
  }
}

/// El color de una bici como se muestra: con los nombres de la paleta o, si dice algo
/// más que colores, como se escribió.
String? bikeColorLabel(String? text) {
  final written = text?.trim() ?? '';
  if (written.isEmpty) return null;
  final read = BikeColors.read(written);
  return read.whole
      ? read.text
      : written[0].toUpperCase() + written.substring(1);
}

final _byWord = <String, BikeColor>{
  for (final color in kBikeColors)
    for (final word in [foldSearchText(color.name), ...color.words])
      word: color,
};
const _joining = {'y', 'e', 'con', 'de', 'en', 'and'};
const _finishes = {
  'mate',
  'metalico',
  'metalizado',
  'cromado',
  'brillante',
  'perlado',
  'satinado',
  'fluor',
  'fosforescente',
};

/// «negras», «negra» y «negros» son «negro»; «rosa» y «lila» se quedan como están.
String _plain(String word) {
  String cut(int letters) => word.substring(0, word.length - letters);
  for (final one in [
    word,
    if (word.endsWith('s')) cut(1),
    if (word.endsWith('es')) cut(2),
  ]) {
    if (_byWord.containsKey(one)) return one;
    if (!one.endsWith('a')) continue;
    final masculine = '${one.substring(0, one.length - 1)}o';
    if (_byWord.containsKey(masculine)) return masculine;
  }
  return word;
}

BikeColor? _spelled(String words) {
  if (_byWord[words] case final color?) return color;
  for (final MapEntry(:key, :value) in _byWord.entries) {
    if (_oneLetterAway(words, key)) return value;
  }
  return null;
}

/// Un color de dos palabras. «Verde/lila» son dos colores, aunque le falte una letra
/// para «verde lima».
BikeColor? _pair(String first, String second) => _byWord.containsKey(second)
    ? _byWord['$first $second']
    : _spelled('$first $second');

/// Igual, o con una letra de más, de menos, cambiada o traspuesta. Una palabra corta
/// tiene que ir igual: con una letra cambiada ya es otra.
bool _oneLetterAway(String a, String b) {
  if (a == b) return true;
  if (a.length < 4 || b.length < 4 || (a.length - b.length).abs() > 1) {
    return false;
  }
  if (a.length == b.length) {
    final off = [
      for (var i = 0; i < a.length; i++)
        if (a[i] != b[i]) i
    ];
    return off.length == 1 ||
        off.length == 2 &&
            off[1] == off[0] + 1 &&
            a[off[0]] == b[off[1]] &&
            a[off[1]] == b[off[0]];
  }
  final (long, short) = a.length > b.length ? (a, b) : (b, a);
  var i = 0;
  while (i < short.length && long[i] == short[i]) {
    i++;
  }
  return long.substring(i + 1) == short.substring(i);
}
