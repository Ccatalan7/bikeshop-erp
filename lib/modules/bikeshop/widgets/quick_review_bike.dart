import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';

/// Los dibujos del diagnóstico rápido son los del lienzo aprobado (v5):
/// un ícono propio por parte y la bici de la franja, con un punto sobre lo
/// que se está preguntando. Los colores salen siempre del tema.
const _glyphs = <String, String>{
  'drive': '<circle cx="10" cy="13" r="8"/><circle cx="10" cy="13" r="4"/>'
      '<path d="m10 13 9-10m-2 0h5"/>',
  'brake': '<circle cx="12" cy="12" r="10"/>'
      '<circle cx="12" cy="12" r="7.9" stroke-dasharray="1 2.1"/>'
      '<circle cx="12" cy="12" r="3"/>'
      '<path d="M12 9q1-2 4-2"/>'
      '<path transform="rotate(60 12 12)" d="M12 9q1-2 4-2"/>'
      '<path transform="rotate(120 12 12)" d="M12 9q1-2 4-2"/>'
      '<path transform="rotate(180 12 12)" d="M12 9q1-2 4-2"/>'
      '<path transform="rotate(240 12 12)" d="M12 9q1-2 4-2"/>'
      '<path transform="rotate(300 12 12)" d="M12 9q1-2 4-2"/>',
  'wheel': '<circle cx="12" cy="12" r="10"/><circle cx="12" cy="12" r="8"/>'
      '<circle cx="12" cy="12" r="1.5"/>'
      '<path d="M4 12h6.5m3 0H20M12 4v6.5m0 3V20M6.5 6.5l4.5 4.5m2 2 4.5 4.5'
      'm0-11L13 11m-2 2-4.5 4.5"/>',
  'chain': '<path d="M10 13a4.7 4.7 0 0 1 0-7l3-3a5 5 0 1 1 7 7l-3 3M14 11'
      'a4.7 4.7 0 0 1 0 7l-3 3a5 5 0 1 1-7-7l3-3M9 15l6-6"/>',
  'gears': '<circle cx="12" cy="12" r="9.7" stroke-width="2.4" '
      'stroke-dasharray="2.55 1.8"/><circle cx="12" cy="12" r="8.1"/>'
      '<circle cx="12" cy="12" r="5.2"/><circle cx="12" cy="12" r="1.9"/>',
  'shift': '<circle cx="8" cy="7" r="4.5"/><circle cx="15" cy="18" r="3.5"/>'
      '<path d="m4.5 10 7.7 10.1M12 5l6.2 11.4M8 7h.1m7 11h.1'
      'M11 4l6-2 3 3-4 6"/>',
  'hub': '<g transform="rotate(-32 12 12)"><path d="M1 11h4v2H1zm18 0h4v2h-4z'
      'M6 7q6 3 12 0v10q-6-3-12 0Z"/><rect x="4" y="4" width="3" height="16" '
      'rx="1"/><rect x="17" y="4" width="3" height="16" rx="1"/>'
      '<path d="M10 10h4M10 14h4M4 7h2m-2 10h2M18 7h2m-2 10h2"/></g>',
};

class QuickReviewGlyph extends StatelessWidget {
  const QuickReviewGlyph(this.part, {super.key, this.size = 23});

  final String part;
  final double size;

  @override
  Widget build(BuildContext context) {
    // Tres tonos de tema para reconocer la parte de un vistazo. El estado
    // nunca depende de ellos: lleva su ícono y su texto.
    final chart = VinabikeThemeRoles.of(context).chart;
    final color = switch (part) {
      'wheel' || 'gears' => chart.category(1),
      'drive' || 'chain' || 'hub' => chart.category(4),
      _ => Theme.of(context).colorScheme.primary,
    };
    return SvgPicture.string(
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" '
      'stroke="#000" stroke-width="1.6" stroke-linecap="round" '
      'stroke-linejoin="round">${_glyphs[part] ?? ''}</svg>',
      width: size,
      height: size,
      excludeFromSemantics: true,
      colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
    );
  }
}

/// Esquema de la pregunta en la cabecera de la revisión, no una foto ni
/// una segunda ficha de la bicicleta.
class QuickReviewBike extends StatelessWidget {
  const QuickReviewBike({super.key, required this.part});
  final String? part;

  static const _pins = <String, List<(int, int)>>{
    'drive': [(207, 155)],
    'brake': [(106, 139), (353, 139)],
    'wheel': [(65, 83), (395, 84)],
    'chain': [(149, 168)],
    'gears': [(106, 139)],
    'shift': [(101, 165)],
    'hub': [(106, 139), (353, 139)],
  };

  @override
  Widget build(BuildContext context) => SvgPicture.string(
        _drawing(VinabikeThemeRoles.of(context).shell),
        fit: BoxFit.contain,
        alignment: Alignment.bottomRight,
        excludeFromSemantics: true,
      );

