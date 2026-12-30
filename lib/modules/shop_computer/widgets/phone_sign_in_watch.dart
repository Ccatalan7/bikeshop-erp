import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../shared/services/device_identity.dart';
import '../../../shared/services/notification_service.dart';
import '../../../shared/services/tenant_table_changes.dart';
import '../../../shared/utils/notification_deep_link.dart';
import '../pages/phone_sign_in_page.dart';
import '../services/phone_sign_in_gateway.dart';

/// Abre en el teléfono la pregunta del computador del taller, aunque el aviso no haya
/// sonado o la persona haya entrado al ERP por su cuenta: es lo que se hace parado
/// frente a la pantalla.
///
/// Vive en el armazón de la sesión y no pinta nada. Un computador no pregunta.
class PhoneSignInWatch extends StatefulWidget {
  const PhoneSignInWatch({super.key, this.gateway, this.open, this.listen});

  /// Los reemplaza una prueba. [listen] avisa cuando cambia algo de esta persona, y
  /// devuelve cómo dejar de escuchar.
  final PhoneSignInGateway? gateway;
  final void Function(String route)? open;
  final Future<Future<void> Function()> Function(VoidCallback changed)? listen;

  @override
  State<PhoneSignInWatch> createState() => _PhoneSignInWatchState();
}

class _PhoneSignInWatchState extends State<PhoneSignInWatch>
    with WidgetsBindingObserver {
  late final _gateway = widget.gateway ?? const SupabasePhoneSignInGateway();
  Future<void> Function()? _silence;
  bool _asking = false;

  @override
  void initState() {
    super.initState();
    if (!DeviceIdentity.isPhone) return;
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _look());
    unawaited((widget.listen ?? _hear)(_look).then((silence) {
      if (mounted) {
        _silence = silence;
      } else {
        unawaited(silence());
      }
    }, onError: (Object error) {
      debugPrint('Sin aviso en vivo del computador: ${error.runtimeType}');
    }));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_silence?.call());
    super.dispose();
  }

  Future<Future<void> Function()> _hear(VoidCallback changed) async {
    final userId = _gateway.userId;
    if (userId == null) throw StateError('Sin sesión');
    final subscription = await TenantTableChanges.instance.listenForUser(
      client: Supabase.instance.client,
      userId: userId,
      table: 'shop_sign_ins',
      userColumn: 'user_id',
      readRows: false,
      onChange: (_) => changed(),
      onReload: changed,
    );
    return subscription.unsubscribe;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_look());
  }

  Future<void> _look() async {
    if (_asking || !mounted || PhoneSignInPage.isOpen) return;
    _asking = true;
    try {
      final asked = await _gateway.waiting();
      if (!mounted ||
          asked == null ||
          !asked.waits ||
          PhoneSignInPage.isOpen ||
          PhoneSignInPage.leftAlone(asked.id)) {
        return;
      }
      (widget.open ?? NotificationService().openAsTapped)(
          '$shopSignInRoutePrefix${asked.id}');
    } on Object catch (error) {
      debugPrint('No se supo si el computador espera: ${error.runtimeType}');
    } finally {
      _asking = false;
    }
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
