import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/services/notification_service.dart';
import '../../../shared/services/return_navigation.dart';
import '../../../shared/widgets/main_layout.dart';
import '../services/bike_intake_photos.dart';
import '../services/bike_photo_analysis.dart';
import '../services/phone_handoff.dart';
import '../widgets/bike_intake_card.dart';
import 'bike_guided_camera_page.dart';
import 'job_reception_page.dart' show jobReceptionRoute;

/// Con qué se sigue en el celular cuando el computador guarda el ingreso.
enum _Next { sign, review }

/// Lo que se abre en el celular al tocar «Foto de la bici» (lámina 4 de GPT): la
/// cámara de esa bici, su ficha llenándose y sus salidas: la firma de las
/// condiciones con el cliente al frente, el diagnóstico, o dejarlo ahí. No guarda
/// nada: lo que se lee aparece también en el computador, que es donde vive el
/// formulario.
class PhoneIntakePage extends StatefulWidget {
  const PhoneIntakePage(
      {super.key,
      required this.handoffId,
      this.phone,
      this.intake,
      this.camera,
      this.includeWorkspaceShell = true});

  final String handoffId;
  final bool includeWorkspaceShell;

  /// Los reemplaza una prueba.
  final PhoneHandoffSession? phone;
  final BikeIntakeSession? intake;
  final Future<BikeCapture?> Function(BuildContext context)? camera;

  static final _onScreen = <String>[];

  /// Ya está abierta: la notificación y la propia app no la abren dos veces.
  static bool showing(String handoffId) => _onScreen.contains(handoffId);

  @override
  State<PhoneIntakePage> createState() => _PhoneIntakePageState();
}

class _PhoneIntakePageState extends State<PhoneIntakePage> {
  late final _phone = widget.phone ?? PhoneHandoffSession();
  late final _intake = widget.intake ?? BikeIntakeSession();

  /// Lo leído en la foto. El formulario está en el computador; aquí se confirma lo
  /// leído y se corrigen las piezas, con la bici al frente.
  final _facts = <String, String>{};

  /// Lo que se dijo aquí y todavía no llega al computador.
  final _unsent = <String, String>{};

  bool _loading = true, _leaving = false;
  String? _problem;

  /// Lo que se está mostrando. Al salir ya no cambia: «Listo» termina el
  /// traspaso antes de que la pantalla se cierre.
  PhoneHandoff? _shown;

  /// Lo último que no salió. Va sobre los botones: un aviso flotante los tapaba.
  String? _notice;

  /// Lo que se abre apenas el trabajo esté guardado.
  _Next _next = _Next.review;

  /// Lleva un rato esperando que el computador guarde.
  bool _slow = false;
  Timer? _patience;

  @override
  void initState() {
    super.initState();
    PhoneIntakePage._onScreen.add(widget.handoffId);
    _phone.addListener(_moved);
    _intake.addListener(_refresh);
    unawaited(_open());
  }

  @override
  void dispose() {
    PhoneIntakePage._onScreen.remove(widget.handoffId);
    _patience?.cancel();
    _phone.removeListener(_moved);
    _intake.removeListener(_refresh);
    _phone.dispose();
    _intake.dispose();
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    setState(() {
      if (!_leaving) _shown = _phone.current;
    });
  }

  Future<void> _open() async {
    setState(() {
      _loading = true;
      _problem = null;
    });
    try {
      final here = await _phone.open(widget.handoffId);
      if (!mounted) return;
      _loading = false;
      _refresh();
      if (!here) return;
      // Pudo abrirla la app sin que nadie tocara su notificación.
      unawaited(dismissPhoneHandoffNotification(
          bikeId: _phone.current!.bikeId, route: _phone.current!.route));
      if (_phone.current!.isReview) return _goOn();
      // En el navegador la cámara espera el toque de la persona, en la tarjeta.
      final alone = widget.camera != null || BikeGuidedCameraPage.opensAlone;
      if (_intake.photo == null && alone) await _photograph();
    } on Object catch (error) {
      debugPrint('No se abrió lo que mandó el computador: $error');
      if (!mounted) return;
      setState(() {
        _loading = false;
        _problem = 'No se pudo abrir';
      });
    }
  }

