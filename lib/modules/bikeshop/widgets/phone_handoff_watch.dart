import 'dart:async';

import 'package:flutter/material.dart';

import '../../../shared/services/device_identity.dart';
import '../../../shared/services/notification_service.dart';
import '../pages/phone_intake_page.dart';
import '../services/phone_handoff.dart';

/// Abre en el celular lo que el computador le mandó, aunque la persona haya entrado a
/// la app por su cuenta y no por la notificación.
///
/// En los cuatro primeros envíos reales (2026-12-28) pasó lo mismo: apretar «Seguir en
/// el celular», tomar el teléfono y abrir la app a mano. La notificación quedaba atrás,
/// la app mostraba lo de antes, y había que volver al computador a mandarla otra vez.
///
/// Vive en el armazón de la sesión y no pinta nada. Un computador no pregunta.
class PhoneHandoffWatch extends StatefulWidget {
  const PhoneHandoffWatch({super.key, this.gateway, this.open});

  /// Los reemplaza una prueba.
  final PhoneHandoffGateway? gateway;
  final void Function(String route)? open;

  @override
  State<PhoneHandoffWatch> createState() => _PhoneHandoffWatchState();
}

class _PhoneHandoffWatchState extends State<PhoneHandoffWatch>
    with WidgetsBindingObserver {
  late final PhoneHandoffGateway _gateway =
      widget.gateway ?? const SupabasePhoneHandoffGateway();
  bool _asking = false;

  @override
  void initState() {
    super.initState();
    if (!DeviceIdentity.isPhone) return;
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _look());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_look());
  }

  Future<void> _look() async {
    if (_asking || !mounted) return;
    _asking = true;
    try {
      final task = await _gateway.waiting();
      // Quien tocó la notificación ya la tiene en pantalla.
      if (!mounted || task == null || PhoneIntakePage.showing(task.id)) return;
      (widget.open ?? NotificationService().openAsTapped)(task.route);
    } on Object catch (error) {
      debugPrint('No se supo si algo espera en este celular: $error');
    } finally {
      _asking = false;
    }
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
