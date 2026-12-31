import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../../shared/models/record_change.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/shop_time.dart';
import '../../../shared/widgets/change_mark.dart';
import '../../../shared/widgets/change_mark_copy.dart';
import '../models/job_next_step.dart';

/// Al avanzar una fila puede desaparecer del filtro o cambiar de posición.
/// El segundo clic sigue siendo parte del primero aunque caiga en otra bici.
class JobStepPressGuard {
  Timer? _window;

  bool accept() {
    if (_window?.isActive ?? false) return false;
    _window = Timer(const Duration(milliseconds: 450), () {});
    return true;
  }

  void dispose() => _window?.cancel();
}

String _sentence(String name) =>
    toBeginningOfSentenceCase(name.trim().toLowerCase());

String jobStatusAge(DateTime at, DateTime now) {
  final age = now.difference(at);
  if (age.inMinutes < 1) return 'Ahora';
  if (age.inHours < 1) return '${age.inMinutes} min';
  if (age.inDays < 1) return '${age.inHours} h';
  if (age.inDays < 7) return '${age.inDays} d';
  final local = shopTime(at);
  const months = [
    'ene',
    'feb',
    'mar',
    'abr',
    'may',
    'jun',
    'jul',
    'ago',
    'sept',
    'oct',
    'nov',
    'dic'
  ];
  return '${local.day} ${months[local.month - 1]}';
}

/// Sólo presenta el primer paso del plan. Para una acción sin cambio de
/// estado, o que escribe al cliente, el rótulo identifica la acción.
class JobTableNext {
  const JobTableNext._(
      this.label, this.semantics, this.note, this.icon, this.targetStatusId);

  final String label;
  final String semantics;
  final String? note;

  /// Lo único que se ve de la etapa siguiente hasta pasar el mouse.
  final IconData icon;

  /// Con él la tabla pone el color del estado al que lleva.
  final String? targetStatusId;

  static const _stateIcons = <String, IconData>{
    'PENDIENTE': Icons.schedule_rounded,
    'DIAGNOSTICO': Icons.search_rounded,
    'PRESUPUESTO': Icons.request_quote_outlined,
    'APROBACION': Icons.thumb_up_alt_outlined,
    'CONTACTAR': Icons.chat_bubble_outline_rounded,
    'COMENZAR': Icons.play_arrow_rounded,
    'CURSO': Icons.build_outlined,
    'PAUSA': Icons.pause_rounded,
    'REPUESTO': Icons.inventory_2_outlined,
    'GARANTIA': Icons.verified_user_outlined,
    'FINALIZADO': Icons.task_alt_rounded,
    'TERMINADO': Icons.task_alt_rounded,
    'ENTREGADO': Icons.directions_bike_rounded,
  };

  static IconData _iconFor(JobStepCode step, String? state) {
    const accents = {'Á': 'A', 'É': 'E', 'Í': 'I', 'Ó': 'O', 'Ú': 'U'};
    final code = (state ?? '')
        .toUpperCase()
        .replaceAllMapped(RegExp('[ÁÉÍÓÚ]'), (m) => accents[m[0]]!);
    for (final entry in _stateIcons.entries) {
      if (code.contains(entry.key)) return entry.value;
    }
    return switch (step) {
      JobStepCode.diagnose => Icons.search_rounded,
      JobStepCode.prepareQuote ||
      JobStepCode.adjustQuote =>
        Icons.request_quote_outlined,
      JobStepCode.sendQuote ||
      JobStepCode.resendQuote ||
      JobStepCode.askChange ||
      JobStepCode.notifyChange =>
        Icons.send_outlined,
      JobStepCode.approve ||
      JobStepCode.approveChange ||
      JobStepCode.undoApproval =>
        Icons.thumb_up_alt_outlined,
      JobStepCode.toWorkshop ||
      JobStepCode.resume ||
      JobStepCode.continueWithout =>
        Icons.play_arrow_rounded,
      JobStepCode.start || JobStepCode.backToWorkshop => Icons.build_outlined,
      JobStepCode.missingPart ||
      JobStepCode.partArrived =>
        Icons.inventory_2_outlined,
      JobStepCode.pause => Icons.pause_rounded,
      JobStepCode.finish => Icons.task_alt_rounded,
      JobStepCode.contacted => Icons.chat_bubble_outline_rounded,
      JobStepCode.release ||
      JobStepCode.pickedUp ||
      JobStepCode.deliver =>
        Icons.directions_bike_rounded,
      JobStepCode.collect => Icons.payments_outlined,
      JobStepCode.document => Icons.description_outlined,
      JobStepCode.receive => Icons.move_to_inbox_outlined,
      JobStepCode.evaluate => Icons.verified_user_outlined,
      JobStepCode.toSale => Icons.point_of_sale_outlined,
      JobStepCode.closeQuote || JobStepCode.decline => Icons.close_rounded,
    };
  }

