import 'package:flutter/material.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../../shared/utils/shop_time.dart';
import '../../../shared/widgets/vb_button.dart';
import '../../bikeshop/models/job_next_step.dart' show jobStepMoney;
import '../models/ali_offer.dart';
import '../models/stock_need.dart';
import '../models/stock_need_copy.dart';
import 'stock_controls.dart';
import 'stock_photo.dart';

/// Lo del taller y la publicación que se encontró, lado a lado, para decir si
/// es la misma (20261231238000). Devuelve lo que se dijo, ya guardado, o nulo.
Future<bool?> showAliMatch(
  BuildContext context, {
  required StockNeedBuy buy,
  required AliOtherListing match,
  required int quantity,
  required Future<Object?> Function(bool same) decide,
  required VoidCallback open,
}) {
  Widget view(BuildContext context) => AliMatchView(
      buy: buy, match: match, quantity: quantity, decide: decide, open: open);
  if (MediaQuery.sizeOf(context).width < 600) {
    return showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Theme.of(context).colorScheme.surface,
        builder: view);
  }
  return showDialog<bool>(
      context: context,
      barrierLabel: 'Cerrar',
      builder: (context) => Dialog(
          backgroundColor: Theme.of(context).colorScheme.surface,
          surfaceTintColor: Colors.transparent,
          clipBehavior: Clip.antiAlias,
          insetPadding: const EdgeInsets.all(20),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: view(context))));
}

class AliMatchView extends StatefulWidget {
  const AliMatchView(
      {super.key,
      required this.buy,
      required this.match,
      required this.quantity,
      required this.decide,
      required this.open});

  final StockNeedBuy buy;
  final AliOtherListing match;
  final int quantity;

  /// Guarda lo que se dijo. Contesta la falla, si la hubo.
  final Future<Object?> Function(bool same) decide;
  final VoidCallback open;

  @override
  State<AliMatchView> createState() => _AliMatchViewState();
}

class _AliMatchViewState extends State<AliMatchView> {
  /// Lo que se está guardando.
  bool? _saying;
  bool _failed = false;

  Future<void> _say(bool same) async {
    setState(() {
      _saying = same;
      _failed = false;
    });
    final failure = await widget.decide(same);
    if (!mounted) return;
    if (failure == null) {
      Navigator.pop(context, same);
    } else {
      setState(() {
        _saying = null;
        _failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final AliMatchView(:buy, :match, :quantity) = widget;
    final scheme = Theme.of(context).colorScheme;
    final muted = scheme.onSurfaceVariant;
    final urgent = stockUrgentInk(context);
    final phone = MediaQuery.sizeOf(context).width < 600;
    final now = shopNow();
    String money(double value) => jobStepMoney(value.roundToDouble());
    final each = match.unitCostFor(quantity);
    // Lo que queda de cada venta: el precio sin IVA menos lo que cuesta traerla.
    final leaves =
        each == null || buy.price <= 0 ? null : buy.price / 1.19 - each;
    final arrives = stockDays(match.arrivesFrom, match.arrivesTo);
    // Si llega una sola, lo de cada una es el total.
    final single = match.packsFor(quantity) * match.units == 1;
    final before = buy.cost <= 0
        ? null
        : 'Antes ${money(buy.cost)} · ${switch (buy.boughtOn) {
            final day? => stockDay(day, now: now),
            null => 'Costo de la ficha',
          }}';
    final facts = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
                child: Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(stockProductName(buy.name),
                        style: const TextStyle(
                            fontSize: 17,
                            height: 1.25,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -.2)))),
            IconButton(
                tooltip: 'Cerrar',
                icon: const Icon(Icons.close, size: 20),
                onPressed: () => Navigator.pop(context)),
          ]),
          const SizedBox(height: 12),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: _Side(title: 'En el taller', url: buy.imageUrl)),
            const SizedBox(width: 12),
            Expanded(
                child: _Side(
                    title: 'En AliExpress',
                    url: match.photoUrl,
                    caption: aliOption(match.variant ?? ''))),
          ]),
          const SizedBox(height: 14),
          if (match.doubt case final doubt?)
            _Line('Falta saber', aliDoubt(doubt),
                icon: Icons.help_outline_rounded, tone: urgent),
          _Line(single ? 'Cuesta' : 'Por $quantity',
              money(match.totalFor(quantity)),
              detail: [
                if (aliOtherPacks(match, quantity) case final packs?) packs,
                aliShipping(match, quantity),
                if (single && before != null) before,
              ].join(' · ')),
          if (each != null && !single)
            _Line('Cada una', money(each), detail: before),
          if (leaves != null)
            _Line('Deja', money(leaves),
                detail: 'Se vende a ${money(buy.price)}',
                tone: leaves <= 0 ? urgent : null),
          if (arrives != null) _Line('Llega', arrives),
          _Line('Vendedor', match.store ?? 'Sin nombre',
              detail: aliRecord(match)),
        ]);
    // Los botones quedan a la vista aunque la pantalla sea baja.
    return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
              child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                  child: facts)),
          Padding(
              padding: EdgeInsets.fromLTRB(20, 14, 20, phone ? 8 : 12),
              child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_failed)
                      Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Text('No se guardó',
                              style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: scheme.error))),
                    Row(children: [
                      Expanded(
                          child: VbButton(
                              label: 'No es',
                              variant: VbButtonVariant.secondary,
                              expand: true,
                              busy: _saying == false,
                              onPressed:
                                  _saying != null ? null : () => _say(false))),
                      const SizedBox(width: 10),
                      Expanded(
                          child: VbButton(
                              label: 'Es la misma',
                              expand: true,
                              busy: _saying == true,
                              onPressed:
                                  _saying != null ? null : () => _say(true))),
                    ]),
                    const SizedBox(height: 4),
                    Center(
                        child: TextButton.icon(
                            icon:
                                Icon(Icons.open_in_new, size: 16, color: muted),
                            label: const Text('Ver en AliExpress'),
                            onPressed: () {
                              Navigator.pop(context);
                              widget.open();
                            })),
                  ])),
        ]);
  }
}

