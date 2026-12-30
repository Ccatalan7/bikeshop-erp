import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../services/web_notices/web_notices.dart';
import '../themes/vinabike_theme_roles.dart';
import '../utils/notification_deep_link.dart';
import 'vb_status_pill.dart';

/// Un mensaje del equipo que esta persona no ha visto: de quién y desde cuándo.
typedef TeamMessageWaiting = ({String from, DateTime at});

/// Ofrece los avisos a quien usa el ERP en su teléfono desde el navegador y no
/// le suena ninguno. En un iPhone sin el ícono en la pantalla de inicio no hay
/// cómo pedirlos: abre los pasos ([noticesHerePath]).
class WebNoticesPrompt extends StatefulWidget {
  const WebNoticesPrompt({
    super.key,
    this.notices,
    this.waiting,
    required this.open,
  });

  final WebNotices? notices;

  /// Con uno, la píldora dice quién escribió, y vuelve aunque hoy hayan dicho
  /// «Ahora no» antes de que llegara.
  final TeamMessageWaiting? waiting;

  /// Abre una ruta encima de lo que la persona tenía.
  final void Function(String route) open;

  @override
  State<WebNoticesPrompt> createState() => _WebNoticesPromptState();
}

class _WebNoticesPromptState extends State<WebNoticesPrompt> {
  late final WebNotices _notices = widget.notices ?? WebNotices.instance;

  @override
  void initState() {
    super.initState();
    _notices.addListener(_firstOpening);
    WidgetsBinding.instance.addPostFrameCallback((_) => _firstOpening());
  }

  @override
  void dispose() {
    _notices.removeListener(_firstOpening);
    super.dispose();
  }

  void _firstOpening() {
    if (mounted && _notices.takeFirstOpening()) widget.open(noticesHerePath);
  }

  Future<void> _act() async {
    // Desde el ícono se piden con este mismo toque: el navegador lo exige. La
    // página espera después el toque del aviso de prueba.
    if (_notices.state == WebNoticesState.off && !await _notices.turnOn()) {
      return;
    }
    if (mounted) widget.open(noticesHerePath);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _notices,
        builder: (context, _) {
          final waiting = widget.waiting;
          if (!_notices.offers(waitingSince: waiting?.at)) {
            return const SizedBox.shrink();
          }
          final roles = VinabikeThemeRoles.of(context);
          final tone = waiting == null ? roles.info : roles.warning;
          final device = defaultTargetPlatform == TargetPlatform.iOS
              ? 'Este iPhone no suena'
              : 'Este celular no suena';
          final direct = _notices.state == WebNoticesState.off;
          return Padding(
            key: const ValueKey('web-notices-offer'),
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
            child: Center(
              heightFactor: 1,
              child: VbStatusPill(
                tone: tone,
                icon: Icons.notifications_off_outlined,
                title: waiting == null
                    ? device
                    : 'Te escribió ${waiting.from} y no sonó',
                maxLines: 2,
                busy: _notices.busy,
                trailing: [
                  TextButton(
                    onPressed: _notices.busy ? null : () => unawaited(_act()),
                    style: TextButton.styleFrom(
                      foregroundColor: tone.accent,
                      minimumSize: const Size(48, 48),
                    ),
                    child: Text(direct ? 'Activar' : 'Arreglar'),
                  ),
                  IconButton(
                    onPressed: _notices.busy
                        ? null
                        : () => unawaited(_notices.notNow()),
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
