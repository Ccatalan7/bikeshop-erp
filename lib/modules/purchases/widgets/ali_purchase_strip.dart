import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../shared/services/workspace_manager.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../bikeshop/models/job_next_step.dart' show jobStepMoney;
import '../models/ali_purchase_run.dart';
import '../models/stock_need_copy.dart';
import 'ali_coupon_copy.dart';

/// La compra de un pedido, sobre la confirmación de AliExpress: qué código poner
/// y cuánto debería dar. Cuando ya se pagó, que el ERP la tiene. El botón de
/// pagar es el de la página, y lo aprieta la persona.
class AliPurchaseStrip extends StatelessWidget {
  const AliPurchaseStrip({super.key, required this.run, required this.go});

  final AliPurchaseRun run;

  /// Lleva la pestaña a esa página.
  final ValueChanged<Uri> go;

  @override
  Widget build(BuildContext context) => _Band(
      builder: (context, wide) => switch (run.state) {
            AliRunState.confirming => _confirming(context, wide),
            AliRunState.failed => _plain(
                context,
                wide,
                icon: Icons.error_outline,
                title: 'AliExpress no abrió la compra',
                detail: _things,
                main: _BandButton(
                    label: 'Reintentar', onPressed: () => go(run.url)),
              ),
            AliRunState.reading => _plain(
                context,
                wide,
                icon: null,
                title: 'Leyendo la compra',
                detail: 'Toma menos de un minuto',
              ),
            AliRunState.unpaid => _plain(
                context,
                wide,
                icon: Icons.schedule,
                title: 'Pedido sin pagar',
                detail: 'AliExpress lo guarda un día',
              ),
            AliRunState.unread => _plain(
                context,
                wide,
                icon: Icons.schedule,
                title: 'Compra por leer',
                detail: 'AliExpress todavía no la entrega',
              ),
            AliRunState.done => _plain(
                context,
                wide,
                icon: Icons.check_circle_outline,
                good: true,
                title: 'Compra registrada',
                detail: [if (run.ref case final ref?) ref, _things].join(' · '),
                main: run.orderId == null
                    ? null
                    : _BandButton(
                        label: 'Ver la compra',
                        onPressed: () => unawaited(_open(context))),
              ),
          });

  String get _things => switch (run.taken.length) {
        1 => '1 producto',
        final n => '$n productos',
      };

  /// Cerrar esta pestaña y volver a donde se armó la compra.
  Future<void> Function()? _back(BuildContext context) {
    final spaces = context.read<WorkspaceManager?>();
    final tab = context.read<Workspace?>();
    return spaces == null || tab == null || !spaces.canReturnToOpener(tab)
        ? null
        : () => spaces.returnToOpener(tab);
  }

  Future<void> _open(BuildContext context) async {
    final spaces = context.read<WorkspaceManager?>();
    final route = '/purchases/box/${run.orderId}';
    await _back(context)?.call();
    if (spaces != null) await spaces.pushActiveWorkspace<void>(route);
  }

  _BandParts _confirming(BuildContext context, bool wide) {
    final sale = run.sale, coupon = run.coupon;
    // La campaña está, y sus códigos todavía no se leen.
    final unseen = sale != null && sale.open && sale.coupons.isEmpty;
    final left = switch (run.left) {
      0 => null,
      1 => '1 queda fuera',
      final n => '$n quedan fuera',
    };
    return _plain(
      context,
      wide,
      icon: coupon != null || unseen
          ? Icons.confirmation_number_outlined
          : Icons.shopping_cart_outlined,
      good: coupon != null || unseen,
      title: coupon != null
          ? 'Cupón ${coupon.code}'
          : unseen
              ? 'Cupón de la campaña'
              : 'Compra en AliExpress',
      detail: [
        if (coupon != null)
          '−${jobStepMoney(coupon.off)}'
        else if (unseen)
          'en la portada de AliExpress'
        else
          _things,
        if (sale != null && sale.open) aliSaleDays(sale, short: !wide),
        if (left != null) left,
      ].join(' · '),
      main: coupon == null
          ? null
          : AliCouponCopy(
              code: coupon.code,
              builder: (context, copied, copy) => _BandButton(
                  label: copied ? 'Copiado' : 'Copiar cupón', onPressed: copy),
            ),
    );
  }

  _BandParts _plain(
    BuildContext context,
    bool wide, {
    required IconData? icon,
    required String title,
    required String detail,
    bool good = false,
    Widget? main,
  }) {
    final shell = VinabikeThemeRoles.of(context).shell;
    final back = _back(context), total = run.total;
    final paid = run.state == AliRunState.done;
    return (
      photo: icon == null
          ? SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(
                  strokeWidth: 2.4, color: shell.foreground))
          : Icon(icon,
              size: 24, color: good ? shell.positive : shell.foreground),
      good: good,
      title: title,
      detail: detail,
      fact: total == null || run.state == AliRunState.failed
          ? null
          : _Fact(
              label: run.charged ? 'Total' : 'Total cerca de',
              value: jobStepMoney(total.roundToDouble()),
            ),
      quiet: back == null || paid
          ? null
          : (label: 'Volver al carro', press: () => unawaited(back())),
      main: main,
    );
  }
}