  static JobTableNext? fromPlan(JobNextPlan? plan) {
    final step = plan?.primary;
    if (plan == null || step == null) return null;
    if (step.step.effect == JobStepEffect.moves && !step.movesStatus) {
      return null;
    }
    final collecting = step.step == JobStepCode.collect;
    final delivering = step.step == JobStepCode.deliver;
    final due = (collecting || delivering) &&
        plan.balance >= 1 &&
        !plan.facts.coveredWarranty;
    // El ejecutor pregunta por el cobro al entregar sólo si la base ofrece
    // ambos. Una bici ya retirada con saldo tiene únicamente «Cobrar».
    final delivery = collecting ? plan.deliveryChoice?.deliver : null;
    final target = (delivery ?? step).targetName?.trim();
    final action = plan.spelledOut(step.step);
    final moves = action == null &&
        (delivery ?? step).movesStatus &&
        target != null &&
        target.isNotEmpty;
    final label = action ?? (moves ? _sentence(target) : step.step.label);
    final approval = step.step == JobStepCode.approve ||
        step.step == JobStepCode.approveChange ||
        (plan.needsApproval &&
            const {
              JobStepCode.toWorkshop,
              JobStepCode.start,
              JobStepCode.finish,
              JobStepCode.collect,
            }.contains(step.step));
    final note = plan.hasMovePlan
        ? switch (step.step) {
            JobStepCode.askChange ||
            JobStepCode.resendQuote when plan.changeDelta != null =>
              jobDeltaLabel(plan.changeDelta),
            JobStepCode.resendQuote
                when plan.facts.quotationStatus == 'expired' =>
              'Vencido',
            JobStepCode.release || JobStepCode.closeQuote => 'No aceptó',
            JobStepCode.sendQuote => jobStepMoney(plan.total),
            JobStepCode.receive ||
            JobStepCode.evaluate ||
            JobStepCode.diagnose ||
            JobStepCode.prepareQuote =>
              null,
            JobStepCode.collect
                when plan.invoiceId == null && !plan.needsApproval =>
              'Sin factura',
            JobStepCode.toWorkshop when plan.facts.coveredWarranty =>
              'Garantía',
            _ => plan.missing.firstOrNull?.label,
          }
        : approval
            ? 'Falta aprobación'
            : due
                ? '${jobStepMoney(plan.balance)} por cobrar'
                : null;
    final destination = delivery ?? step;
    return JobTableNext._(
      label,
      moves ? 'Pasar a $label' : label,
      note,
      // Una acción se reconoce por lo que hace; un cambio, por el estado.
      _iconFor(
          step.step, moves ? '${destination.targetCode ?? ''} $target' : null),
      destination.targetStatusId,
    );
  }
}

/// En la tabla el menú de la izquierda y la acción de la derecha tienen
/// focos, anclas y zonas de clic independientes. La flecha pertenece a Sigue.
class JobStatusStepCell extends StatefulWidget {
  const JobStatusStepCell({
    super.key,
    required this.label,
    required this.accent,
    required this.guard,
    this.onStatus,
    this.onNext,
    this.next,
    this.nextAccent,
    this.timestamp,
    this.metaText,
    this.metaColor,
    this.mobile = false,
    this.busy = false,
    this.statusKey,
    this.statusAction = 'abrir menú',
    this.recordId,
  });

