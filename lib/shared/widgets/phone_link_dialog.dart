import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/device_identity.dart';
import '../services/phone_links.dart';
import '../utils/notification_deep_link.dart';
import 'phone_frame.dart';

/// El código para vincular un celular con este computador (dueño, 2026-12-22: «alguna
/// especie de vinculación previa entre la aplicación de desktop y el celular»). Se lee una
/// vez, con la cámara, y el cuadro se cierra solo. Contesta el vínculo, o nulo.
Future<PhoneLink?> showPhoneLinkCode(BuildContext context) async {
  PhoneLink? linked;
  await showDialog<void>(
      context: context,
      builder: (_) => PhoneLinkDialog(onLinked: (link) => linked = link));
  return linked;
}

class PhoneLinkDialog extends StatefulWidget {
  const PhoneLinkDialog({super.key, required this.onLinked});

  /// Se sabe al tiro, también si cierran el cuadro antes de que se cierre solo.
  final ValueChanged<PhoneLink> onLinked;
  @override
  State<PhoneLinkDialog> createState() => _PhoneLinkDialogState();
}

class _PhoneLinkDialogState extends State<PhoneLinkDialog> {
  final _links = SupabasePhoneLinks.shared;
  PhoneLink? _code;
  bool _failed = false, _looking = false;
  Timer? _clock, _renewal, _leaving;
  Future<void> Function()? _silence;

  @override
  void initState() {
    super.initState();
    unawaited(_offer());
    // El aviso en vivo adelanta la noticia; el reloj la asegura si se pierde.
    _clock = Timer.periodic(const Duration(seconds: 3), (_) => _look());
    unawaited(_links.listen(_look).then((silence) {
      mounted ? _silence = silence : unawaited(silence());
    }, onError: (Object error) {
      debugPrint('Sin aviso en vivo de los vínculos: $error');
    }));
  }

  @override
  void dispose() {
    _clock?.cancel();
    _renewal?.cancel();
    _leaving?.cancel();
    if (_silence case final silence?) unawaited(silence());
    super.dispose();
  }

  Future<void> _offer() async {
    if (_failed) setState(() => _failed = false);
    try {
      final code = await _links.offer(
          await DeviceIdentity.key(), await DeviceIdentity.name());
      if (!mounted) return;
      setState(() => _code = code);
      // El código dura diez minutos: el que está a la vista siempre sirve.
      _renewal?.cancel();
      _renewal = Timer(const Duration(minutes: 9), _offer);
    } on Object catch (error) {
      debugPrint('No se pudo mostrar un código: $error');
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _look() async {
    final code = _code;
    if (_looking || code == null || code.linked) return;
    _looking = true;
    try {
      final now = await _links.look(code.id);
      if (!mounted || now == null || !now.linked || _code?.id != now.id) return;
      setState(() => _code = now);
      widget.onLinked(now);
      unawaited(SharedPreferences.getInstance()
          .then((prefs) => prefs.setString(lastPhoneKey, now.id)));
      _renewal?.cancel();
      _leaving = Timer(const Duration(milliseconds: 1500), _leave);
    } on Object catch (error) {
      debugPrint('No se supo del código: $error');
    } finally {
      _looking = false;
    }
  }

  void _leave() {
    final route = mounted ? ModalRoute.of(context) : null;
    if (route?.isCurrent ?? false) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final code = _code;
    if (code != null && code.linked) {
      return PhoneDialog(
        title: 'Vinculado',
        icon: Icons.check_circle_rounded,
        detail: code.phoneName ?? 'Celular',
        picture: PhoneFrame(
            key: const ValueKey('linked'),
            child: LinkedScreen(computer: code.computerName)),
      );
    }
    return PhoneDialog(
      title: 'Vincular celular',
      icon: _failed ? Icons.cloud_off_rounded : Icons.photo_camera_rounded,
      detail: _failed ? 'Sin conexión' : 'Leer con la cámara',
      picture: SizedBox(
        key: const ValueKey('code'),
        width: 300,
        height: 300,
        child: code != null
            ? ScanCode(route: '$phoneLinkRoutePrefix${code.id}')
            : Center(
                child: _failed
                    ? const SizedBox.shrink()
                    : const CircularProgressIndicator()),
      ),
      actions: [
        if (_failed)
          PhoneDialogAction(
              icon: Icons.refresh_rounded,
              label: 'Reintentar',
              onPressed: _offer),
      ],
      onClose: _leave,
    );
  }
}

/// La pantalla del teléfono recién vinculado con [computer].
class LinkedScreen extends StatelessWidget {
  const LinkedScreen({super.key, required this.computer});
  final String computer;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: const BoxDecoration(
            gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFF0B3FC4), Color(0xFF04113C)])),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            const Icon(Icons.laptop_mac_rounded, size: 72, color: Colors.white),
            const SizedBox(height: 10),
            const Icon(Icons.link_rounded, size: 30, color: Color(0xFF66C9F5)),
            const SizedBox(height: 10),
            Text(computer,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: Colors.white)),
          ]),
        ),
      );
}
