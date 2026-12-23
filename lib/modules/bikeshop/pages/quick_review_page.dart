import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../shared/routes/route_exit_guard.dart';
import '../../../shared/services/return_navigation.dart';
import '../../../shared/services/workspace_manager.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/widgets/main_layout.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../../shared/widgets/vb_segmented.dart' show VbDensity;
import '../models/bikeshop_models.dart' show Bike;
import '../services/bikeshop_service.dart';
import '../services/quick_review_controller.dart';
import '../services/quick_review_service.dart';
import '../widgets/bike_portrait.dart';
import '../widgets/quick_review_bike.dart';
import '../widgets/quick_review_parts.dart';
import '../widgets/quick_review_proposal.dart';

Future<void> openQuickReview(BuildContext context, String jobBikeId,
    {bool fromIntake = false}) async {
  final route = '/taller/pegas/revision/${Uri.encodeComponent(jobBikeId)}';
  if (fromIntake) {
    await context.push<void>(route);
  } else {
    await context.read<WorkspaceManager>().pushActiveWorkspace<void>(route);
  }
}

class QuickReviewPage extends StatefulWidget {
  const QuickReviewPage(
      {super.key,
      required this.jobBikeId,
      this.exitGuardScope,
      this.store,
      this.includeWorkspaceShell = true});
  final String jobBikeId;
  final Object? exitGuardScope;
  final QuickReviewStore? store;
  final bool includeWorkspaceShell;

  @override
  State<QuickReviewPage> createState() => _QuickReviewPageState();
}

class _QuickReviewPageState extends State<QuickReviewPage> {
  late final QuickReviewController review;
  bool closing = false;
  bool _leaving = false;
  Future<bool>? _asking;

  @override
  void initState() {
    super.initState();
    review = QuickReviewController(
        widget.jobBikeId,
        widget.store ??
            WorkshopQuickReviewStore(context.read<BikeshopService>()));
    final scope = widget.exitGuardScope;
    if (scope != null) RouteExitGuard.register(scope, this, _canLeave);
    unawaited(review.load());
  }

  @override
  void dispose() {
    final scope = widget.exitGuardScope;
    if (scope != null) RouteExitGuard.unregister(scope, this);
    review.dispose();
    super.dispose();
  }

  /// Sólo pregunta si irse pierde una marca. Lo que ya espera en la bandeja
  /// del equipo se envía solo.
  Future<bool> _canLeave() async {
    if (_leaving || await review.canLeave()) return true;
    if (!mounted || review.quoting) return false;
    // Dos salidas a la vez (la flecha y la barra) son la misma pregunta.
    return _asking ??= _ask().whenComplete(() => _asking = null);
  }

