import 'dart:async';

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../shared/services/device_identity.dart';

/// El permiso de Android para que una tarea se abra sola con el teléfono en uso:
/// «Mostrar sobre otras apps». Sin él se abre igual, al desbloquearlo.
class OpenAlonePermission {
  const OpenAlonePermission();

  /// Lo reemplaza una prueba.
  static OpenAlonePermission shared = const OpenAlonePermission();

  /// Donde no existe no falta nada.
  Future<bool> granted() async =>
      !DeviceIdentity.opensByItself ||
      await Permission.systemAlertWindow.isGranted;
  Future<bool> ask() async =>
      (await Permission.systemAlertWindow.request()).isGranted;
  Future<void> settings() => openAppSettings();
}

/// «Abrir automáticamente», y lo que falta para que funcione con el teléfono en uso.
class OpenAloneSwitch extends StatefulWidget {
  const OpenAloneSwitch(
      {super.key,
      required this.value,
      required this.onChanged,
      this.checked = true});
  final bool value;
  final ValueChanged<bool>? onChanged;

  /// Falso antes de vincular: el permiso se pide cuando ya sirve.
  final bool checked;

  @override
  State<OpenAloneSwitch> createState() => _OpenAloneSwitchState();
}

class _OpenAloneSwitchState extends State<OpenAloneSwitch>
    with WidgetsBindingObserver {
  bool _granted = true;

  /// Ya se pidió y sigue faltando: Android lo bloquea en las apps que no vienen de su
  /// tienda, y se destraba en los ajustes de la app. Al volver de ahí se pide de nuevo.
  bool _refused = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_check());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Vuelve de los ajustes de Android.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_check());
  }

  Future<void> _check() async {
    final granted = await OpenAlonePermission.shared.granted();
    if (mounted) setState(() => _granted = granted);
  }

  Future<void> _allow() async {
    if (_refused) {
      setState(() => _refused = false);
      return OpenAlonePermission.shared.settings();
    }
    final granted = await OpenAlonePermission.shared.ask();
    if (!mounted) return;
    setState(() {
      _granted = granted;
      _refused = !granted;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SwitchListTile(
        key: const ValueKey('phone-link-opens'),
        contentPadding: const EdgeInsets.only(left: 2),
        title: Text('Abrir automáticamente',
            style: theme.textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w600)),
        value: widget.value,
        onChanged: widget.onChanged,
      ),
      if (widget.checked && widget.value && !_granted)
        Row(children: [
          Expanded(
            child: Text(
                _refused
                    ? 'Si sale bloqueado: ⋮ › Permitir ajustes restringidos'
                    : 'Falta un permiso: «vb-ERP» en la lista',
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ),
          const SizedBox(width: 8),
          TextButton(
              key: const ValueKey('phone-link-allow'),
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: () => unawaited(_allow()),
              child: Text(_refused ? 'Ajustes' : 'Permitir')),
        ]),
    ]);
  }
}
