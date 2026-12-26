import 'dart:async';

import 'package:flutter/material.dart';

import '../services/web_notices/web_notices.dart';
import '../themes/vinabike_theme_roles.dart';
import 'vb_status_pill.dart';

/// Ofrece los avisos una vez a quien usa el ERP desde la pantalla de inicio de
/// su teléfono. Después se cambian en Configuración › Notificaciones.
class WebNoticesPrompt extends StatelessWidget {
  const WebNoticesPrompt({super.key, this.notices});

  final WebNotices? notices;

  @override
  Widget build(BuildContext context) {
    final notices = this.notices ?? WebNotices.instance;
    return ListenableBuilder(
      listenable: notices,
      builder: (context, _) {
        if (!notices.offers) return const SizedBox.shrink();
        final tone = VinabikeThemeRoles.of(context).info;
        return Padding(
          key: const ValueKey('web-notices-offer'),
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
          child: Center(
            heightFactor: 1,
            child: VbStatusPill(
              tone: tone,
              icon: Icons.notifications_active_outlined,
              title: 'Recibir avisos',
              busy: notices.busy,
              trailing: [
                TextButton(
                  onPressed:
                      notices.busy ? null : () => unawaited(notices.turnOn()),
                  style: TextButton.styleFrom(
                    foregroundColor: tone.accent,
                    minimumSize: const Size(48, 48),
                  ),
                  child: const Text('Activar'),
                ),
                IconButton(
                  onPressed:
                      notices.busy ? null : () => unawaited(notices.notNow()),
                  icon: const Icon(Icons.close_rounded, size: 18),
                  color: tone.onContainer,
                  tooltip: 'Ahora no',
                  constraints:
                      const BoxConstraints(minWidth: 48, minHeight: 48),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