  Future<bool> _ask() async {
    final leave = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Hay marcas sin guardar'),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Seguir revisando')),
          TextButton(
              key: const ValueKey('quick-leave'),
              onPressed: () => Navigator.of(context).pop(true),
              style: TextButton.styleFrom(
                  foregroundColor: Theme.of(context).colorScheme.error),
              child: const Text('Salir sin guardar')),
        ],
      ),
    );
    return leave == true;
  }

  Future<void> _close() async {
    if (closing) return;
    closing = true;
    try {
      if (!await _canLeave() || !mounted) return;
      // La ruta vuelve a consultar al salir: ya se contestó.
      _leaving = true;
      ReturnNavigation.close(context, fallbackRoute: '/taller/pegas');
    } finally {
      closing = false;
    }
  }

  /// El trabajo se abre encima y al volver se relee: pudo cambiar su hoja o su
  /// presupuesto.
  Future<void> _openJob() async {
    final job = review.data?.jobId;
    if (job == null || !await _canLeave() || !mounted) return;
    await context.push<void>('/taller/pegas/${Uri.encodeComponent(job)}');
    if (mounted) await review.load();
  }

  @override
  Widget build(BuildContext context) {
    final body = ListenableBuilder(
        listenable: review,
        builder: (context, _) {
          final data = review.data;
          if (data == null || !data.available) {
            return Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (review.quoting)
                const CircularProgressIndicator()
              else ...[
                Text(review.error ?? 'Revisión no disponible'),
                if (review.error != null)
                  VbButton(
                      label: 'Reintentar',
                      onPressed: review.load,
                      density: VbDensity.touch),
                VbButton(
                    label: 'Volver',
                    onPressed: _close,
                    density: VbDensity.touch,
                    variant: VbButtonVariant.text),
              ],
            ]));
          }
          return LayoutBuilder(builder: (context, box) {
            final colors = Theme.of(context).colorScheme;
            final desktop = box.maxWidth >= 690;
            final sideBySide = box.maxWidth >= 760;
            final pad = desktop ? box.maxWidth * .019 : 0.0;
            final ready = review.missing == 0;
            final parts = QuickReviewParts(review: review, desktop: desktop);
            final proposal = QuickReviewProposal(
                data: data,
                kind: review.kind,
                onKind: review.pickKind,
                pending: !ready,
                desktop: desktop,
                busy: review.quoteBusy,
                onPass: () => review.quote(),
                onRemove: (slot) => review.quote(remove: slot),
                onRestore: (slot) => review.quote(restore: slot),
                onOpenJob: _openJob,
                loadParts: (item) => review.store.parts(data, item),
                onChoose: (slot, id) => review.quote(choose: {slot: id}),
                partsRevision: review.partsRevision,
                onDrivetrain: review.sayDrivetrain);
            Widget card(Widget child) => Material(
                  color: colors.surface,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: BorderSide(color: colors.outlineVariant)),
                  clipBehavior: Clip.antiAlias,
                  child: child,
                );
            if (!desktop) {
              // Terminada y sin una parte abierta, lo que sigue es la
              // propuesta y sube. Con una abierta, las respuestas no se mueven
              // de debajo del dedo.
              final result = ColoredBox(
                  color: colors.surfaceContainerLow, child: proposal);
              final first = ready && review.active == null;
              return SafeArea(
                  child: SingleChildScrollView(
                child: ColoredBox(
                  color: colors.surface,
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _PhoneHeader(review: review),
                        if (review.error != null) _Retry(review: review),
                        _Progress(review: review, desktop: false),
                        if (first) result,
                        parts,
                        const Divider(height: 1),
                        if (!first && (ready || data.items.isNotEmpty)) result,
                      ]),
                ),
              ));
            }
            final panel = card(Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _Progress(review: review, desktop: true),
                  const Divider(height: 1),
                  parts,
                ]));
            return SafeArea(
                child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(pad, 12, pad, 24),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _DesktopHeader(review: review, back: _close),
                    if (review.error != null)
                      Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: _Retry(review: review))),
                    const SizedBox(height: 16),
                    if (sideBySide)
                      Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(flex: 7, child: panel),
                            SizedBox(width: box.maxWidth * .014),
                            Expanded(flex: 3, child: card(proposal)),
                          ])
                    else ...[
                      panel,
                      const SizedBox(height: 14),
                      card(proposal),
                    ],
                  ]),
            ));
          });
        });
    if (!widget.includeWorkspaceShell) return Scaffold(body: body);
    return MainLayout(
      title: 'Diagnóstico rápido',
      onBackPressed: _close,
      // En el teléfono la barra ya trae la flecha: el nombre va una sola vez,
      // junto al avance, y la franja sigue a la barra en el mismo color.
      compactHeader: const MainLayoutCompactHeader(title: ''),
      body: body,
    );
  }
}

class _Retry extends StatelessWidget {
  const _Retry({required this.review});
  final QuickReviewController review;
  @override
  Widget build(BuildContext context) {
    final warning = VinabikeThemeRoles.of(context).warning;
    return Material(
        color: warning.container,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Wrap(
              spacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(review.error!,
                    style: TextStyle(
                        color: warning.onContainer,
                        fontWeight: FontWeight.w700)),
                if (review.conflict)
                  VbButton(
                      label: 'Conservar mis marcas',
                      onPressed: review.keepLocalAnswers,
                      density: VbDensity.touch)
                else
                  VbButton(
                      label: 'Reintentar',
                      onPressed: review.flush,
                      density: VbDensity.touch),
                if (review.unconfirmed)
                  VbButton(
                      label: 'Usar hoja del taller',
                      onPressed: review.load,
                      density: VbDensity.touch,
                      variant: VbButtonVariant.secondary),
              ]),
        ));
  }
}

String _request(QuickReviewData data) =>
    data.request.isEmpty ? 'Sin pedido anotado' : data.request;