  String _drawing(VinabikeShellRoles shell) {
    String hex(Color color) => '#'
        '${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
    final mark = hex(shell.dirty);
    final back = hex(shell.canvas);
    final light = hex(shell.foreground);
    final fine = hex(shell.mutedForeground);
    final spokes = [
      for (var i = 0; i < 28; i++)
        '<path d="M-3 -4 L0 -64" transform="rotate(${i * 360 / 28})"/>',
    ].join();
    String wheel(int x) => '<g transform="translate($x 139)">'
        '<circle r="70" stroke="$back" stroke-width="9"/>'
        '<circle r="74.4" stroke="$fine" stroke-width="1.3"/>'
        '<circle r="65" stroke="$light" stroke-width="2.3"/>'
        '<g stroke="$light" stroke-width=".67" opacity=".65">$spokes</g>'
        '<circle r="18" stroke="$fine" stroke-width="3"/>'
        '<circle r="14" stroke="$light" stroke-dasharray="4 2" stroke-width="2"/>'
        '<circle r="6" fill="${hex(shell.raised)}" stroke="$light" stroke-width="2"/>'
        '<path d="M-55 -42A70 70 0 0 1 -21 -66 M56 41A70 70 0 0 1 22 66" '
        'stroke="$mark" stroke-width="2.4"/></g>';
    final pins = [
      for (final (x, y) in _pins[part] ?? const <(int, int)>[])
        '<g transform="translate($x $y)">'
            '<circle r="18" fill="$mark" fill-opacity=".21" stroke="$mark" stroke-opacity=".64"/>'
            '<circle r="10" stroke="$back" stroke-width="3" fill="$mark"/>'
            '<circle r="3.5" fill="$back"/></g>',
    ].join();
    return '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 460 232" '
        'fill="none" stroke-linejoin="round" stroke-linecap="round">'
        '<ellipse cx="229" cy="215" rx="207" ry="6" fill="$back" opacity=".66"/>'
        '${wheel(106)}${wheel(353)}'
        '<g stroke="$light" stroke-width="5"><path d="M156 18 187 102M314 49 302 20l24 -4m-7-2 29 1"/></g>'
        '<path d="M143 15q-4 2 0 7l36-2 14-4q-7-6-21-3Z" fill="$back" stroke="$fine" stroke-width="1.6"/>'
        '<path d="M170 60L106 139 208 156 173 59" stroke="$mark" stroke-width="6"/>'
        '<path d="M175 58 309 44 319 70 208 156 176 58Z" stroke="$mark" stroke-width="10"/>'
        '<path d="M309 46l-129 13 30 91 103-81" stroke="$light" stroke-width="1.8" opacity=".66"/>'
        '<path d="M319 66 337 115Q342 132 353 139" stroke="$mark" stroke-width="9"/>'
        '<path d="M320 68 340 119" stroke="$light" stroke-width="2"/>'
        '<path d="M330 85l9 24" stroke="$back" stroke-width="8"/>'
        '<path d="M252 112l30-24m-26 25 20-16M192 55l31-3" stroke="$back" stroke-width="2.5"/>'
        '<path d="M345 15q-33 46-31 30Q261 23 188 60" stroke="$fine" stroke-width="1.6"/>'
        '<path d="M335 15l17 1" stroke="$fine" stroke-width="7"/>'
        '<path d="M348 18l-4 12" stroke="$light" stroke-width="2"/>'
        '<g stroke="$fine"><circle cx="208" cy="156" r="20" stroke-width="4" fill="$back"/>'
        '<circle cx="208" cy="156" r="14" stroke-width="2" stroke-dasharray="3 3"/>'
        '<path d="M208 156l-18-22h-10m28 22 18 21h11" stroke-width="4"/>'
        '<path d="M206 135 105 127Q89 134 106 150l-6 14 108 13" stroke-width="1.8"/>'
        '<circle cx="101" cy="162" r="5" stroke-width="3"/></g>'
        '$pins</svg>';
  }
}

/// Las curvas del piso detrás de la bici, que llenan el borde de la franja.
class QuickReviewContour extends StatelessWidget {
  const QuickReviewContour({super.key});

  static final _svg = '<svg xmlns="http://www.w3.org/2000/svg" '
      'viewBox="0 0 520 220" fill="none" stroke="#000" stroke-width=".7">'
      '${[
    for (var i = 0; i < 21; i++)
      '<path d="M${i * 13} 225 Q105 148 270 ${119 + i * 5} '
          'T${485 + i * 8} -8"/>',
  ].join()}</svg>';

  @override
  Widget build(BuildContext context) => SvgPicture.string(
        _svg,
        fit: BoxFit.fill,
        excludeFromSemantics: true,
        colorFilter: ColorFilter.mode(
            VinabikeThemeRoles.of(context)
                .shell
                .foreground
                .withValues(alpha: .1),
            BlendMode.srcIn),
      );
}
