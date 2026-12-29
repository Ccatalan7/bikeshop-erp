import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../shared/widgets/phone_frame.dart';
import '../services/phone_handoff.dart';

/// Muestra que algo salió hacia el celular y lo sigue hasta que allá lo abren
/// (lámina 5 de GPT, pedida por el dueño el 2026-12-22: «que me deje más de
/// manifiesto que se envió una notificación»). Verdadero si se pidió seguir aquí.
/// Con [code] parte en el código QR.
Future<bool> showPhoneSent(BuildContext context, PhoneHandoffSession phone,
        {bool code = false}) async =>
    await showDialog<bool>(
        context: context,
        builder: (_) => PhoneSentDialog(phone: phone, code: code)) ??
    false;

enum _Stage { sending, sent, opened, lost, code, failed }

class PhoneSentDialog extends StatefulWidget {
  const PhoneSentDialog({super.key, required this.phone, this.code = false});
  final PhoneHandoffSession phone;
  final bool code;

  @override
  State<PhoneSentDialog> createState() => _PhoneSentDialogState();
}

class _PhoneSentDialogState extends State<PhoneSentDialog>
    with SingleTickerProviderStateMixin {
  /// La notificación cae en la pantalla, el teléfono vibra y suena.
  late final AnimationController _ringing;
  late bool _code = widget.code;
  late PhoneHandoffState? _was = widget.phone.current?.state;
  String? _rung;
  Timer? _leaving;

  /// La hora que muestra el teléfono dibujado.
  final _now = TimeOfDay.now();

  @override
  void initState() {
    super.initState();
    _ringing = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 1800));
    widget.phone.addListener(_moved);
    WidgetsBinding.instance.addPostFrameCallback((_) => _moved());
  }

  @override
  void dispose() {
    widget.phone.removeListener(_moved);
    _leaving?.cancel();
    _ringing.dispose();
    super.dispose();
  }

  void _moved() {
    if (!mounted) return;
    final phone = widget.phone, now = phone.current;
    if (phone.sending) {
      _code = false;
    } else if (now == null && phone.problem == null) {
      return _leave();
    } else if (now?.state == PhoneHandoffState.open) {
      if (_was == PhoneHandoffState.sent) {
        _code = false;
        _leaving ??= Timer(const Duration(milliseconds: 1500), _leave);
      }
    } else if (now != null && now.state != PhoneHandoffState.sent) {
      return _leave();
    } else if (now != null && now.id != _rung && phone.ring == PhoneRing.sent) {
      _rung = now.id;
      MediaQuery.disableAnimationsOf(context)
          ? _ringing.value = 1
          : _ringing.forward(from: 0);
    }
    _was = now?.state;
    setState(() {});
  }

  /// Sólo se cierra a sí mismo, y una sola vez.
  void _leave([bool here = false]) {
    if (!mounted) return;
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive) return;
    route.isCurrent
        ? Navigator.of(context).pop(here)
        : Navigator.of(context).removeRoute(route);
  }

  _Stage get _stage {
    final phone = widget.phone;
    if (_code) return _Stage.code;
    if (phone.sending) return _Stage.sending;
    if (phone.current == null) return _Stage.failed;
    if (phone.current!.state == PhoneHandoffState.open) return _Stage.opened;
    return switch (phone.ring) {
      PhoneRing.sending => _Stage.sending,
      PhoneRing.sent => _Stage.sent,
      PhoneRing.lost => _Stage.lost,
      PhoneRing.silent => _Stage.code,
    };
  }

  @override
  Widget build(BuildContext context) {
    final phone = widget.phone, now = phone.current, stage = _stage;
    final device = phone.target?.label ?? 'Celular';
    // A ese celular no le llega ninguna notificación: el código es el camino.
    final silent = phone.target?.rings == false;
    final scan = stage == _Stage.code || stage == _Stage.lost;
    final (title, icon, detail) = switch (stage) {
      _Stage.sending when silent => (
          'Código QR',
          Icons.smartphone_rounded,
          device
        ),
      _Stage.sending => ('Enviando notificación', null, device),
      _Stage.sent => ('Notificación enviada', Icons.smartphone_rounded, device),
      _Stage.opened => (
          'Abierto en el celular',
          Icons.check_circle_rounded,
          device
        ),
      _Stage.lost => (
          'La notificación no llegó',
          Icons.qr_code_2_rounded,
          'Código QR'
        ),
      _Stage.code => ('Código QR', Icons.smartphone_rounded, device),
      _Stage.failed => ('No se pudo enviar', Icons.cloud_off_rounded, device),
    };
    final Widget picture = switch (stage) {
      _Stage.opened when now!.isReview => const PhoneFrame(
          key: ValueKey('opened'),
          bar: PhoneFrame.body,
          child: _ReviewScreen()),
      _Stage.opened =>
        const PhoneFrame(key: ValueKey('opened'), child: _CameraScreen()),
      _Stage.sending when silent => const SizedBox.square(
          dimension: 300, child: Center(child: CircularProgressIndicator())),
      _ when scan =>
        _Scan(key: const ValueKey('scan'), handoff: now!, title: now.title),
      _ => _Ringing(
          key: const ValueKey('ringing'),
          ringing: _ringing,
          title: stage == _Stage.sent ? now?.title : null,
          time: MaterialLocalizations.of(context)
              .formatTimeOfDay(_now, alwaysUse24HourFormat: true)),
    };
    final again = PhoneDialogAction(
        key: const ValueKey('phone-sent-again'),
        icon: Icons.refresh_rounded,
        label: 'Enviar de nuevo',
        onPressed: phone.sending ? null : () => unawaited(phone.again()));
    final other = scan || stage == _Stage.failed
        ? PhoneDialogAction(
            key: const ValueKey('phone-sent-here'),
            icon: Icons.reply_rounded,
            label: 'Seguir aquí',
            onPressed: () => _leave(true))
        : PhoneDialogAction(
            key: const ValueKey('phone-sent-code'),
            icon: Icons.qr_code_2_rounded,
            label: 'Código QR',
            onPressed: now == null || phone.sending
                ? null
                : () => setState(() => _code = true));
    return PhoneDialog(
      title: title,
      icon: icon,
      detail: detail,
      picture: picture,
      actions: stage == _Stage.opened
          ? const []
          : [if (!silent || stage == _Stage.failed) again, other],
      onClose: stage == _Stage.opened ? null : _leave,
    );
  }
}