  static const double statusWidth = 214;
  static const double nextWidth = 48;

  /// El mismo lugar del ícono, con espacio para el dedo.
  static const double touchNextWidth = 56;
  static const double width = statusWidth + nextWidth;
  final String label;
  final Color accent;
  final JobStepPressGuard guard;
  final ValueChanged<BuildContext>? onStatus;
  final ValueChanged<BuildContext>? onNext;
  final JobTableNext? next;

  /// El color del estado al que lleva el paso.
  final Color? nextAccent;
  final DateTime? timestamp;
  final String? metaText;
  final Color? metaColor;
  final bool mobile;
  final bool busy;
  final Key? statusKey;
  final String statusAction;

  /// El trabajo, para saber si el estado lo puso Claude (`ChangeMarksScope`).
  final String? recordId;

  @override
  State<JobStatusStepCell> createState() => _JobStatusStepCellState();
}

class _JobStatusStepCellState extends State<JobStatusStepCell>
    with SingleTickerProviderStateMixin {
  // El primer tramo no mueve nada: cruzar la columna con el mouse no abre
  // una fila tras otra.
  static const _lead = .1;
  static const _glide = Curves.easeInOutCubicEmphasized;
  late final AnimationController _peek = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 620),
    reverseDuration: const Duration(milliseconds: 540),
  )..addStatusListener((status) {
      if (status.isDismissed && mounted) setState(() => _shown = null);
    });
  late final CurvedAnimation _slide = CurvedAnimation(
    parent: _peek,
    curve: const Interval(_lead, 1, curve: _glide),
    reverseCurve: const Interval(_lead, 1, curve: FlippedCurve(_glide)),
  );

  bool _hot = false;
  bool _focus = false;

  /// Recién apretada queda apagada hasta que el mouse sale.
  bool _cool = false;

  /// El chip siguiente sigue a la vista mientras el paso corre o pregunta.
  bool _held = false;

  /// Tras avanzar, el plan nuevo llega un instante después que el estado.
  Timer? _awaiting;

  /// En el teléfono no hay mouse: el primer toque hace de él y deja el chip
  /// siguiente a la vista. El segundo avanza. Tocar fuera, o dejarlo, lo cierra.
  bool _opened = false;
  Timer? _openFor;

  /// Dos toques seguidos por accidente no avanzan: antes hay que alcanzar a ver
  /// a qué pasa.
  Timer? _reading;

  /// Lo que muestra el chip siguiente mientras está afuera: no cambia de
  /// texto a medio camino aunque la fila ya haya avanzado.
  ({JobTableNext next, Color? accent})? _shown;

  ({JobTableNext next, Color? accent})? get _live => widget.next == null
      ? null
      : (next: widget.next!, accent: widget.nextAccent);

  @override
  void didUpdateWidget(JobStatusStepCell old) {
    super.didUpdateWidget(old);
    if (_held && old.busy && !widget.busy) {
      _held = false;
      if (widget.next == null) {
        _awaiting?.cancel();
        _awaiting = Timer(const Duration(milliseconds: 1600), () {
          if (mounted) setState(() {});
        });
      }
    }
    if (widget.next != null) _awaiting?.cancel();
    if (widget.next == null || widget.mobile != old.mobile) _opened = false;
    if (!_cool && _shown != null) _shown = _live ?? _shown;
    _sync();
  }

  @override
  void dispose() {
    _awaiting?.cancel();
    _openFor?.cancel();
    _reading?.cancel();
    _slide.dispose();
    _peek.dispose();
    super.dispose();
  }

  void _sync() {
    final asked = _opened || _hot;
    final open =
        _held || (asked && !_cool && !widget.busy && widget.next != null);
    if (open) _shown ??= _live;
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _peek.value = open ? 1 : 0;
    } else if (open) {
      _peek.forward();
    } else {
      _peek.reverse();
    }
  }

  void _pointed(bool hot, bool focus) {
    setState(() {
      _hot = hot;
      _focus = focus;
    });
    _sync();
  }

  void _press(BuildContext anchor) {
    // Una ventana angosta con mouse ya lo mostró al pasar por encima.
    if (!widget.mobile || _hot) return _advance(anchor);
    if (widget.busy || (_reading?.isActive ?? false)) return;
    if (_opened) return _advance(anchor);
    HapticFeedback.selectionClick();
    _reading = Timer(const Duration(milliseconds: 320), () {});
    _openFor?.cancel();
    _openFor = Timer(const Duration(seconds: 6), _close);
    setState(() {
      _opened = true;
      _cool = false;
    });
    _sync();
  }

  void _close() {
    if (!mounted || !_opened) return;
    _openFor?.cancel();
    setState(() => _opened = false);
    _sync();
  }

  void _advance(BuildContext anchor) {
    if (widget.busy || !widget.guard.accept()) return;
    _openFor?.cancel();
    setState(() {
      _shown = _live;
      _opened = false;
      _cool = true;
      _held = true;
    });
    _sync();
    widget.onNext?.call(anchor);
    // Si el paso no quedó corriendo, no hay nada que esperar.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_held || widget.busy) return;
      setState(() => _held = false);
      _sync();
    });
  }

  void _rearm() {
    if (_cool) setState(() => _cool = false);
    _sync();
  }

  @override
  Widget build(BuildContext context) {
    final next = widget.next;
    final name = _sentence(widget.label);
    final detail = [
      if (widget.timestamp case final at?) jobStatusAge(at, DateTime.now()),
      if (widget.metaText case final text? when text.isNotEmpty) text,
    ].join(' · ');
    final alone = ChangeMarksScope.alone(context, widget.recordId, 'status');
    // Mientras llega el plan nuevo la pieza conserva su ancho.
    final waiting = next == null && (_awaiting?.isActive ?? false);
    final hasRight = next != null || waiting || _held;
    return LayoutBuilder(builder: (context, constraints) {
      final available = constraints.hasBoundedWidth
          ? constraints.maxWidth
          : JobStatusStepCell.width;
      final width = widget.mobile
          ? available
          : math.min(available, JobStatusStepCell.width);
      final left = !widget.mobile
          ? math.min(width, JobStatusStepCell.statusWidth)
          : hasRight
              ? width - JobStatusStepCell.touchNextWidth
              : width;
      // Una tableta ancha también usa la tabla.
      final height = widget.mobile ? 54.0 : kMinInteractiveDimension;
      final piece = Align(
        alignment: Alignment.centerLeft,
        heightFactor: 1,
        child: SizedBox(
          width: width,
          height: height,
          child: Stack(clipBehavior: Clip.none, children: [
            Positioned(
              left: 0,
              width: left,
              top: 0,
              bottom: 0,
              child: _CellButton(
                key: widget.statusKey,
                label: widget.onStatus == null
                    ? name
                    : 'Estado: $name, ${widget.statusAction}',
                hint: [
                  if (alone != null) changeSpoken(alone, now: shopNow()),
                  if (detail.isNotEmpty) detail,
                ].join(' · '),
                onTap: widget.busy ? null : widget.onStatus,
                builder: (context, hot, focus) => _status(
                    context, name, detail, alone?.actor, hot, focus, hasRight),
              ),
            ),
            if (hasRight)
              Positioned.fill(
                child: IgnorePointer(
                  child: ExcludeSemantics(
                    child: AnimatedBuilder(
                      animation: _peek,
                      builder: (context, _) =>
                          _peekLayer(context, width, left, height),
                    ),
                  ),
                ),
              ),
            if (next != null)
              Positioned(
                // Abierto en el teléfono, el chip siguiente entero avanza.
                left: _opened ? 0 : left - _arrowRadius,
                right: 0,
                top: 0,
                bottom: 0,
                child: ClipPath(
                  // Delimitar el clic sin cortar el anillo del foco.
                  clipBehavior: Clip.none,
                  clipper: _opened ? null : const _NextHitArea(),
                  child: _CellButton(
                    label: next.semantics,
                    hint: next.note,
                    onTap: widget.busy || widget.onNext == null ? null : _press,
                    // Con lector de pantalla ya se oyó a qué pasa.
                    onActivate: _advance,
                    onLeave: _rearm,
                    onPointed: _pointed,
                    builder: (context, hot, focus) => const SizedBox.expand(),
                  ),
                ),
              ),
          ]),
        ),
      );
      if (!widget.mobile) return piece;
      return TapRegion(
        enabled: _opened,
        onTapOutside: (_) => _close(),
        child: piece,
      );
    });
  }

  /// En reposo, la flecha y un ícono en gris. Con el mouse encima el chip de
  /// la etapa siguiente se desliza desde ese ícono hasta tapar el actual; la
  /// flecha viaja con su borde y queda donde iba el punto del estado.
  Widget _peekLayer(
      BuildContext context, double width, double left, double height) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final dark = theme.brightness == Brightness.dark;
    final slide = _slide.value.clamp(0.0, 1.0);
    // El color responde al tiro; el movimiento espera un instante.
    final lit = Curves.easeOut.transform((_peek.value / .38).clamp(0.0, 1.0));
    final shown = _shown;
    final accent = shown?.accent ?? widget.nextAccent ?? scheme.primary;
    final edge = left * (1 - slide);
    final face = Color.lerp(
        scheme.surface, accent, dark ? .30 : .16)!; // más viva que en reposo
    final strong = Color.lerp(accent, scheme.onSurface, dark ? .18 : .34)!;
    final onAccent =
        ThemeData.estimateBrightnessForColor(accent) == Brightness.dark
            ? Colors.white
            : const Color(0xFF0B1B26);
    double appears(double from) => Curves.easeOutCubic
        .transform(((_peek.value - from) / .42).clamp(0.0, 1.0));
    final nameIn = appears(.30), noteIn = appears(.38);
    const arrowRest = 23.0;
    const textLeft = arrowRest + _arrowRadius + 9;
    final textWidth = math.max(0.0, left - textLeft);
    // El texto nunca entra al lugar del ícono, tampoco mientras se devuelve.
    final room = math.max(0.0, textWidth - edge);
    final icon = widget.next?.icon;
    return Stack(clipBehavior: Clip.none, children: [
      Positioned(
        // En reposo comparte la línea de la unión con el chip actual.
        left: edge - (1 - slide),
        right: 0,
        top: 0,
        bottom: 0,
        child: DecoratedBox(
          key: const ValueKey('job-next-face'),
          decoration: BoxDecoration(
            color: Color.lerp(scheme.surfaceContainerLow, face, lit),
            borderRadius: BorderRadius.horizontal(
                left: Radius.circular(10 * slide),
                right: const Radius.circular(10)),
            border: Border.all(
                color: Color.lerp(scheme.outlineVariant,
                    Color.lerp(scheme.outlineVariant, accent, .62), lit)!),
            boxShadow: [
              if (_focus) ...[
                BoxShadow(color: roles.focusRing, spreadRadius: 3),
                BoxShadow(color: scheme.surface, spreadRadius: 1),
              ],
              if (slide > 0 && slide < 1)
                BoxShadow(
                  color: Colors.black.withValues(
                      alpha: (dark ? .45 : .16) * math.sin(math.pi * slide)),
                  blurRadius: 14,
                  offset: const Offset(-3, 2),
                ),
            ],
          ),
          child: shown == null || room == 0
              ? null
              : Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(left: textLeft - 1),
                    child: ClipRect(
                      child: SizedBox(
                        width: room,
                        child: OverflowBox(
                          alignment: Alignment.centerLeft,
                          minWidth: textWidth,
                          maxWidth: textWidth,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _arrives(nameIn,
                                  _line(shown.next.label, scheme.onSurface)),
                              if (shown.next.note case final note?) ...[
                                const SizedBox(height: 2),
                                _arrives(
                                    noteIn,
                                    _line(note, scheme.onSurfaceVariant,
                                        small: true)),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
        ),
      ),
      Positioned(
        left: edge + arrowRest * slide - _arrowRadius,
        top: height / 2 - _arrowRadius,
        child: DecoratedBox(
          key: const ValueKey('job-next-arrow'),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Color.lerp(scheme.outlineVariant, accent, lit),
            border: Border.all(
                color: Color.lerp(scheme.surface, face, slide)!,
                width: 3,
                strokeAlign: BorderSide.strokeAlignOutside),
          ),
          child: SizedBox.square(
            dimension: _arrowRadius * 2,
            child: Center(
              child: widget.busy
                  ? SizedBox.square(
                      dimension: 12,
                      child: CircularProgressIndicator(
                          strokeWidth: 1.5,
                          color: Color.lerp(
                              scheme.onSurfaceVariant, onAccent, lit)))
                  : Icon(Icons.arrow_forward_rounded,
                      size: 14,
                      color:
                          Color.lerp(scheme.onSurfaceVariant, onAccent, lit)),
            ),
          ),
        ),
      ),
      Positioned(
        left: left + _arrowRadius,
        right: 0,
        top: 0,
        bottom: 0,
        child: Center(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 240),
            transitionBuilder: (child, animation) => FadeTransition(
              opacity:
                  animation.drive(CurveTween(curve: const Interval(0, .7))),
              child: ScaleTransition(
                scale: animation.drive(Tween(begin: .7, end: 1.0)
                    .chain(CurveTween(curve: Curves.easeOutBack))),
                child: child,
              ),
            ),
            child: icon == null
                ? const SizedBox.square(
                    key: ValueKey('sin-ícono'), dimension: 20)
                : Transform.scale(
                    key: ValueKey(icon.codePoint),
                    scale: 1 + .08 * lit,
                    child: Icon(icon,
                        size: 20,
                        color: Color.lerp(roles.neutral.accent, strong, lit)),
                  ),
          ),
        ),
      ),
    ]);
  }

  Widget _arrives(double progress, Widget child) => Opacity(
        opacity: progress,
        child: Transform.translate(
            offset: Offset(12 * (1 - progress), 0), child: child),
      );

  Widget _status(BuildContext context, String name, String detail,
      ChangeActor? doneBy, bool hot, bool focus, bool hasRight) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final dark = theme.brightness == Brightness.dark;
    final tone = widget.accent;
    final tint = dark ? .15 : .07;
    const corner = Radius.circular(10);
    final radius = hasRight
        ? const BorderRadius.horizontal(left: corner)
        : BorderRadius.circular(10);
    final face = _surface(
      key: const ValueKey('job-state-face'),
      focus: focus,
      radius: radius,
      background: Color.lerp(scheme.surface, tone, hot ? tint * 1.6 : tint)!,
      edge: Color.lerp(scheme.outlineVariant, tone, dark ? .34 : .2)!,
      ring: roles.focusRing,
      child: AnimatedBuilder(
        animation: _peek,
        builder: (context, child) {
          final slide = _slide.value.clamp(0.0, 1.0);
          if (slide == 0) return child!;
          return Opacity(
            opacity: 1 - .85 * slide,
            child: Transform.translate(
                offset: Offset(-14 * slide, 0), child: child),
          );
        },
        child: Padding(
          padding: const EdgeInsets.only(left: 12, right: 14),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                DecoratedBox(
                  decoration:
                      BoxDecoration(color: tone, shape: BoxShape.circle),
                  child: const SizedBox.square(dimension: 8),
                ),
                const SizedBox(width: 7),
                Flexible(child: _line(name, scheme.onSurface)),
                if (widget.onStatus != null) ...[
                  const SizedBox(width: 4),
                  Icon(Icons.keyboard_arrow_down_rounded,
                      size: 15, color: scheme.onSurfaceVariant),
                ],
              ]),
              if (detail.isNotEmpty || doneBy != null) ...[
                const SizedBox(height: 2),
                Padding(
                  padding: const EdgeInsets.only(left: 15),
                  // La marca va pegada al tiempo que lleva: «IA 2 h».
                  child: Row(children: [
                    if (doneBy != null) ...[
                      Padding(
                        padding: const EdgeInsets.only(top: 1.5),
                        child: ChangeSign(doneBy, size: 12.5),
                      ),
                      const SizedBox(width: 5),
                    ],
                    Flexible(
                      child: _line(
                          detail, widget.metaColor ?? scheme.onSurfaceVariant,
                          small: true, strong: widget.metaColor != null),
                    ),
                  ]),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    return AnimatedBuilder(
      animation: _peek,
      builder: (context, child) =>
          Opacity(opacity: _slide.value >= .995 ? 0 : 1, child: child),
      child: face,
    );
  }

  Widget _surface(
      {required Key key,
      required BorderRadius radius,
      required Color background,
      required Color edge,
      required bool focus,
      required Color ring,
      required Widget child}) {
    return DecoratedBox(
      key: key,
      decoration: BoxDecoration(
        color: background,
        borderRadius: radius,
        border: Border.all(color: edge),
        boxShadow: focus
            ? [
                BoxShadow(color: ring, spreadRadius: 3),
                BoxShadow(
                    color: Theme.of(context).colorScheme.surface,
                    spreadRadius: 1),
              ]
            : null,
      ),
      child: child,
    );
  }

  Widget _line(String text, Color color,
      {bool small = false, bool strong = false}) {
    final size = small ? 11.5 : 13.5;
    return SizedBox(
      height: small ? 14 : 17,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(text,
            maxLines: 1,
            softWrap: false,
            style: TextStyle(
              color: color,
              fontSize: size,
              fontWeight: small && !strong ? FontWeight.w500 : FontWeight.w700,
              letterSpacing: small ? 0 : -.1,
              height: (small ? 14 : 17) / size,
              fontFeatures: const [FontFeature.tabularFigures()],
            )),
      ),
    );
  }
}