/// «DEJA», «PIDE», «PRESUPUESTO»: la etiqueta chica sobre cada dato.
class _Cap extends StatelessWidget {
  const _Cap(this.text, {this.color});
  final String text;
  final Color? color;
  @override
  Widget build(BuildContext context) => Text(text.toUpperCase(),
      semanticsLabel: text,
      style: TextStyle(
          fontSize: 11.5,
          letterSpacing: 1.3,
          fontWeight: FontWeight.w800,
          color: color ?? Theme.of(context).colorScheme.onSurfaceVariant));
}

/// La franja oscura con la bici que se revisa y las curvas del piso a la
/// derecha.
class _Band extends StatelessWidget {
  const _Band(
      {required this.bike,
      required this.art,
      required this.radius,
      required this.child});
  final Bike bike;

  /// Cuánto del ancho toma la bici.
  final double art;
  final double radius;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final shell = VinabikeThemeRoles.of(context).shell;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: DecoratedBox(
        decoration: BoxDecoration(
            gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                stops: const [.15, 1],
                colors: [shell.canvas, shell.raised])),
        child: Stack(children: [
          Positioned.fill(
              child: Align(
            alignment: Alignment.centerRight,
            child: FractionallySizedBox(
              widthFactor: art,
              heightFactor: 1,
              child: Stack(children: [
                const Positioned.fill(child: QuickReviewContour()),
                Positioned.fill(
                    child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: AspectRatio(
                      aspectRatio: 3 / 2,
                      child: BikeImageScope(
                          tenantId: bike.tenantId,
                          modelId: bike.modelId,
                          child: BikePortrait(bike: bike)),
                    ),
                  ),
                )),
              ]),
            ),
          )),
          Material(type: MaterialType.transparency, child: child),
        ]),
      ),
    );
  }
}

class _DesktopHeader extends StatelessWidget {
  const _DesktopHeader({required this.review, required this.back});
  final QuickReviewController review;
  final VoidCallback back;
  @override
  Widget build(BuildContext context) {
    final data = review.data!;
    final colors = Theme.of(context).colorScheme;
    final shell = VinabikeThemeRoles.of(context).shell;
    final request = _request(data);
    final arrived = data.arrivedAt;
    final status = switch (data.status) {
      'sent' => 'Enviado',
      'approved' || 'quote_approved' => 'Aprobado',
      'quote_expired' => 'Vencido',
      'quote_rejected' => 'Rechazado',
      'invoiced' => 'Facturado',
      _ => data.writable ? 'Por enviar' : 'Sólo propuesta',
    };
    Widget fact(int flex, String title, String value) => Expanded(
        flex: flex,
        child: Container(
          padding: EdgeInsets.fromLTRB(title == 'Deja' ? 24 : 28, 2, 20, 2),
          decoration: BoxDecoration(
              border: title == 'Deja'
                  ? null
                  : Border(
                      left: BorderSide(
                          color: shell.foreground.withValues(alpha: .21)))),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                _Cap(title, color: shell.mutedForeground),
                const SizedBox(height: 7),
                Text(value,
                    style: TextStyle(
                        color: shell.foreground,
                        height: 1.3,
                        // Un pedido largo se lee entero, en letra de texto.
                        fontWeight: value.length > 60
                            ? FontWeight.w600
                            : FontWeight.w800,
                        fontSize: value.length > 60 ? 14 : 18)),
              ]),
        ));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        IconButton(
          key: const ValueKey('quick-back'),
          tooltip: 'Volver',
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          onPressed: back,
          icon: const Icon(Icons.arrow_back),
        ),
        const SizedBox(width: 4),
        Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(data.bikeName,
              style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  height: 1.2,
                  letterSpacing: -.4,
                  fontSize: 25)),
          if (arrived != null)
            Text(
                switch (quickReviewDays(arrived, DateTime.now())) {
                  0 => 'Recibida hoy',
                  1 => 'Recibida ayer',
                  final days => 'Recibida hace $days días',
                },
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: colors.onSurfaceVariant)),
        ])),
      ]),
      const SizedBox(height: 12),
      _Band(
        bike: data.bike,
        art: .24,
        radius: 16,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 128),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 18),
            child: IntrinsicHeight(
              child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    fact(21, 'Deja', 'Bicicleta'),
                    fact(35, 'Pide', request),
                    fact(20, 'Presupuesto', status),
                    const Spacer(flex: 24),
                  ]),
            ),
          ),
        ),
      ),
    ]);
  }
}

