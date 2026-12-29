import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../shared/widgets/vb_status_badge.dart';
import '../services/bike_intake_photos.dart';
import '../services/bike_photo_analysis.dart';
import '../services/bike_wheels.dart';
import '../services/phone_handoff.dart';
import 'bike_color_field.dart';
import 'bike_part_rows.dart';
import 'phone_menu.dart';
import 'phone_sent_dialog.dart';

/// Cuánto de lo leído muestra la tarjeta: con las cajas del formulario al lado,
/// el nombre, el aro o el color ya están a la vista y sólo faltan las piezas.
enum IntakeFacts { all, parts, none }

/// La foto del ingreso y lo que se va leyendo en ella (lámina 2 de GPT, aprobada
/// por el dueño el 2026-12-21). Sin foto es un botón; con foto, la ficha que se
/// llena sola mientras la persona sigue.
class BikeIntakeCard extends StatelessWidget {
  const BikeIntakeCard({
    super.key,
    required this.session,
    required this.form,
    required this.onPick,
    this.onCamera,
    this.onRetry,
    this.phone,
    this.onPhone,
    this.onConfirm,
    this.onWrite,
    this.enabled = true,
    this.facts = IntakeFacts.all,
    this.roomy = false,
  });

  final BikeIntakeSession session;

  /// Lo leído está bien así. Sin esto, la duda se ve pero no se resuelve aquí.
  final ValueChanged<PhotoField>? onConfirm;

  /// Una pieza sin caja propia en el formulario, corregida a mano.
  final void Function(PhotoField field, String value)? onWrite;

  /// Lo que hay en el formulario, por [PhotoField.code]: manda sobre la foto.
  final Map<String, String> form;

  /// Abre la cámara guiada. Nula donde no hay cámara que guiar.
  final VoidCallback? onCamera;
  final VoidCallback onPick;
  final VoidCallback? onRetry;

  /// «Seguir en el celular»: los teléfonos a mano y cómo va el que se mandó.
  final PhoneHandoffSession? phone;
  final ValueChanged<PhoneTarget>? onPhone;
  final bool enabled;

  final IntakeFacts facts;

