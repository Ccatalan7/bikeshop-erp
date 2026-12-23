import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';

/// Los dibujos del diagnóstico rápido: un ícono propio por parte y las curvas
/// del piso de la franja. Los colores salen siempre del tema.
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
  // El neumático de frente, con su dibujo.
  'tire': '<rect x="6.5" y="2" width="11" height="20" rx="5.5"/>'
      '<path d="m7.5 6 4.5 2.4L16.5 6M6.5 11l5.5 2.6 5.5-2.6'
      'M7 16.2l5 2.4 5-2.4"/>',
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