class _PhoneHeader extends StatelessWidget {
  const _PhoneHeader({required this.review});
  final QuickReviewController review;
  @override
  Widget build(BuildContext context) {
    final data = review.data!;
    final colors = Theme.of(context).colorScheme;
    final shell = VinabikeThemeRoles.of(context).shell;
    final request = _request(data);
    // Un pedido escrito a lo largo va entero debajo, no apretado junto a la
    // bici.
    final long = request.length > 34;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _Band(
        bike: data.bike,
        art: .48,
        radius: 0,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 132),
          child: Row(children: [
            Expanded(
                flex: 58,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 4, 16),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(data.bikeName,
                            style: TextStyle(
                                fontSize: 23,
                                height: 1.2,
                                letterSpacing: -.6,
                                fontWeight: FontWeight.w800,
                                color: shell.foreground)),
                        if (!long) ...[
                          const SizedBox(height: 5),
                          Text(request,
                              style: TextStyle(
                                  fontSize: 13.5,
                                  height: 1.35,
                                  color: shell.foreground.withValues(alpha: .8),
                                  fontWeight: FontWeight.w600)),
                        ],
                      ]),
                )),
            const Spacer(flex: 42),
          ]),
        ),
      ),
      if (long)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const _Cap('Pide'),
            const SizedBox(height: 5),
            Text(request,
                style: TextStyle(
                    fontSize: 14,
                    height: 1.35,
                    fontWeight: FontWeight.w700,
                    color: colors.onSurface)),
          ]),
        ),
      if (long) const Divider(height: 1),
    ]);
  }
}

class _Progress extends StatelessWidget {
  const _Progress({required this.review, required this.desktop});
  final QuickReviewController review;
  final bool desktop;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final roles = VinabikeThemeRoles.of(context);
    final ready = review.missing == 0;
    final track = Row(children: [
      for (final key in review.keys) ...[
        if (key != review.keys.first) const SizedBox(width: 5),
        Expanded(
            child: Container(
                height: 6,
                decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(6),
                    color: !review.sheet.done(key)
                        ? colors.surfaceContainerHighest
                        : ready
                            ? roles.success.accent
                            : colors.primary))),
      ],
    ]);
    final progress = Semantics(
        liveRegion: true,
        child: Text(review.progress,
            style: TextStyle(
                fontSize: desktop ? 15 : (ready ? 18 : 14),
                letterSpacing: ready ? -.3 : 0,
                fontWeight: FontWeight.w800,
                color: desktop && ready
                    ? roles.success.accent
                    : colors.onSurface)));
    final check =
        Icon(Icons.check_circle_outline, size: 21, color: roles.success.accent);
    final undo = VbButton(
        label: 'Deshacer',
        icon: Icons.undo,
        variant: VbButtonVariant.text,
        density: VbDensity.touch,
        onPressed: review.canUndo ? review.undo : null);
    final saving = review.saving && review.error == null;
    // Una sola línea fija: guardar no mueve nada de su lugar.
    final line = SizedBox(
        height: 2,
        child: saving
            ? const LinearProgressIndicator(
                minHeight: 2, semanticsLabel: 'Guardando revisión')
            : null);
    if (desktop) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 3, 6, 1),
          child: Row(children: [
            if (ready) ...[check, const SizedBox(width: 7)],
            progress,
            const SizedBox(width: 22),
            Expanded(child: track),
            const SizedBox(width: 10),
            undo,
          ]),
        ),
        line,
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
        child: Row(children: [
          if (ready) ...[
            check,
            const SizedBox(width: 7),
            Expanded(child: progress),
          ] else ...[
            const Expanded(
                child: Text('Diagnóstico rápido',
                    style: TextStyle(
                        fontSize: 18,
                        letterSpacing: -.3,
                        fontWeight: FontWeight.w800))),
            const SizedBox(width: 8),
            progress,
          ],
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 4, 0),
        child: Row(children: [
          Expanded(child: track),
          const SizedBox(width: 6),
          undo,
        ]),
      ),
      line,
    ]);
  }
}