// ── Los dibujos ──────────────────────────────────────────────────────────────
// Un teléfono se ve igual en claro y en oscuro: estos colores son suyos, no del
// tema. Lo que queda afuera del teléfono (ondas, esquinas) sí usa el del tema.

const _ink = Color(0xFF04143B);
const _link = Color(0xFF007CA8);
const _badge = Color(0xFF00A3CF);

/// El teléfono bloqueado; con [title], la notificación recién llegada.
class _Ringing extends StatelessWidget {
  const _Ringing(
      {super.key,
      required this.ringing,
      required this.title,
      required this.time});
  final Animation<double> ringing;
  final String? title;
  final String time;

  @override
  Widget build(BuildContext context) {
    const white = Colors.white;
    final scheme = Theme.of(context).colorScheme;
    return AnimatedBuilder(
      animation: ringing,
      builder: (context, _) {
        final at = ringing.value;
        final fall = Curves.easeOutBack.transform((at / .22).clamp(0, 1));
        final shake = ((at - .14) / .42).clamp(0.0, 1.0);
        return CustomPaint(
          painter: title == null ? null : _Waves(at, scheme.primary),
          child: SizedBox(
            width: 420,
            height: 406,
            child: Center(
              child: Transform.rotate(
                angle: math.sin(shake * math.pi * 12) * (1 - shake) * .028,
                child: PhoneFrame(
                  child: CustomPaint(
                    painter: const _Wallpaper(),
                    child: Stack(children: [
                      Positioned(
                        top: 11,
                        left: 20,
                        right: 16,
                        child: Row(children: [
                          Expanded(
                            child: Text(time,
                                style: const TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: white)),
                          ),
                          const Icon(Icons.signal_cellular_alt_rounded,
                              size: 12, color: white),
                          const SizedBox(width: 2),
                          const RotatedBox(
                              quarterTurns: 1,
                              child: Icon(Icons.battery_full_rounded,
                                  size: 13, color: white)),
                        ]),
                      ),
                      const Positioned(
                        top: 40,
                        left: 0,
                        right: 0,
                        child: Icon(Icons.lock_rounded, size: 20, color: white),
                      ),
                      Positioned(
                        top: 66,
                        left: 0,
                        right: 0,
                        child: Text(time,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                                fontSize: 56,
                                height: 1.15,
                                letterSpacing: -2,
                                fontWeight: FontWeight.w400,
                                color: white)),
                      ),
                      if (title case final title?)
                        Positioned(
                          top: 153 - 44 * (1 - fall),
                          left: 8,
                          right: 8,
                          child: Opacity(
                            opacity: (at / .12).clamp(0, 1),
                            child: _Notification(title: title),
                          ),
                        ),
                      const Positioned(
                        bottom: 36,
                        left: 20,
                        right: 20,
                        child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Icon(Icons.flashlight_on_outlined,
                                  size: 20, color: white),
                              Icon(Icons.photo_camera_outlined,
                                  size: 20, color: white),
                            ]),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Las mismas palabras con que suena de verdad (`phone_handoff_push.ts`).
class _Notification extends StatelessWidget {
  const _Notification({required this.title});
  final String title;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 12),
        decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(15),
            boxShadow: const [
              BoxShadow(
                  color: Color(0x40000000),
                  blurRadius: 12,
                  offset: Offset(0, 4))
            ]),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Row(children: [
            _BikeBadge(28),
            SizedBox(width: 7),
            Expanded(
              child: Text.rich(
                  TextSpan(
                      text: 'Viñabike',
                      style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: _ink),
                      children: [
                        TextSpan(
                            text: ' · ahora',
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w400,
                                color: Color(0xFF4A5874)))
                      ]),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis),
            ),
          ]),
          const SizedBox(height: 5),
          Text(title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: 13, fontWeight: FontWeight.w800, color: _ink)),
          const SizedBox(height: 7),
          const Row(children: [
            Expanded(
              child: Text('Seguir en el celular',
                  maxLines: 1,
                  style: TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w700, color: _link)),
            ),
            Icon(Icons.arrow_forward_rounded, size: 16, color: _link),
          ]),
        ]),
      );
}

