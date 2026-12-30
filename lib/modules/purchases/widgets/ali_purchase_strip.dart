import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../shared/services/aliexpress_listing.dart';
import '../../../shared/services/workspace_manager.dart';
import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../bikeshop/models/job_next_step.dart' show jobStepMoney;
import '../models/ali_purchase_run.dart';
import '../models/stock_need_copy.dart';
import 'ali_coupon_box.dart';
import 'stock_photo.dart';

/// La compra del carro, sobre la página de AliExpress: qué publicación toca, qué
/// opción y cuántos paquetes, y al final el cupón y cuánto debería dar. El botón
/// de agregar y el de pagar son los de la página, y los aprieta la persona.
class AliPurchaseStrip extends StatefulWidget {
  const AliPurchaseStrip({
    super.key,
    required this.run,
    required this.go,
    this.page,
    this.identify = identifyAliListing,
  });

  final AliPurchaseRun run;

  /// Lleva la pestaña a la publicación que sigue.
  final ValueChanged<Uri> go;

  /// La publicación abierta, con la opción que está elegida. Nula mientras
  /// carga o si la página es otra cosa.
  final AliExpressListing? page;
  final Future<Map<String, dynamic>> Function(AliExpressListing) identify;

  @override
  State<AliPurchaseStrip> createState() => _AliPurchaseStripState();
}

class _AliPurchaseStripState extends State<AliPurchaseStrip> {
  /// Lo que contestó la base de la opción abierta.
  Map<String, dynamic>? _found;
  String? _asked;

  @override
  void initState() {
    super.initState();
    _ask();
  }

  @override
  void didUpdateWidget(AliPurchaseStrip old) {
    super.didUpdateWidget(old);
    _ask();
  }

  void _ask() {
    final page = widget.page;
    final key = page == null ? null : '${page.itemId} ${page.variantKey}';
    if (key == _asked) return;
    _asked = key;
    _found = null;
    if (page == null || page.incomplete) return;
    unawaited(_identify(page, key!));
  }

  Future<void> _identify(AliExpressListing page, String key) async {
    try {
      final found = await widget.identify(page);
      if (mounted && _asked == key) setState(() => _found = found);
    } catch (error) {
      // Sin respuesta no se sabe si es la opción: se muestra cuál hay que elegir.
      debugPrint('[AliPurchase] option not identified: $error');
    }
  }

  /// Verdadero si la opción abierta es la del carro; nulo si no se sabe.
  bool? _right(AliPurchaseStep step) {
    final page = widget.page, variant = step.variant;
    if (page == null || page.itemId != step.itemId || variant == null) {
      return null;
    }
    return aliOptionIsOpen(page,
        variant: variant, skuId: step.skuId, found: _found);
  }

  @override
  Widget build(BuildContext context) {
    final run = widget.run, step = run.step;
    return _Band(
      run: run,
      builder: (context, wide) =>
          step == null ? _last(context, wide) : _step(context, step, wide),
    );
  }

  _BandParts _step(BuildContext context, AliPurchaseStep step, bool wide) {
    final shell = VinabikeThemeRoles.of(context).shell;
    final run = widget.run;
    final number = '${run.index + 1} de ${run.steps.length}';
    final fallback = Icon(Icons.shopping_bag_outlined,
        size: 22, color: shell.mutedForeground);
    final variant = step.variant?.trim() ?? '';
    final packs = step.units == step.packs
        ? step.packs == 1
            ? 'Una'
            : '${step.packs} unidades'
        : step.packs == 1
            ? '1 paquete'
            : '${step.packs} paquetes';
    return (
      photo: step.photoUrl == null
          ? fallback
          : StockPhoto(
              key: ValueKey(step.photoUrl),
              url: step.photoUrl!,
              fallback: fallback),
      ticket: false,
      title: step.title,
      number: number,
      detail: [
        if (!wide) number,
        if (step.toConfirm) 'Por confirmar',
        if (step.store case final store? when wide) store,
        if (wide && step.units > 1) '${step.units} unidades',
        // La página muestra el precio antes de los descuentos del carro. En el
        // teléfono no caben las dos cosas.
        if (step.paid case final paid?)
          '${jobStepMoney(paid.roundToDouble())}'
              '${wide || !step.toConfirm ? ' con descuentos' : ''}',
      ].join(' · '),
      boxes: [
        if (variant.isNotEmpty)
          _Fact(
            label: wide ? 'Opción' : 'Opción · $packs',
            value: variant,
            right: _right(step),
          ),
        if (wide || variant.isEmpty)
          _Fact(
            label: step.units == step.packs ? 'Cantidad' : 'Paquetes',
            value: '${step.packs}',
            narrow: true,
          ),
      ],
      quiet: (
        label: 'Saltar',
        press: () => widget.go(run.next(taken: false)),
      ),
      main: _BandButton(
        label: 'Siguiente',
        onPressed: () => widget.go(run.next()),
      ),
    );
  }

