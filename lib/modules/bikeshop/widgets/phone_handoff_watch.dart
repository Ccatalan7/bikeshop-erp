import 'dart:async';

import 'package:flutter/material.dart';

import '../../../shared/services/device_identity.dart';
import '../../../shared/services/notification_service.dart';
import '../../../shared/services/phone_links.dart';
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
  Timer? _expecting;

  @override
  void initState() {
    super.initState();
    if (!DeviceIdentity.isPhone) return;
    WidgetsBinding.instance.addObserver(this);
    phoneJustLinked.addListener(_expect);
    WidgetsBinding.instance.addPostFrameCallback((_) => _look());
  }

  @override
  void dispose() {
    _expecting?.cancel();
    phoneJustLinked.removeListener(_expect);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Quien vincula su celular lo hace para seguir ahí: el computador le manda la tarea
  /// apenas queda vinculado. La app la recibe como notificación; un navegador puede no
  /// recibir ninguna, y se pregunta por un rato.
  void _expect() {
    if (DeviceIdentity.opensByItself) return;
    var left = 10;
    _expecting?.cancel();
    _expecting = Timer.periodic(const Duration(seconds: 2), (clock) async {
      if (--left <= 0) clock.cancel();
      if (await _look()) clock.cancel();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_look());
  }

  /// Si encontró algo que abrir.
  Future<bool> _look() async {
    if (_asking || !mounted) return false;
    _asking = true;
    try {
      final task = await _gateway.waiting();
      // Quien tocó la notificación ya la tiene en pantalla.
      if (!mounted || task == null || PhoneIntakePage.showing(task.id)) {
        return false;
      }
      (widget.open ?? NotificationService().openAsTapped)(task.route);
      return true;
    } on Object catch (error) {
      debugPrint('No se supo si algo espera en este celular: $error');
      return false;
    } finally {
      _asking = false;
    }
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