  /// Sin foto, ocupa el lugar donde se verá la bici.
  final bool roomy;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([session, phone]),
        builder: (context, _) => session.photo != null
            ? _record(context)
            : phone?.waiting ?? false
                ? _OnThePhone(
                    phone: phone!,
                    session: session,
                    onBack: enabled ? phone!.bringBack : null)
                : _start(context),
      );

  Widget _start(BuildContext context) {
    final camera = onCamera;
    if (camera == null && onPhone != null && (phone?.loaded ?? false)) {
      return _startOnPhone(context);
    }
    final label =
        camera == null ? 'Elegir foto de la bici' : 'Fotografiar bici';
    final icon = camera == null
        ? Icons.add_photo_alternate_outlined
        : Icons.photo_camera_outlined;
    if (roomy) {
      final scheme = Theme.of(context).colorScheme;
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Material(
          color: scheme.primary.withValues(alpha: .07),
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: BorderSide(color: scheme.primary.withValues(alpha: .35))),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: const ValueKey('bike-intake-start'),
            onTap: enabled ? camera ?? onPick : null,
            child: SizedBox(
              height: 200,
              child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(icon, size: 38, color: scheme.primary),
                    const SizedBox(height: 12),
                    Text(label,
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(
                                color: scheme.primary,
                                fontWeight: FontWeight.w700)),
                  ]),
            ),
          ),
        ),
        if (camera != null)
          TextButton.icon(
            key: const ValueKey('bike-intake-pick'),
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: enabled ? onPick : null,
            icon: const Icon(Icons.photo_library_outlined),
            label: const Text('Elegir foto'),
          ),
      ]);
    }
    return Row(children: [
      Expanded(
        child: FilledButton.icon(
          key: const ValueKey('bike-intake-start'),
          style: FilledButton.styleFrom(
              minimumSize: const Size(0, 56),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14))),
          onPressed: enabled ? camera ?? onPick : null,
          icon: Icon(icon, size: 24),
          label: Text(label),
        ),
      ),
      if (camera != null) ...[
        const SizedBox(width: 10),
        IconButton.outlined(
          key: const ValueKey('bike-intake-pick'),
          tooltip: 'Elegir foto',
          constraints: const BoxConstraints(minWidth: 56, minHeight: 56),
          style: IconButton.styleFrom(
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14))),
          onPressed: enabled ? onPick : null,
          icon: const Icon(Icons.photo_library_outlined),
        ),
      ],
    ]);
  }

  /// En el computador la foto la saca el celular; una guardada es lo segundo.
  Widget _startOnPhone(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final target = phone!.target;
    final busy = phone!.sending;
    Future<void> send(PhoneTarget to) async {
      onPhone!(to);
      if (await showPhoneSent(context, phone!)) phone!.bringBack();
    }

    Widget choice(Widget Function(VoidCallback? open) builder) => MenuAnchor(
          menuChildren: phoneMenu(context, phone!, send),
          builder: (_, menu, __) => builder(!enabled || busy
              ? null
              : () => menu.isOpen ? menu.close() : menu.open()),
        );
    final pick = TextButton.icon(
      key: const ValueKey('bike-intake-pick'),
      style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
      onPressed: enabled && !busy ? onPick : null,
      icon: const Icon(Icons.photo_library_outlined),
      label: const Text('Elegir foto'),
    );
    final problem = phone!.problem;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      choice((open) => Material(
            color: scheme.primary.withValues(alpha: .07),
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
                side: BorderSide(color: scheme.primary.withValues(alpha: .35))),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: const ValueKey('bike-intake-phone'),
              onTap: !enabled || busy
                  ? null
                  : target != null
                      ? () => send(target)
                      : phone!.targets.isEmpty
                          ? () => linkPhone(context, phone!, send)
                          : open,
              child: SizedBox(
                height: roomy ? 200 : 112,
                child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (busy)
                        SizedBox.square(
                            dimension: 34,
                            child: CircularProgressIndicator(
                                strokeWidth: 3, color: scheme.primary))
                      else
                        Icon(Icons.smartphone_rounded,
                            size: roomy ? 38 : 30, color: scheme.primary),
                      SizedBox(height: roomy ? 12 : 6),
                      Text('Seguir en el celular',
                          style: theme.textTheme.titleMedium?.copyWith(
                              color: scheme.primary,
                              fontWeight: FontWeight.w700)),
                      if (phone!.targets.isEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text('Vincular celular',
                              style: theme.textTheme.bodyMedium
                                  ?.copyWith(color: scheme.onSurfaceVariant)),
                        )
                      else
                        TextButton.icon(
                          key: const ValueKey('bike-intake-other-phone'),
                          iconAlignment: IconAlignment.end,
                          style: TextButton.styleFrom(
                              minimumSize: const Size(48, 40),
                              foregroundColor: scheme.onSurfaceVariant),
                          onPressed: open,
                          icon: const Icon(Icons.expand_more_rounded, size: 18),
                          label: Text(target?.label ?? 'Elegir celular'),
                        ),
                    ]),
              ),
            ),
          )),
      if (problem != null)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(problem,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: scheme.error, fontWeight: FontWeight.w600)),
        ),
      pick,
    ]);
  }

  Widget _record(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(15),
        child: LayoutBuilder(builder: (context, box) {
          final wide = box.maxWidth >= 640;
          final data = Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
            child: _data(context, columns: box.maxWidth >= 980 ? 2 : 1),
          );
          if (!wide) {
            return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [_photo(context), _progress(context), data]);
          }
          final width = (box.maxWidth * .4).clamp(260.0, 420.0);
          return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(
                width: width,
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [_photo(context), _progress(context)])),
            Expanded(child: data),
          ]);
        }),
      ),
    );
  }

  Widget _photo(BuildContext context) => AspectRatio(
        aspectRatio: 3 / 2,
        child: Stack(fit: StackFit.expand, children: [
          _CenteredPhoto(session: session),
          if (session.portrait case final image?)
            _PortraitReveal(key: ObjectKey(image), image: image),
          if (enabled)
            Positioned(
              top: 8,
              right: 8,
              child: IconButton.filled(
                tooltip: 'Repetir foto',
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                style: IconButton.styleFrom(
                    backgroundColor: Colors.black.withValues(alpha: .55),
                    foregroundColor: Colors.white),
                onPressed: onCamera ?? onPick,
                icon: const Icon(Icons.replay_rounded),
              ),
            ),
        ]),
      );

  Widget _progress(BuildContext context) {
    final (goal, time) = switch (session.step) {
      BikeIntakeStep.sending => (.15, const Duration(seconds: 4)),
      BikeIntakeStep.seeing => (.45, const Duration(seconds: 12)),
      BikeIntakeStep.searching => (.8, const Duration(seconds: 45)),
      _ when session.drawing => (.95, const Duration(seconds: 60)),
      _ => (1.0, const Duration(milliseconds: 300)),
    };
    final scheme = Theme.of(context).colorScheme;
    return AnimatedOpacity(
      opacity: session.working || session.drawing ? 1 : 0,
      duration: const Duration(milliseconds: 300),
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: goal),
        duration: time,
        curve: Curves.easeOutCubic,
        builder: (context, value, _) => LinearProgressIndicator(
          value: value,
          minHeight: 5,
          backgroundColor: scheme.primary.withValues(alpha: .16),
          semanticsLabel: _doing,
        ),
      ),
    );
  }

  /// Una cosa a la vez: la imagen se nombra cuando ya no hay nada que leer.
  String get _doing => session.working || !session.drawing
      ? session.step.label
      : 'Creando imagen';

  /// Lo escrito manda; si no hay nada, lo que se leyó.
  String? _value(PhotoField field) {
    final written = form[field.code]?.trim();
    if (written != null && written.isNotEmpty) return written;
    return session.facts[field]?.value;
  }

  /// Se leyó con duda, o lo dice la ficha del modelo.
  bool _unsure(PhotoField field) {
    final fact = session.facts[field];
    return fact != null && !fact.high && fact.value == _value(field);
  }

  /// Y nadie lo ha mirado todavía.
  bool _doubt(PhotoField field) =>
      _unsure(field) && !session.confirmed.contains(field);

  VoidCallback? _confirm(Iterable<PhotoField> fields) {
    final confirm = enabled ? onConfirm : null;
    final doubts = fields.where(_doubt).toList();
    return confirm == null || doubts.isEmpty
        ? null
        : () => doubts.forEach(confirm);
  }

  VoidCallback? _edit(BuildContext context, List<PhotoField> row) {
    final write = enabled ? onWrite : null;
    final parts = [
      for (final field in row)
        if (!field.hasBox) field
    ];
    // «Disco hidráulico» se cambia en su caja; el lápiz es de lo que no la tiene.
    if (write == null ||
        parts.isEmpty ||
        row.first.hasBox && parts.every((field) => _value(field) == null)) {
      return null;
    }
    return () async {
      final now = {
        for (final field in parts)
          if (_value(field) case final value?) field.code: value
      };
      final said = await editBikeParts(context, parts, now);
      said?.forEach((field, value) {
        if (value != (now[field.code] ?? '') || _doubt(field)) {
          write(field, value);
        }
      });
    };
  }

  Widget _data(BuildContext context, {required int columns}) {
    final theme = Theme.of(context);
    final name = [_value(PhotoField.brand), _value(PhotoField.model)]
        .whereType<String>()
        .join(' ');
    final sure = [
      for (final field in _atAGlance)
        if (_value(field) != null && !_unsure(field)) field
    ];
    final said = [
      for (final row
          in facts == IntakeFacts.none ? const <List<PhotoField>>[] : _rows)
        if (_line([
          for (final field in row)
            if (!sure.contains(field)) field
        ])
            case final line?)
          line,
    ];
    // Lo que llegó con duda va primero, y no cambia de lugar al resolverlo.
    bool asked(({String label, String text, List<PhotoField> row}) line) =>
        line.row.any((field) => session.facts[field]?.high == false);
    final rows = [
      ...said.where(asked),
      ...said.where((line) => !asked(line)),
    ];
    final problem = session.problem;
    final whole = facts == IntakeFacts.all;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (facts != IntakeFacts.parts ||
          _unsure(PhotoField.brand) ||
          _unsure(PhotoField.model))
        Row(children: [
          Expanded(
            child: name.isEmpty && session.working
                ? const _Bone(width: 190, height: 20)
                : Text(name.isEmpty ? 'Marca y modelo por anotar' : name,
                    style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: name.isEmpty
                            ? theme.colorScheme.onSurfaceVariant
                            : null)),
          ),
          if (_confirm(const [PhotoField.brand, PhotoField.model])
              case final confirm?)
            ConfirmFact(label: 'marca y modelo', onPressed: confirm)
          else if (_doubt(PhotoField.model))
            const _Doubt(),
        ]),
      if (session.working || session.drawing || problem != null) ...[
        const SizedBox(height: 8),
        Semantics(
          liveRegion: true,
          child: Row(children: [
            if (problem == null) ...[
              SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(
                      strokeWidth: 2.4, color: theme.colorScheme.primary)),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: Text(problem ?? _doing,
                  style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: problem == null
                          ? theme.colorScheme.primary
                          : theme.colorScheme.error)),
            ),
            if (problem != null && enabled)
              TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                  onPressed: session.unclear ? onCamera ?? onPick : onRetry,
                  child: Text(session.unclear ? 'Repetir foto' : 'Reintentar')),
          ]),
        ),
      ],
      if (whole && sure.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: _glance(context, sure),
        )
      else if (whole && session.working)
        const Padding(
            padding: EdgeInsets.only(top: 10), child: _Bone(width: 240)),
      const SizedBox(height: 6),
      if (columns == 1)
        for (final (i, row) in rows.indexed)
          _row(context, row.label, row.text, row.row,
              last: i == rows.length - 1)
      else
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (var side = 0; side < 2; side++) ...[
            if (side > 0) const SizedBox(width: 28),
            Expanded(
              child: Column(children: [
                for (var i = side; i < rows.length; i += 2)
                  _row(context, rows[i].label, rows[i].text, rows[i].row,
                      last: i + 2 >= rows.length),
              ]),
            ),
          ],
        ]),
    ]);
  }

  /// Lo que se reconoce de una mirada y tiene su caja en el formulario: junto,
  /// bajo el nombre. Una fila por dato dejaba lo que hay que confirmar abajo.
  static const _atAGlance = [
    PhotoField.type,
    PhotoField.wheel,
    PhotoField.color,
    PhotoField.brakes,
    PhotoField.speeds,
    PhotoField.years,
  ];

  Widget _glance(BuildContext context, List<PhotoField> fields) {
    final style = Theme.of(context).textTheme.bodyLarge;
    return Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        runSpacing: 2,
        children: [
          for (final (i, field) in fields.indexed)
            Row(mainAxisSize: MainAxisSize.min, children: [
              Flexible(
                child: switch (field) {
                  PhotoField.color =>
                    BikeColorLabel(_value(field)!, style: style),
                  PhotoField.wheel => Text(
                      'Aro ${photoValueLabel(field, _value(field)!)}',
                      style: style),
                  _ =>
                    Text(photoValueLabel(field, _value(field)!), style: style),
                },
              ),
              if (i < fields.length - 1) Text(' · ', style: style),
            ]),
        ]);
  }

  /// Cada línea, con el dato que va al lado del primero. Los neumáticos, arriba:
  /// es lo que más se cambia de una bici.
  static const _rows = <List<PhotoField>>[
    [PhotoField.type],
    [PhotoField.color],
    [PhotoField.wheel],
    [PhotoField.brakes, PhotoField.brakeLevers],
    [PhotoField.years],
    [PhotoField.rearDerailleur, PhotoField.speeds],
    [PhotoField.tires],
    [PhotoField.fork, PhotoField.forkTravel],
    [PhotoField.cassette],
    [PhotoField.crankset, PhotoField.chainrings],
    [PhotoField.groupset],
    [PhotoField.shifters],
    [PhotoField.bottomBracket],
    [PhotoField.seatpost],
  ];

  /// Las que se muestran esperando mientras se lee: las que casi siempre salen.
  static const _expected = {
    PhotoField.rearDerailleur,
    PhotoField.years,
    PhotoField.fork,
  };

  ({String label, String text, List<PhotoField> row})? _line(
      List<PhotoField> row) {
    final said = [
      for (final field in row)
        if (_value(field) != null) field
    ];
    if (said.isEmpty) {
      return session.working && row.isNotEmpty && _expected.contains(row.first)
          ? (label: row.first.label, text: '', row: row)
          : null;
    }
    return (
      label: said.first.label,
      text: [for (final field in said) photoValueLabel(field, _value(field)!)]
          .join(' · '),
      row: row
    );
  }

  Widget _row(
      BuildContext context, String label, String text, List<PhotoField> row,
      {required bool last}) {
    final style = Theme.of(context)
        .textTheme
        .bodyLarge
        ?.copyWith(fontWeight: FontWeight.w600);
    final confirm = _confirm(row);
    return BikeFactRow(
      label: label,
      last: last,
      value: text.isEmpty
          ? _Bone(width: 90 + (label.length * 17) % 90)
          : row.first == PhotoField.color
              ? BikeColorLabel(text, style: style)
              : Text(text, style: style),
      onEdit: text.isEmpty ? null : _edit(context, row),
      onConfirm: confirm,
      trailing: row.any(_doubt) ? const _Doubt() : null,
    );
  }
}