  _BandParts _last(BuildContext context, bool wide) {
    final run = widget.run, sale = run.sale, coupon = run.coupon;
    final total = run.total, count = run.taken.length;
    final spaces = context.read<WorkspaceManager?>();
    final tab = context.read<Workspace?>();
    final back = spaces == null || tab == null || !spaces.canReturnToOpener(tab)
        ? null
        : () => unawaited(spaces.returnToOpener(tab));
    // La campaña está, y sus códigos todavía no se leen.
    final unseen = sale != null && sale.open && sale.coupons.isEmpty;
    final left = switch (run.left) {
      0 => null,
      1 => '1 sin agregar',
      final n => '$n sin agregar',
    };
    return (
      photo: Icon(Icons.shopping_cart_outlined,
          size: 24, color: VinabikeThemeRoles.of(context).shell.foreground),
      ticket: sale != null && sale.open,
      title: coupon != null
          ? 'Cupón ${coupon.code}'
          : unseen
              ? 'Cupón de la campaña'
              : 'Carro de AliExpress',
      number: null,
      detail: [
        if (coupon != null)
          '−${jobStepMoney(coupon.off)}'
        else if (unseen)
          'en la portada de AliExpress'
        else
          count == 1 ? '1 producto' : '$count productos',
        if (sale != null && sale.open) aliSaleDays(sale, short: !wide),
        if (left != null) left,
      ].join(' · '),
      boxes: [
        if (total != null)
          _Fact(
            label: 'Total cerca de',
            value: jobStepMoney(total.roundToDouble()),
            narrow: wide,
          ),
      ],
      quiet: coupon == null || back == null
          ? null
          : (label: 'Volver al carro', press: back),
      main: coupon != null
          ? AliCouponCopy(
              code: coupon.code,
              builder: (context, copied, copy) => _BandButton(
                  label: copied ? 'Copiado' : 'Copiar cupón', onPressed: copy),
            )
          : back == null
              ? null
              : _BandButton(label: 'Volver al carro', onPressed: back),
    );
  }
}

typedef _BandParts = ({
  Widget? photo,
  bool ticket,
  String title,
  String? number,
  String detail,
  List<_Fact> boxes,
  ({String label, VoidCallback press})? quiet,
  Widget? main,
});

/// La franja: del color de la barra del ERP, para que no se confunda con la
/// página. Ancha va en una línea; en el teléfono, en dos.
class _Band extends StatelessWidget {
  const _Band({required this.run, required this.builder});

