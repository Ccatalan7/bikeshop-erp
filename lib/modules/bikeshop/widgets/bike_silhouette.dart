import 'package:flutter/material.dart';

import '../models/bikeshop_models.dart';
import '../services/bike_type_review.dart';

/// Qué dibujo le toca: lo dicen el tipo y el aro. Una aro 20 es de niño aunque
/// diga «MTB hardtail» (dueño, 2026-12-21: «siluetas como si fueran bicicletas
/// grandes»), y una rueda suelta no es una bici.
String bikeSilhouetteFamily(BikeType? type,
    {String? wheelSize, BikeObject? object}) {
  switch (object) {
    case BikeObject.wheel:
      return 'wheel';
    case BikeObject.wheelchair:
      return 'wheelchair';
    case BikeObject.scooter:
      return 'scooter';
    case null:
  }
  final small = smallBikeWheel(wheelSize);
  final own = switch (type) {
    BikeType.bmx => 'bmx',
    BikeType.folding => 'folding',
    BikeType.electric => 'electric',
    // Una de paseo aro 24 se dibuja casi igual a la adulta; una aro 20, no.
    BikeType.cruiser when small == null || small > 20 => 'cruiser',
    BikeType.paseo when small == null || small > 20 => 'city',
    BikeType.fixie => 'fixie',
    _ => null,
  };
  if (own != null) return own;
  if (small != null) {
    if (small > 20) return 'youth_mtb';
    return small > 16 ? 'youth' : 'child';
  }
  return switch (type) {
    BikeType.mountainHardtail => 'hardtail',
    BikeType.mountain => 'mtb',
    BikeType.road => 'road',
    BikeType.gravel => 'gravel',
    BikeType.hybrid => 'hybrid',
    BikeType.child => 'child',
    _ => 'neutral',
  };
}

/// Local, theme-tinted profile for unknown models and failed downloads.
class BikeSilhouette extends StatelessWidget {
  const BikeSilhouette(
      {super.key,
      required this.bikeType,
      this.wheelSize,
      this.object,
      this.colorText,
      this.semanticLabel});
  final BikeType? bikeType;
  final String? wheelSize;
  final BikeObject? object;
  final String? colorText;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final family =
        bikeSilhouetteFamily(bikeType, wheelSize: wheelSize, object: object);
    final color = colorText?.trim().toLowerCase();
    final label = semanticLabel == null || color == null || color.isEmpty
        ? semanticLabel
        : '$semanticLabel · Color registrado $color';
    return Padding(
      padding: const EdgeInsets.all(6),
      child: Image.asset(
        'assets/images/bike_profile_$family.webp',
        fit: BoxFit.contain,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        excludeFromSemantics: label == null,
        semanticLabel: label,
      ),
    );
  }
}

/// A system number marks a region, never a component inferred from an image.
class BikeSystemMarkers extends StatelessWidget {
  const BikeSystemMarkers(
      {super.key, required this.markers, required this.child});
  final List<BikeSilhouetteMarker> markers;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (markers.isEmpty) return child;
    final scheme = Theme.of(context).colorScheme;
    return Stack(fit: StackFit.expand, children: [
      child,
      for (final marker in markers)
        Align(
          alignment: switch (marker.anchor) {
            BikeSilhouetteAnchor.frame => const Alignment(.04, -.55),
            BikeSilhouetteAnchor.drivetrain => const Alignment(-.76, .18),
            BikeSilhouetteAnchor.bottomBracket => const Alignment(-.15, .48),
            BikeSilhouetteAnchor.brakes => const Alignment(.64, -.18),
            BikeSilhouetteAnchor.wheels => const Alignment(.82, .56),
            BikeSilhouetteAnchor.cockpit => const Alignment(.46, -.94),
          },
          child: Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: scheme.primary,
                border: Border.all(color: scheme.surface, width: 2)),
            child: Text(marker.label,
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: scheme.onPrimary)),
          ),
        ),
    ]);
  }
}

/// Un número sobre un sistema del dibujo.
class BikeSilhouetteMarker {
  const BikeSilhouetteMarker({required this.anchor, required this.label});

  final BikeSilhouetteAnchor anchor;
  final String label;
}

/// Dónde cae cada sistema en el dibujo de cualquier tipo de bici.
enum BikeSilhouetteAnchor {
  frame,
  drivetrain,
  bottomBracket,
  brakes,
  wheels,
  cockpit
}

/// El color de una bici leído del texto que escribió el taller.
@immutable
class BikePaint {
  const BikePaint(this.primary, [this.secondary]);

  /// Cuadro delantero.
  final Color primary;

  /// Triángulo trasero cuando el texto nombra dos colores.
  final Color? secondary;
}

/// Lee el color de una bici desde texto libre.
///
/// El 2026-10-02 había 360 bicis con color escrito de 84 formas: «negra» y
/// «negro», «azul marino», «negra/verde», «negra con rosado», «plmomo con
/// naranjo», «negro azukl». Se reconoce la palabra (con un error de tipeo de
/// una letra en palabras de cuatro o más) y, si hay dos colores distintos, el
/// segundo pinta el triángulo trasero. Sin color reconocible devuelve null y
/// el dibujo queda con el cuadro vacío, para no confundirlo con una bici gris.
BikePaint? bikePaintFromText(String? text) {
  final words = _normalizeColorText(text)
      .split(RegExp(r'[^a-z]+'))
      .where((word) => word.isNotEmpty)
      .toList(growable: false);
  if (words.isEmpty) return null;

  final found = <Color>[];
  var index = 0;
  while (index < words.length) {
    Color? color;
    var consumed = 1;
    if (index + 1 < words.length) {
      color = _twoWordColors['${words[index]} ${words[index + 1]}'];
      if (color != null) consumed = 2;
    }
    color ??= _singleWordColor(words[index]);
    if (color != null && !found.contains(color)) found.add(color);
    index += consumed;
  }
  if (found.isEmpty) return null;
  return BikePaint(found.first, found.length > 1 ? found[1] : null);
}