class _BikeBadge extends StatelessWidget {
  const _BikeBadge(this.size);
  final double size;
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: const BoxDecoration(color: _badge, shape: BoxShape.circle),
        child: Icon(Icons.pedal_bike_rounded,
            size: size * .68, color: Colors.white),
      );
}

/// La cámara guiada, con la bici adentro del marco.
class _CameraScreen extends StatelessWidget {
  const _CameraScreen();

  @override
  Widget build(BuildContext context) {
    const white = Colors.white;
    return Column(children: [
      const SizedBox(
        height: 54,
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, 14, 18, 0),
          child:
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Icon(Icons.bolt_rounded, size: 22, color: white),
            Icon(Icons.more_horiz_rounded, size: 22, color: white),
          ]),
        ),
      ),
      Expanded(
        child: DecoratedBox(
          decoration: const BoxDecoration(
              gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: [.68, .68],
                  colors: [Color(0xFFD5EAF5), Color(0xFFA7C7D8)])),
          child: Center(
            child: CustomPaint(
              painter:
                  const FrameCorners(white, length: 22, radius: 6, stroke: 3),
              child: SizedBox(
                width: 192,
                height: 150,
                child: Center(
                  child: Image.asset('assets/images/bike_profile_hardtail.webp',
                      width: 172, color: _link),
                ),
              ),
            ),
          ),
        ),
      ),
      SizedBox(
        height: 92,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
          child:
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            const Icon(Icons.image_outlined, size: 28, color: white),
            Container(
                width: 52,
                height: 52,
                padding: const EdgeInsets.all(3.5),
                decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: white, width: 2.5)),
                child: const DecoratedBox(
                    decoration:
                        BoxDecoration(color: white, shape: BoxShape.circle))),
            const Icon(Icons.cameraswitch_outlined, size: 26, color: white),
          ]),
        ),
      ),
    ]);
  }
}