  final AliPurchaseRun run;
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
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: part.ticket
                  ? shell.positiveContainer
                  : Color.lerp(surface, shell.foreground, 0.08),
              borderRadius: BorderRadius.circular(wide ? 13 : 11),
            ),
            child: part.ticket
                ? Icon(Icons.confirmation_number_outlined,
                    size: 24, color: shell.positive)
                : part.photo,
          );
          final words = Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Flexible(
                  child: Text(part.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: wide ? 15.5 : 15,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.2,
                          color: shell.foreground)),
                ),
                if (part.number case final number? when wide) ...[
                  const SizedBox(width: 9),
                  Text(number,
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: quietInk)),
                ],
              ]),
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
          final body = wide
              ? Row(children: [
                  photo,
                  const SizedBox(width: 14),
                  Expanded(child: words),
                  for (final fact in part.boxes) ...[
                    const SizedBox(width: 10),
                    ConstrainedBox(
                      constraints: BoxConstraints(
                          minWidth: fact.narrow ? 100 : 150, maxWidth: 260),
                      child: fact,
                    ),
                  ],
                  const SizedBox(width: 8),
                  if (quiet != null) quiet,
                  if (part.main case final main?) ...[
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
                  const SizedBox(height: 8),
                  Row(children: [
                    for (final (index, fact) in part.boxes.indexed) ...[
                      if (index > 0) const SizedBox(width: 8),
                      Expanded(child: fact),
                    ],
                    if (part.main case final main?) ...[
                      if (part.boxes.isNotEmpty) const SizedBox(width: 10),
                      if (part.boxes.isEmpty)
                        Expanded(child: main)
                      else
                        SizedBox(width: 136, child: main),
                    ],
                  ]),
                ]);
          return Column(mainAxisSize: MainAxisSize.min, children: [
            _Progress(run: run, surface: surface),
            Padding(
              padding: wide
                  ? const EdgeInsets.fromLTRB(20, 12, 20, 13)
                  : const EdgeInsets.fromLTRB(14, 9, 14, 11),
              child: body,
            ),
          ]);
        }),
      ),
    );
  }
}

/// Un tramo por publicación: agregada, a la vista, saltada o por ver.
class _Progress extends StatelessWidget {
  const _Progress({required this.run, required this.surface});

  final AliPurchaseRun run;
  final Color surface;

  @override
  Widget build(BuildContext context) {
    final shell = VinabikeThemeRoles.of(context).shell;
    return ExcludeSemantics(
      child: Row(children: [
        for (var i = 0; i < run.steps.length; i++) ...[
          if (i > 0) const SizedBox(width: 3),
          Expanded(
            child: AnimatedContainer(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 220),
              height: 4,
              color: i == run.index
                  ? shell.foreground
                  : switch (run.markOf(i)) {
                      AliStepMark.taken => shell.positive,
                      AliStepMark.skipped =>
                        Color.lerp(surface, shell.mutedForeground, 0.75),
                      AliStepMark.pending =>
                        Color.lerp(surface, shell.mutedForeground, 0.3),
                    },
            ),
          ),
        ],
      ]),
    );
  }
}

/// Lo que hay que elegir o mirar en la página. Con [right] dice si la opción
/// abierta es ésa.
class _Fact extends StatelessWidget {
  const _Fact({
    required this.label,
    required this.value,
    this.right,
    this.narrow = false,
  });

  final String label, value;
  final bool? right;
  final bool narrow;

  @override
  Widget build(BuildContext context) {
    final roles = VinabikeThemeRoles.of(context), shell = roles.shell;
    final wrong = right == false;
    // La franja es oscura en los dos modos: el aviso va siempre claro.
    final (warn, onWarn) = roles.brightness == Brightness.dark
        ? (roles.warning.accent, roles.warning.onAccent)
        : (roles.warning.container, roles.warning.onContainer);
    final fill = wrong
        ? warn
        : right == true
            ? shell.foreground
            : null;
    final ink = wrong
        ? onWarn
        : right == true
            ? shell.canvas
            : shell.foreground;
    return Semantics(
      label: wrong
          ? 'Elegir $value'
          : right == true
              ? '$label $value, elegida'
              : '$label $value',
      excludeSemantics: true,
      child: Container(
        constraints: const BoxConstraints(minHeight: 52),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(12),
          border: fill == null
              ? Border.all(
                  color: Color.lerp(shell.canvas, shell.mutedForeground, 0.45)!)
              : null,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(wrong ? label.replaceFirst('Opción', 'Elegir') : label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: ink.withValues(alpha: 0.78))),
            Row(mainAxisSize: MainAxisSize.min, children: [
              if (right == true) ...[
                Icon(Icons.check, size: 16, color: ink),
                const SizedBox(width: 5),
              ],
              Flexible(
                child: Text(value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: ink,
                        fontFeatures: const [FontFeature.tabularFigures()])),
              ),
            ]),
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