/// Una de las dos fotos, entera y sobre blanco: así las toman las tiendas.
class _Side extends StatelessWidget {
  const _Side({required this.title, required this.url, this.caption});
  final String title;
  final String? url, caption;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final empty = Center(
        child: Icon(Icons.image_not_supported_outlined,
            size: 28, color: Colors.black.withValues(alpha: .35)));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      AspectRatio(
          aspectRatio: 1,
          child: Container(
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                  color: Colors.white, borderRadius: BorderRadius.circular(14)),
              // Encima de la foto: una que llena el cuadro taparía el borde.
              foregroundDecoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                      color: VinabikeThemeRoles.of(context).hairline)),
              child: url == null || url!.isEmpty
                  ? empty
                  : StockPhoto(
                      key: ValueKey(url),
                      url: url!,
                      fallback: empty,
                      fit: BoxFit.contain,
                      pixels: 520))),
      const SizedBox(height: 8),
      Text(title,
          style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: scheme.onSurfaceVariant)),
      if (caption case final caption? when caption.isNotEmpty)
        Text(caption,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
                fontSize: 13, height: 1.3, fontWeight: FontWeight.w600)),
    ]);
  }
}

/// Un dato: su nombre a la izquierda; a la derecha, la cifra y de dónde sale.
class _Line extends StatelessWidget {
  const _Line(this.label, this.value, {this.detail, this.icon, this.tone});
  final String label, value;
  final String? detail;
  final IconData? icon;
  final Color? tone;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = scheme.onSurfaceVariant;
    return Container(
        decoration: BoxDecoration(
            border: Border(
                top: BorderSide(
                    color: VinabikeThemeRoles.of(context).hairline))),
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: MergeSemantics(
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (icon != null) ...[
            Icon(icon, size: 17, color: tone ?? muted),
            const SizedBox(width: 6),
          ],
          Text(label,
              style: TextStyle(
                  fontSize: 13.5,
                  color: tone ?? muted,
                  fontWeight:
                      tone == null ? FontWeight.w500 : FontWeight.w700)),
          const SizedBox(width: 14),
          Expanded(
              child:
                  Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(value,
                textAlign: TextAlign.right,
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: tone ?? scheme.onSurface,
                    fontFeatures: const [FontFeature.tabularFigures()])),
            if (detail case final detail? when detail.isNotEmpty)
              Text(detail,
                  textAlign: TextAlign.right,
                  style: TextStyle(fontSize: 12.5, color: muted)),
          ])),
        ])));
  }
}
