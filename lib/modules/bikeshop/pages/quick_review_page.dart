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
import '../services/bikeshop_service.dart';
import '../services/quick_review_controller.dart';
import '../services/quick_review_service.dart';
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

  @override
  void initState() {
    super.initState();
    review = QuickReviewController(
        widget.jobBikeId,
        widget.store ??
            WorkshopQuickReviewStore(context.read<BikeshopService>()));
    final scope = widget.exitGuardScope;
    if (scope != null) RouteExitGuard.register(scope, this, review.canLeave);
    unawaited(review.load());
  }

  @override
  void dispose() {
    final scope = widget.exitGuardScope;
    if (scope != null) RouteExitGuard.unregister(scope, this);
    review.dispose();
    super.dispose();
  }

  Future<void> _close() async {
    if (closing) return;
    closing = true;
    try {
      if (await review.canLeave() && mounted) {
        ReturnNavigation.close(context, fallbackRoute: '/taller/pegas');
      }
    } finally {
      closing = false;
    }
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
            final desktop = box.maxWidth >= 690;
            final sideBySide = box.maxWidth >= 760;
            final pad = desktop ? box.maxWidth * .019 : 0.0;
            final progress = _Progress(review: review, desktop: desktop);
            final parts = QuickReviewParts(review: review, desktop: desktop);
            final proposal = ClipRRect(
              borderRadius: BorderRadius.circular(desktop ? 16 : 0),
              child: QuickReviewProposal(
                  data: data,
                  busy: review.quoteBusy,
                  onPass: () => review.quote(),
                  onRemove: (slot) => review.quote(remove: slot),
                  onRestore: (slot) => review.quote(restore: slot)),
            );
            final panel = Material(
              color: Theme.of(context).colorScheme.surface,
              borderRadius: BorderRadius.circular(desktop ? 16 : 0),
              clipBehavior: Clip.antiAlias,
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    progress,
                    if (desktop) const Divider(height: 1),
                    parts,
                  ]),
            );
            return SafeArea(
                child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(pad, desktop ? 12 : 0, pad, 24),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _ContextBand(
                        review: review, desktop: desktop, back: _close),
                    if (review.error != null) _Retry(review: review),
                    if (desktop) const SizedBox(height: 16),
                    if (sideBySide)
                      Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(flex: 7, child: panel),
                            SizedBox(width: box.maxWidth * .014),
                            Expanded(flex: 3, child: proposal),
                          ])
                    else ...[
                      panel,
                      if (desktop)
                        const SizedBox(height: 14)
                      else
                        const Divider(height: 1),
                      proposal,
                    ],
                  ]),
            ));
          });
        });
    if (!widget.includeWorkspaceShell) return Scaffold(body: body);
    return MainLayout(
      title: 'Diagnóstico rápido',
      onBackPressed: _close,
      compactHeader: const MainLayoutCompactHeader(title: 'Diagnóstico rápido'),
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

class _ContextBand extends StatelessWidget {
  const _ContextBand(
      {required this.review, required this.desktop, required this.back});
  final QuickReviewController review;
  final bool desktop;
  final VoidCallback back;
  @override
  Widget build(BuildContext context) {
    final data = review.data!;
    final shell = VinabikeThemeRoles.of(context).shell;
    final request = data.request.isEmpty ? 'Sin pedido anotado' : data.request;
    Widget fact(String title, String value) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(title,
                  style: TextStyle(
                      fontSize: 12,
                      color: shell.mutedForeground,
                      fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              Text(value,
                  style: TextStyle(
                      color: shell.foreground,
                      fontWeight: FontWeight.w700,
                      fontSize: 17)),
            ]);
    final header = Row(children: [
      if (desktop) ...[
        IconButton(
          key: const ValueKey('quick-back'),
          tooltip: 'Volver',
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          onPressed: back,
          icon: const Icon(Icons.arrow_back),
        ),
        Expanded(
            child: Text(data.bikeName,
                style: const TextStyle(
                    fontWeight: FontWeight.w800, fontSize: 24))),
      ] else ...[
        TextButton.icon(
            key: const ValueKey('quick-back'),
            onPressed: back,
            style: TextButton.styleFrom(
                foregroundColor: shell.foreground,
                minimumSize: const Size(48, 48)),
            icon: const Icon(Icons.arrow_back),
            label: const Text('Volver')),
        const Spacer(),
        TextButton.icon(
            onPressed: review.canUndo ? review.undo : null,
            style: TextButton.styleFrom(
                foregroundColor: shell.foreground,
                disabledForegroundColor: shell.mutedForeground,
                minimumSize: const Size(48, 48)),
            icon: const Icon(Icons.undo, size: 18),
            label: const Text('Deshacer')),
      ],
    ]);
    final status = switch (data.status) {
      'sent' => 'Enviado',
      'approved' || 'quote_approved' => 'Aprobado',
      'quote_expired' => 'Vencido',
      'quote_rejected' => 'Rechazado',
      'invoiced' => 'Facturado',
      _ => data.writable ? 'Por enviar' : 'Sólo propuesta',
    };
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (desktop)
        Padding(padding: const EdgeInsets.only(bottom: 10), child: header),
      DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: [shell.canvas, shell.raised]),
          borderRadius: BorderRadius.circular(desktop ? 16 : 0),
        ),
        child: Material(
            type: MaterialType.transparency,
            child: Column(children: [
              if (!desktop) header,
              Padding(
                  padding: EdgeInsets.fromLTRB(desktop ? 22 : 16,
                      desktop ? 10 : 0, 14, desktop ? 10 : 12),
                  child: Row(children: [
                    if (desktop) ...[
                      Expanded(flex: 21, child: fact('Deja', 'Bicicleta')),
                      Expanded(
                          flex: 36,
                          child: Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 10),
                              child: fact('Pide', request))),
                      Expanded(flex: 22, child: fact('Presupuesto', status)),
                    ] else
                      Expanded(
                          flex: 6,
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(data.bikeName,
                                    style: TextStyle(
                                        fontSize: 22,
                                        letterSpacing: -.5,
                                        fontWeight: FontWeight.w800,
                                        color: shell.foreground)),
                                const SizedBox(height: 4),
                                Text(request,
                                    style: TextStyle(
                                        fontSize: 14,
                                        color: shell.mutedForeground,
                                        fontWeight: FontWeight.w600)),
                              ])),
                    Expanded(
                        flex: desktop ? 21 : 4,
                        child: SizedBox(
                            height: desktop ? 80 : 78,
                            child: QuickReviewBike(part: review.active))),
                  ])),
            ])),
      ),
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
    final track = Row(children: [
      for (final key in review.keys) ...[
        if (key != review.keys.first) const SizedBox(width: 5),
        Expanded(
            child: Container(
                height: 6,
                decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(6),
                    color: review.sheet.done(key)
                        ? roles.success.accent
                        : colors.surfaceContainerHighest))),
      ],
    ]);
    final progress = Semantics(
        liveRegion: true,
        child: Text(review.progress,
            style: TextStyle(
                fontSize: desktop ? 16 : 14,
                fontWeight: FontWeight.w800,
                color: review.missing == 0
                    ? roles.success.accent
                    : colors.onSurface)));
    final saving = review.saving && review.error == null;
    return Padding(
      padding: EdgeInsets.symmetric(
          horizontal: desktop ? 16 : 14, vertical: desktop ? 4 : 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          if (!desktop && review.missing != 0)
            Expanded(
                child: Text(
                    review.data!.row['progress']['kind'] == 'routine'
                        ? 'Revisión de rutina'
                        : 'Revisión rápida',
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.w800))),
          if (desktop)
            progress
          else
            Expanded(
                child: Align(
                    alignment: review.missing == 0
                        ? Alignment.centerLeft
                        : Alignment.centerRight,
                    child: progress)),
          if (desktop) ...[
            const SizedBox(width: 16),
            Expanded(flex: 5, child: track),
            const SizedBox(width: 12),
            VbButton(
                label: 'Deshacer',
                icon: Icons.undo,
                variant: VbButtonVariant.text,
                density: VbDensity.touch,
                onPressed: review.canUndo ? review.undo : null),
          ],
        ]),
        if (!desktop) ...[const SizedBox(height: 12), track],
        if (saving)
          const LinearProgressIndicator(
              minHeight: 2, semanticsLabel: 'Guardando revisión'),
      ]),
    );
  }
}