  Future<void> _photograph() async {
    final capture = await (widget.camera ?? BikeGuidedCameraPage.open)(context);
    if (capture != null && mounted) _read(capture);
  }

  Future<void> _pick() async {
    final photo = await BikeIntakeSession.pick();
    if (photo != null && mounted) _read(BikeCapture.single(photo));
  }

  void _read(BikeCapture capture) {
    final handoff = _phone.current;
    // Mientras sacaba la foto pudieron traerlo de vuelta al computador.
    if (handoff == null || handoff.state.over) return;
    _facts.clear();
    unawaited(_intake.begin(capture,
        bikeId: handoff.bikeId,
        form: () => _facts,
        fill: (BikePhotoFact fact) {
          _facts[fact.field.code] = fact.value;
          return true;
        },
        onStarted: (set) => _phone.move(PhoneHandoffState.photo, setId: set),
        outlives: true));
  }

  void _confirm(PhotoField field) {
    if (_facts[field.code] case final value?) _write(field, value);
  }

  void _write(PhotoField field, String value) {
    value.isEmpty ? _facts.remove(field.code) : _facts[field.code] = value;
    _intake.say(field, value);
    _unsent[field.code] = value;
    _send().catchError(
        (Object error) => debugPrint('Lo dicho no llegó todavía: $error'));
  }

  /// Lo que no salió va con lo siguiente, y a más tardar al salir.
  Future<void> _send() async {
    if (_unsent.isEmpty) return;
    final said = {..._unsent};
    await _phone.say(said);
    _unsent.removeWhere((code, value) => said[code] == value);
  }

  void _moved() {
    if (!mounted) return;
    _refresh();
    if (_phone.current case final now?
        when now.state == PhoneHandoffState.review && now.jobBikeId != null) {
      _goOn();
    }
  }

  /// Pide seguir con la firma o con el diagnóstico. Si el trabajo ya está
  /// guardado se abre al tiro; si no, lo guarda el computador y contesta.
  Future<void> _ask(_Next next) async {
    _next = next;
    _say(null);
    _patience?.cancel();
    _patience = Timer(const Duration(seconds: 15), () {
      if (mounted) setState(() => _slow = true);
    });
    try {
      await _send();
      await _phone.move(PhoneHandoffState.review);
      _moved();
    } on Object catch (error) {
      debugPrint('No se pidió seguir (${next.name}): $error');
      _say('No se pudo pedir. Revisa la conexión.');
    }
  }

  void _goOn() {
    final bike = _phone.current?.jobBikeId, job = _phone.current?.jobId;
    if (bike == null || _leaving) return;
    _leaving = true;
    unawaited(_finish());
    context.pushReplacement(_next == _Next.sign && job != null
        ? jobReceptionRoute(job)
        : '/taller/pegas/revision/${Uri.encodeComponent(bike)}');
  }

  Future<void> _finish() => _phone
      .move(PhoneHandoffState.done)
      .catchError((Object error) => debugPrint('No se cerró: $error'));

  Future<void> _done() async {
    _say(null);
    try {
      await _send();
    } on Object catch (error) {
      debugPrint('Lo dicho no llegó al computador: $error');
      return _say('No se pudo enviar. Revisa la conexión.');
    }
    if (!mounted) return;
    _leaving = true;
    unawaited(_finish());
    _close();
  }

  void _close() =>
      ReturnNavigation.close(context, fallbackRoute: '/taller/bicicletas');

  void _say(String? text) {
    if (mounted && _notice != text) setState(() => _notice = text);
  }

  @override
  Widget build(BuildContext context) {
    final body = SafeArea(child: _body(context));
    if (!widget.includeWorkspaceShell) return Scaffold(body: body);
    return MainLayout(
      title: 'Ficha de bicicleta',
      onBackPressed: _close,
      compactHeader: const MainLayoutCompactHeader(title: 'Ficha de bicicleta'),
      body: body,
    );
  }