/// El diagnóstico rápido abierto: la bici y sus sistemas.
class _ReviewScreen extends StatelessWidget {
  const _ReviewScreen();

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: PhoneFrame.body,
        child: Column(children: [
          const SizedBox(
            height: 62,
            child: Align(
              alignment: Alignment(0, .55),
              child: Text('Diagnóstico rápido',
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: Colors.white)),
            ),
          ),
          Expanded(
            child: ColoredBox(
              color: const Color(0xFFF4F8FB),
              child: Column(children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                  child: Image.asset('assets/images/bike_profile_hardtail.webp',
                      height: 88, color: _link),
                ),
                for (final width in const [96.0, 74.0, 110.0, 84.0])
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 8, 18, 8),
                    child: Row(children: [
                      Container(
                          width: width,
                          height: 9,
                          decoration: BoxDecoration(
                              color: const Color(0xFFC4D3DF),
                              borderRadius: BorderRadius.circular(5))),
                      const Spacer(),
                      const Icon(Icons.check_circle_rounded,
                          size: 22, color: _link),
                    ]),
                  ),
              ]),
            ),
          ),
        ]),
      );
}

/// El código que abre lo mismo en cualquier celular con la app.
class _Scan extends StatelessWidget {
  const _Scan({super.key, required this.handoff, required this.title});
  final PhoneHandoff handoff;
  final String title;

  @override
  Widget build(BuildContext context) =>
      Column(mainAxisSize: MainAxisSize.min, children: [
        ScanCode(route: handoff.route),
        const SizedBox(height: 24),
        SizedBox(
          width: 400,
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            const _BikeBadge(32),
            const SizedBox(width: 12),
            Flexible(
              child: Text(title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: Theme.of(context).colorScheme.onSurface)),
            ),
          ]),
        ),
      ]);
}

/// Tres ondas a cada lado, a la altura de la notificación. Parten dos veces y
/// se quedan.
class _Waves extends CustomPainter {
  const _Waves(this.at, this.color);
  final double at;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final front = at >= 1 ? 3.0 : (at * 2 % 1) * 3.8;
    final middle = Offset(size.width / 2, 202);
    for (var wave = 0; wave < 3; wave++) {
      final lit = (front - wave).clamp(0.0, 1.0);
      if (lit == 0) continue;
      final brush = Paint()
        ..color = color.withValues(alpha: lit * (1 - wave * .3))
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..strokeCap = StrokeCap.round;
      // Arcos cada vez más grandes, desde el borde del teléfono hacia afuera.
      final reach = 17.0 + wave * 14;
      for (final side in const [-1, 1]) {
        final center = middle.translate(side * (118.0 + wave * 6), 0);
        canvas.drawArc(
            Rect.fromCenter(
                center: center, width: reach * 1.9, height: reach * 2.4),
            side < 0 ? math.pi - .95 : -.95,
            1.9,
            false,
            brush);
      }
    }
  }

  @override
  bool shouldRepaint(_Waves old) => old.at != at || old.color != color;
}

/// Las cintas azules de la pantalla bloqueada.
class _Wallpaper extends CustomPainter {
  const _Wallpaper();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    canvas.drawRect(
        Offset.zero & size,
        Paint()
          ..shader = const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFF0A1F63), Color(0xFF04113C)])
              .createShader(Offset.zero & size));
    void ribbon(Color color, List<double> p) => canvas.drawPath(
        Path()
          ..moveTo(p[0] * w, p[1] * h)
          ..cubicTo(p[2] * w, p[3] * h, p[4] * w, p[5] * h, p[6] * w, p[7] * h)
          ..lineTo(p[8] * w, p[9] * h)
          ..cubicTo(
              p[10] * w, p[11] * h, p[12] * w, p[13] * h, p[14] * w, p[15] * h)
          ..close(),
        Paint()..color = color);
    ribbon(const Color(0xFF0C3BB8),
        const [0, .16, .2, .36, .62, .38, 1, .5, 1, .6, .6, .5, .2, .5, 0, .3]);
    ribbon(const Color(0xFF1A5CF5), const [
      0,
      .29,
      .22,
      .45,
      .62,
      .44,
      1,
      .57,
      1,
      .63,
      .6,
      .54,
      .2,
      .56,
      0,
      .43
    ]);
    ribbon(const Color(0xFF0B34A6), const [
      1,
      .58,
      .7,
      .7,
      .25,
      .66,
      0,
      .9,
      0,
      1,
      .3,
      .8,
      .75,
      .84,
      1,
      .68
    ]);
    ribbon(const Color(0xFF1A5CF5), const [
      1,
      .57,
      .72,
      .66,
      .25,
      .62,
      0,
      .77,
      0,
      .84,
      .25,
      .7,
      .72,
      .72,
      1,
      .62
    ]);
  }

  @override
  bool shouldRepaint(_Wallpaper old) => false;
}
