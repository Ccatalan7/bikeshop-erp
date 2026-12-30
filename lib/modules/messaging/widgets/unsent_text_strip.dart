import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';

/// Arriba del chat: lo que quedó escrito sin enviar, y por qué.
///
/// Usa todo el ancho. Hasta el 2026-12-30 los botones iban al lado del texto, y
/// en la barra derecha lo dejaban en un tercio, con el título en cuatro líneas.
class UnsentTextStrip extends StatelessWidget {
  const UnsentTextStrip({
    super.key,
    required this.title,
    required this.detail,
    required this.onDiscard,
    this.text,
    this.onUse,
  });

  final String title;
  final String detail;

  /// Nulo si ya está en el campo de abajo: no se muestra dos veces.
  final String? text;

  /// Lo lleva al campo. Nulo mientras no se pueda enviar.
  final VoidCallback? onUse;
  final VoidCallback onDiscard;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tone = VinabikeThemeRoles.of(context).info;
    final text = this.text;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 6, 6, 10),
      decoration: BoxDecoration(
        color: tone.container,
        border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.edit_note_rounded, size: 20, color: tone.accent),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: tone.onContainer,
                      ),
                    ),
                    Text(
                      detail,
                      style: TextStyle(fontSize: 12.5, color: tone.onContainer),
                    ),
                  ],
                ),
              ),
              if (text != null && onUse != null)
                TextButton(onPressed: onUse, child: const Text('Usar')),
              IconButton(
                tooltip: 'Descartar borrador',
                onPressed: onDiscard,
                color: tone.onContainer,
                icon: const Icon(Icons.close, size: 18),
              ),
            ],
          ),
          if (text != null)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(top: 6, right: 10),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: scheme.surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: scheme.outlineVariant),
              ),
              child: Text(
                text,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.35,
                  color: scheme.onSurface,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
