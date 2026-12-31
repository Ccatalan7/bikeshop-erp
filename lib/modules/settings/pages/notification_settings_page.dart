import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import '../../../../shared/services/notification_service.dart';
import '../../../../shared/services/web_notices/web_notices.dart';
import '../../../../shared/utils/notification_deep_link.dart';
import '../../../../shared/widgets/quick_ui_settings_button.dart';

class NotificationSettingsPage extends StatelessWidget {
  const NotificationSettingsPage({super.key});

  void _say(BuildContext context, String words) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(words)));

  void _copyToken(BuildContext context, String token) {
    Clipboard.setData(ClipboardData(text: token));
    _say(context, 'Token copiado al portapapeles');
  }

  void _sendTestNotification(BuildContext context) {
    if (!NotificationService().notificationsEnabled) {
      _say(context, 'Activa las notificaciones antes de probarlas');
      return;
    }
    NotificationService().showLocalNotification(
      'Notificación de Prueba',
      '¡Si estás viendo esto, las notificaciones funcionan!',
    );
    _say(context, 'Notificación de prueba enviada');
  }

  @override
  Widget build(BuildContext context) {
    final token = NotificationService().fcmToken;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notificaciones'),
      ),
      body: ListView(
        children: [
          const _ClosedPageNotices(),
          const NotificationPreferences(inPage: true),
          const Divider(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
            child: Text(
              'Diagnóstico (Debug)',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.token, color: Colors.orange),
            title: const Text('FCM Token'),
            subtitle: Text(
              token != null
                  ? '${token.substring(0, 10)}...${token.substring(token.length - 5)}'
                  : 'No disponible (Desktop o Sin Permiso)',
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
            ),
            trailing: IconButton(
              icon: const Icon(Icons.copy),
              onPressed:
                  token != null ? () => _copyToken(context, token) : null,
            ),
          ),
          ListTile(
            leading: const Icon(Icons.bug_report, color: Colors.green),
            title: const Text('Probar Notificación Local'),
            subtitle:
                const Text('Envía una alerta inmediata en este dispositivo'),
            trailing: OutlinedButton(
              onPressed: () => _sendTestNotification(context),
              child: const Text('Probar'),
            ),
          ),
        ],
      ),
    );
  }
}

/// En la página del ERP: los avisos con ella cerrada, en este navegador.
class _ClosedPageNotices extends StatelessWidget {
  const _ClosedPageNotices();

  @override
  Widget build(BuildContext context) {
    final notices = WebNotices.instance;
    return ListenableBuilder(
      listenable: notices,
      builder: (context, _) {
        final state = notices.state;
        if (state == WebNoticesState.unavailable) {
          return const SizedBox.shrink();
        }
        final accent = Theme.of(context).colorScheme.primary;
        void steps() => unawaited(context.push(noticesHerePath));
        if (state == WebNoticesState.needsIcon ||
            state == WebNoticesState.blocked) {
          return ListTile(
            leading: Icon(Icons.notifications_off_outlined, color: accent),
            title: const Text('Avisos con el ERP cerrado'),
            subtitle: Text(state == WebNoticesState.needsIcon
                ? 'Falta el ícono en la pantalla de inicio'
                : 'Bloqueados en los ajustes del aparato'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: steps,
          );
        }
        final on = state == WebNoticesState.on;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SwitchListTile(
              secondary:
                  Icon(Icons.notifications_active_outlined, color: accent),
              title: const Text('Avisos con el ERP cerrado'),
              subtitle: Text(notices.failed
                  ? 'No se activaron'
                  : on
                      ? 'Activos en este navegador'
                      : 'Apagados en este navegador'),
              value: on,
              onChanged: notices.busy
                  ? null
                  : (on) => on ? notices.turnOn() : notices.turnOff(),
            ),
            if (on)
              ListTile(
                leading: Icon(Icons.notification_add_outlined, color: accent),
                title: const Text('Probar'),
                subtitle: Text(
                    notices.proved ? 'Ya sonó aquí' : 'Todavía sin probar'),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: steps,
              ),
          ],
        );
      },
    );
  }
}