typedef _BandParts = ({
  Widget photo,
  bool good,
  String title,
  String detail,
  _Fact? fact,
  ({String label, VoidCallback press})? quiet,
  Widget? main,
});

/// La franja: del color de la barra del ERP, para que no se confunda con la
/// página. Ancha va en una línea; en el teléfono, en dos.
class _Band extends StatelessWidget {
  const _Band({required this.builder});

  final _BandParts Function(BuildContext context, bool wide) builder;

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context), shell = roles.shell;
    final surface =
        roles.brightness == Brightness.dark ? shell.raised : shell.canvas;
    final quietInk = Color.lerp(shell.foreground, shell.mutedForeground, 0.4)!;
    return Material(
      key: const ValueKey('ali-purchase-strip'),
      color: surface,
      child: SafeArea(
        top: false,
        child: LayoutBuilder(builder: (context, box) {
          final wide = box.maxWidth >= 860;
          final part = builder(context, wide);
          final size = wide ? 52.0 : 44.0;
          final photo = Container(
            width: size,
            height: size,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: part.good
                  ? shell.positiveContainer
                  : Color.lerp(surface, shell.foreground, 0.08),
              borderRadius: BorderRadius.circular(wide ? 13 : 11),
            ),
            child: part.photo,
          );
          final words = Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(part.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: wide ? 15.5 : 15,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.2,
                      color: shell.foreground)),
              const SizedBox(height: 2),
              Text(part.detail,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 13,
                      color: quietInk,
                      fontFeatures: const [FontFeature.tabularFigures()])),
            ],
          );
          final quiet = switch (part.quiet) {
            null => null,
            final quiet => TextButton(
                onPressed: quiet.press,
                style: TextButton.styleFrom(
                  foregroundColor: quietInk,
                  minimumSize: const Size(48, 48),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  textStyle: Theme.of(context)
                      .textTheme
                      .labelLarge
                      ?.copyWith(fontSize: 13.5, fontWeight: FontWeight.w700),
                ),
                child: Text(quiet.label),
              ),
          };
          final fact = part.fact, main = part.main;
          final body = wide
              ? Row(children: [
                  photo,
                  const SizedBox(width: 14),
                  Expanded(child: words),
                  if (fact != null) ...[
                    const SizedBox(width: 10),
                    ConstrainedBox(
                      constraints:
                          const BoxConstraints(minWidth: 100, maxWidth: 260),
                      child: fact,
                    ),
                  ],
                  const SizedBox(width: 8),
                  if (quiet != null) quiet,
                  if (main != null) ...[
                    const SizedBox(width: 8),
                    SizedBox(width: 136, child: main),
                  ],
                ])
              : Column(mainAxisSize: MainAxisSize.min, children: [
                  Row(children: [
                    photo,
                    const SizedBox(width: 11),
                    Expanded(child: words),
                    if (quiet != null) quiet,
                  ]),
                  if (fact != null || main != null) ...[
                    const SizedBox(height: 8),
                    Row(children: [
                      if (fact != null) Expanded(child: fact),
                      if (main != null) ...[
                        if (fact != null) const SizedBox(width: 10),
                        if (fact == null)
                          Expanded(child: main)
                        else
                          SizedBox(width: 136, child: main),
                      ],
                    ]),
                  ],
                ]);
          return Padding(
            padding: wide
                ? const EdgeInsets.fromLTRB(20, 12, 20, 13)
                : const EdgeInsets.fromLTRB(14, 9, 14, 11),
            child: body,
          );
        }),
      ),
    );
  }
}

/// Lo que hay que mirar en la página.
class _Fact extends StatelessWidget {
  const _Fact({required this.label, required this.value});

  final String label, value;

  @override
  Widget build(BuildContext context) {
    final shell = VinabikeThemeRoles.of(context).shell;
    return Semantics(
      label: '$label $value',
      excludeSemantics: true,
      child: Container(
        constraints: const BoxConstraints(minHeight: 52),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
              color: Color.lerp(shell.canvas, shell.mutedForeground, 0.45)!),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: shell.foreground.withValues(alpha: 0.78))),
            Text(value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: shell.foreground,
                    fontFeatures: const [FontFeature.tabularFigures()])),
          ],
        ),
      ),
    );
  }
}

class _BandButton extends StatelessWidget {
  const _BandButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final shell = VinabikeThemeRoles.of(context).shell;
    return FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: shell.foreground,
        foregroundColor: shell.canvas,
        minimumSize: const Size(0, 48),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: Theme.of(context)
            .textTheme
            .labelLarge
            ?.copyWith(fontSize: 14, fontWeight: FontWeight.w700),
      ),
      child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
    );
  }
}