const _arrowRadius = 11.0;

/// Sobre Estado sólo la mitad visible de la flecha puede avanzar el trabajo.
class _NextHitArea extends CustomClipper<Path> {
  const _NextHitArea();

  @override
  Path getClip(Size size) => Path()
    ..fillType = PathFillType.nonZero
    ..addRect(Rect.fromLTRB(_arrowRadius, 0, size.width, size.height))
    ..addOval(Rect.fromCircle(
        center: Offset(_arrowRadius, size.height / 2), radius: _arrowRadius));

  @override
  bool shouldReclip(_NextHitArea oldClipper) => false;
}

class _CellButton extends StatefulWidget {
  const _CellButton(
      {super.key,
      required this.label,
      required this.hint,
      required this.onTap,
      required this.builder,
      this.onActivate,
      this.onLeave,
      this.onPointed});

  final String label;
  final String? hint;
  final ValueChanged<BuildContext>? onTap;

  /// Lo que hace el lector de pantalla, si no es lo mismo que un toque.
  final ValueChanged<BuildContext>? onActivate;
  final VoidCallback? onLeave;
  final void Function(bool hot, bool focus)? onPointed;
  final Widget Function(BuildContext context, bool hot, bool focus) builder;

  @override
  State<_CellButton> createState() => _CellButtonState();
}