/// El ingreso sigue en el teléfono: qué pasó con lo que se mandó.
class _OnThePhone extends StatelessWidget {
  const _OnThePhone(
      {required this.phone, required this.session, required this.onBack});
  final PhoneHandoffSession phone;
  final BikeIntakeSession session;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final handoff = phone.current!;
    final (icon, status) = switch (handoff.state) {
      PhoneHandoffState.sent => switch (phone.ring) {
          PhoneRing.sending => (
              Icons.notifications_none_rounded,
              'Enviando notificación'
            ),
          PhoneRing.sent => (
              Icons.notifications_active_rounded,
              'Notificación enviada'
            ),
          PhoneRing.lost => (
              Icons.notifications_off_rounded,
              'La notificación no llegó'
            ),
          PhoneRing.silent => (
              Icons.qr_code_2_rounded,
              'Por abrir en el celular'
            ),
        },
      PhoneHandoffState.open => (
          Icons.photo_camera_rounded,
          'Abierto en el celular'
        ),
      _ => (
          Icons.cloud_download_rounded,
          session.working ? session.step.label : 'Foto recibida'
        ),
    };
    Widget action(
            String key, IconData icon, String label, VoidCallback? onPressed) =>
        Expanded(
          child: OutlinedButton.icon(
            key: ValueKey(key),
            style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 48),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12))),
            onPressed: onPressed,
            icon: Icon(icon),
            label: Text(label),
          ),
        );
    return DecoratedBox(
      key: const ValueKey('bike-intake-on-phone'),
      decoration: BoxDecoration(
        color: scheme.primary.withValues(alpha: .07),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: scheme.primary.withValues(alpha: .35)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            CircleAvatar(
                radius: 26,
                backgroundColor: scheme.primary,
                child: Icon(icon, size: 28, color: scheme.onPrimary)),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      liveRegion: true,
                      child: Text(status,
                          style: theme.textTheme.titleLarge
                              ?.copyWith(fontWeight: FontWeight.w800)),
                    ),
                    if (phone.target case final target?)
                      Text(target.label,
                          style: theme.textTheme.titleMedium?.copyWith(
                              color: scheme.primary,
                              fontWeight: FontWeight.w700)),
                    if (handoff.customerName case final customer?)
                      Text(customer, style: theme.textTheme.bodyLarge),
                  ]),
            ),
          ]),
          const SizedBox(height: 16),
          Row(children: [
            action('bike-intake-code', Icons.qr_code_2_rounded, 'Código QR',
                () async {
              if (await showPhoneSent(context, phone, code: true)) {
                onBack?.call();
              }
            }),
            const SizedBox(width: 10),
            action('bike-intake-bring-back', Icons.reply_rounded, 'Seguir aquí',
                onBack),
          ]),
        ]),
      ),
    );
  }
}