  Widget _body(BuildContext context) {
    final theme = Theme.of(context);
    final handoff = _shown;
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_problem != null || handoff == null || handoff.state.over) {
      // Terminado puede ser que el computador guardó la bici o que aquí ya se
      // apretó «Listo»: el celular no sabe cuál.
      final done = handoff?.state == PhoneHandoffState.done;
      final (icon, text) = _problem != null
          ? (Icons.cloud_off_outlined, _problem!)
          : done
              ? (Icons.check_circle_outline, 'Nada pendiente en el celular')
              : (
                  Icons.desktop_mac_outlined,
                  'Este ingreso sigue en el computador'
                );
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 44, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(height: 14),
            Text(text,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 18),
            FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(160, 52)),
                onPressed: _problem == null ? _close : _open,
                child: Text(_problem == null ? 'Volver' : 'Reintentar')),
          ]),
        ),
      );
    }
    final waiting = handoff.state == PhoneHandoffState.review;
    return Column(children: [
      Expanded(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 20),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (handoff.customerName case final customer?)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
                child: Text(customer,
                    style: theme.textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700)),
              ),
            BikeIntakeCard(
              session: _intake,
              roomy: true,
              form: _facts,
              enabled: !waiting,
              onConfirm: _confirm,
              onWrite: _write,
              onCamera: _photograph,
              onPick: _pick,
              onRetry: () {
                final capture = _intake.capture;
                if (capture != null) _read(capture);
              },
            ),
          ]),
        ),
      ),
      if (_intake.photo != null)
        Material(
          color: theme.colorScheme.surface,
          elevation: 8,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
            child: waiting ? _savingOnComputer(theme) : _exits(theme, handoff),
          ),
        ),
    ]);
  }

  /// Con la foto arriba ya se puede salir: lo que falta de leer se termina solo.
  Widget _exits(ThemeData theme, PhoneHandoff handoff) {
    final sent = _intake.step.index > BikeIntakeStep.sending.index &&
        _intake.problem == null;
    final shape =
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
    Widget goOn(_Next next, String label, IconData icon) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: OutlinedButton.icon(
            key: ValueKey('phone-intake-${next.name}'),
            style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 54),
                shape: shape,
                side: BorderSide(color: theme.colorScheme.primary, width: 1.5)),
            onPressed: sent ? () => _ask(next) : null,
            icon: Icon(icon),
            label: Text(label),
          ),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (_notice case final notice?)
        Semantics(
          liveRegion: true,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(notice,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyLarge?.copyWith(
                    color: theme.colorScheme.error,
                    fontWeight: FontWeight.w600)),
          ),
        ),
      if (handoff.canSign)
        goOn(_Next.sign, 'Condiciones y firma', Icons.draw_rounded),
      if (handoff.canReview)
        goOn(_Next.review, 'Diagnóstico rápido', Icons.build_rounded),
      FilledButton.icon(
        key: const ValueKey('phone-intake-done'),
        style: FilledButton.styleFrom(
            minimumSize: const Size(0, 54), shape: shape),
        onPressed: sent ? _done : null,
        icon: const Icon(Icons.desktop_mac_outlined),
        label: const Text('Listo'),
      ),
    ]);
  }

  Widget _savingOnComputer(ThemeData theme) => Semantics(
        liveRegion: true,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 54),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            if (_slow)
              Icon(Icons.desktop_mac_outlined, color: theme.colorScheme.primary)
            else
              SizedBox.square(
                  dimension: 22,
                  child: CircularProgressIndicator(
                      strokeWidth: 2.6, color: theme.colorScheme.primary)),
            const SizedBox(width: 12),
            Flexible(
              child: Text(
                  _slow
                      ? 'Falta guardar en el computador'
                      : 'Guardando el ingreso',
                  style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: theme.colorScheme.primary)),
            ),
          ]),
        ),
      );
}