class _CellButtonState extends State<_CellButton> {
  bool _hover = false;
  bool _focus = false;

  void _report() => widget.onPointed?.call(_hover || _focus, _focus);

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    void press() => widget.onTap?.call(context);
    return Semantics(
      button: enabled,
      label: widget.label,
      hint: widget.hint,
      excludeSemantics: true,
      onTap: enabled
          ? () => (widget.onActivate ?? widget.onTap)?.call(context)
          : null,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onEnter: (_) {
          setState(() => _hover = true);
          _report();
        },
        onExit: (_) {
          setState(() => _hover = false);
          _report();
          widget.onLeave?.call();
        },
        child: FocusableActionDetector(
          enabled: enabled,
          mouseCursor: MouseCursor.defer,
          onShowFocusHighlight: (value) {
            setState(() => _focus = value);
            _report();
            if (value && !_hover) widget.onLeave?.call();
          },
          shortcuts: const {
            SingleActivator(LogicalKeyboardKey.enter, includeRepeats: false):
                ActivateIntent(),
            SingleActivator(LogicalKeyboardKey.space, includeRepeats: false):
                ActivateIntent(),
          },
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) {
              press();
              return null;
            }),
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: enabled ? press : null,
            child:
                widget.builder(context, enabled && (_focus || _hover), _focus),
          ),
        ),
      ),
    );
  }
}