class _Doubt extends StatelessWidget {
  const _Doubt();
  @override
  Widget build(BuildContext context) => const VbStatusBadge(
      label: 'Por confirmar', tone: VbStatusTone.warning, dense: true);
}

/// Un dato que todavía no llega.
class _Bone extends StatelessWidget {
  const _Bone({required this.width, this.height = 14});
  final double width, height;
  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.centerLeft,
        child: Container(
          width: width,
          height: height,
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(height / 2),
          ),
        ),
      );
}

/// La imagen de catálogo aparece sobre la foto con una línea que la recorre
/// (lámina 2 de GPT). Si no carga, la foto se queda.
class _PortraitReveal extends StatefulWidget {
  const _PortraitReveal({super.key, required this.image});
  final ImageProvider image;
  @override
  State<_PortraitReveal> createState() => _PortraitRevealState();
}

class _PortraitRevealState extends State<_PortraitReveal>
    with SingleTickerProviderStateMixin {
  late final _sweep = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1400));

  @override
  void dispose() {
    _sweep.dispose();
    super.dispose();
  }

  void _show() {
    if (!mounted || _sweep.isAnimating || _sweep.isCompleted) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _sweep.value = 1;
    } else {
      _sweep.forward();
    }
  }

  @override
  Widget build(BuildContext context) {
    final picture = Image(
      image: widget.image,
      fit: BoxFit.contain,
      semanticLabel: 'Imagen de la bici',
      errorBuilder: (_, __, ___) => const SizedBox.shrink(),
      frameBuilder: (_, child, frame, __) {
        if (frame == null) return const SizedBox.shrink();
        WidgetsBinding.instance.addPostFrameCallback((_) => _show());
        return ColoredBox(color: Colors.white, child: child);
      },
    );
    final line = Theme.of(context).colorScheme.primary;
    return LayoutBuilder(
      builder: (context, box) => AnimatedBuilder(
        animation: _sweep,
        child: SizedBox(
            width: box.maxWidth, height: box.maxHeight, child: picture),
        builder: (context, child) {
          final at = Curves.easeInOutCubic.transform(_sweep.value);
          return Stack(children: [
            ClipRect(
              child: Align(
                  alignment: Alignment.centerLeft,
                  widthFactor: at,
                  child: child),
            ),
            if (_sweep.isAnimating)
              Positioned(
                left: box.maxWidth * at - 1.5,
                top: 0,
                bottom: 0,
                child: Container(
                  width: 3,
                  decoration: BoxDecoration(
                      color: Color.lerp(line, Colors.white, .5),
                      boxShadow: [
                        BoxShadow(color: line, blurRadius: 14, spreadRadius: 3)
                      ]),
                ),
              ),
          ]);
        },
      ),
    );
  }
}