String _normalizeColorText(String? value) => (value ?? '')
    .trim()
    .toLowerCase()
    .replaceAll('á', 'a')
    .replaceAll('é', 'e')
    .replaceAll('í', 'i')
    .replaceAll('ó', 'o')
    .replaceAll('ú', 'u')
    .replaceAll('ü', 'u')
    .replaceAll('ñ', 'n');

Color? _singleWordColor(String word) {
  final exact = _oneWordColors[word] ??
      (word.length > 3 && word.endsWith('s')
          ? _oneWordColors[word.substring(0, word.length - 1)]
          : null);
  if (exact != null) return exact;
  if (word.length < 4) return null;
  for (final entry in _oneWordColors.entries) {
    if (entry.key.length >= 4 && _withinOneEdit(word, entry.key)) {
      return entry.value;
    }
  }
  return null;
}

/// Una inserción, borrado, cambio o transposición de letras.
bool _withinOneEdit(String a, String b) {
  if (a == b) return true;
  final lengthGap = (a.length - b.length).abs();
  if (lengthGap > 1) return false;
  if (a.length == b.length) {
    final diffs = <int>[
      for (var i = 0; i < a.length; i++)
        if (a.codeUnitAt(i) != b.codeUnitAt(i)) i,
    ];
    if (diffs.length == 1) return true;
    return diffs.length == 2 &&
        diffs[1] == diffs[0] + 1 &&
        a[diffs[0]] == b[diffs[1]] &&
        a[diffs[1]] == b[diffs[0]];
  }
  final longer = a.length > b.length ? a : b;
  final shorter = a.length > b.length ? b : a;
  var i = 0;
  var j = 0;
  var skipped = false;
  while (i < longer.length && j < shorter.length) {
    if (longer.codeUnitAt(i) == shorter.codeUnitAt(j)) {
      i++;
      j++;
    } else {
      if (skipped) return false;
      skipped = true;
      i++;
    }
  }
  return true;
}

const _black = Color(0xFF25282D);
const _grey = Color(0xFF8D939B);
const _lead = Color(0xFF7B8087);
const _graphite = Color(0xFF4A4F57);
const _white = Color(0xFFF6F6F3);
const _cream = Color(0xFFE9DFC8);
const _blue = Color(0xFF2F5FB3);
const _navy = Color(0xFF24365F);
const _electricBlue = Color(0xFF2D6BF0);
const _skyBlue = Color(0xFF6BB8E6);
const _teal = Color(0xFF2AB3B8);
const _aqua = Color(0xFF4DB6A4);
const _red = Color(0xFFC9352B);
const _wine = Color(0xFF7A1F2B);
const _green = Color(0xFF2E8B57);
const _darkGreen = Color(0xFF2E5E3E);
const _lime = Color(0xFF9BCB2C);
const _yellow = Color(0xFFE9C21A);
const _gold = Color(0xFFC9A23A);
const _orange = Color(0xFFE8742A);
const _pink = Color(0xFFE58FB0);
const _fuchsia = Color(0xFFD6338A);
const _purple = Color(0xFF6E4AA8);
const _lilac = Color(0xFFA48AD4);
const _brown = Color(0xFF7A5230);
const _chrome = Color(0xFFB9C0C8);
const _copper = Color(0xFFB06A3B);

const _twoWordColors = <String, Color>{
  'azul marino': _navy,
  'azul electrico': _electricBlue,
  'azul cromado': _blue,
  'verde agua': _aqua,
  'verde oscuro': _darkGreen,
  'verde militar': _darkGreen,
  'verde limon': _lime,
  'rojo vino': _wine,
  'gris oscuro': _graphite,
  'gris claro': _chrome,
};

const _oneWordColors = <String, Color>{
  'negro': _black,
  'negra': _black,
  'gris': _grey,
  'plomo': _lead,
  'grafito': _graphite,
  'blanco': _white,
  'blanca': _white,
  'crema': _cream,
  'beige': _cream,
  'hueso': _cream,
  'azul': _blue,
  'celeste': _skyBlue,
  'cyan': _teal,
  'turquesa': _teal,
  'calipso': _teal,
  'rojo': _red,
  'roja': _red,
  'burdeo': _wine,
  'granate': _wine,
  'vino': _wine,
  'verde': _green,
  'oliva': _darkGreen,
  'lima': _lime,
  'fluor': _lime,
  'amarillo': _yellow,
  'amarilla': _yellow,
  'dorado': _gold,
  'dorada': _gold,
  'naranja': _orange,
  'naranjo': _orange,
  'anaranjado': _orange,
  'rosa': _pink,
  'rosado': _pink,
  'rosada': _pink,
  'fucsia': _fuchsia,
  'morado': _purple,
  'morada': _purple,
  'violeta': _purple,
  'purpura': _purple,
  'lila': _lilac,
  'cafe': _brown,
  'marron': _brown,
  'cromado': _chrome,
  'cromada': _chrome,
  'plateado': _chrome,
  'plateada': _chrome,
  'plata': _chrome,
  'aluminio': _chrome,
  'cobre': _copper,
  'bronce': _copper,
  // Verde, amarillo y rojo: la escribió así un cliente y se reconoce.
  'jamaiquina': _green,
  'rasta': _green,
};