/// La foto recortada en 3:2 con la bici al medio, no la mitad del piso.
class _CenteredPhoto extends StatelessWidget {
  const _CenteredPhoto({required this.session});
  final BikeIntakeSession session;

  /// Del centro de la foto al de la bici, para una foto de alto [tall].
  static double _shift(WheelPair? wheels, double tall) {
    if (wheels == null) return 0;
    final axle = (wheels.left.y + wheels.right.y) / 2;
    final middle = axle - wheels.radius * .6, room = tall - 2 / 3;
    if (room <= 0) return 0;
    return (((middle - 1 / 3) / room).clamp(0.0, 1.0)) * 2 - 1;
  }

  @override
  Widget build(BuildContext context) {
    final photo = session.photo!;
    return Image.memory(
      photo,
      fit: BoxFit.cover,
      gaplessPlayback: true,
      cacheWidth: math.min(
          1600,
          (MediaQuery.sizeOf(context).width *
                  MediaQuery.devicePixelRatioOf(context))
              .round()),
      alignment: Alignment(0, _shift(session.wheels, 4 / 3)),
      semanticLabel: 'Foto de la bici',
      errorBuilder: (context, _, __) => const Center(
          child: Icon(Icons.image_not_supported_outlined, size: 40)),
    );
  }
}
