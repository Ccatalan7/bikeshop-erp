import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../shared/themes/vinabike_theme_roles.dart';
import '../../bikeshop/models/job_next_step.dart' show jobStepMoney;
import '../models/ali_sale.dart';
import '../models/stock_need_copy.dart';

/// El cupón de la campaña en el carro de AliExpress. Antes de que empiece,
/// cuándo es y cuánto saldría hoy sin él; con la campaña abierta, qué código
/// sirve para este total y cuánto falta para el que sigue.
class AliCouponBox extends StatelessWidget {
  const AliCouponBox({
    super.key,
    required this.sale,
    this.total,
    this.short = false,
  });

  final AliSale sale;

  /// Lo que se paga por el carro, con el cupón ya restado. Nulo si falta algún
  /// precio.
  final double? total;

  /// En el teléfono las fechas van con el mes corto.
  final bool short;

  static String _money(double value) => jobStepMoney(value.roundToDouble());

  @override
  Widget build(BuildContext context) {
    final tone = VinabikeThemeRoles.of(context).success;
    final strong = tone.onContainer, green = tone.accent;
    final soft = strong.withValues(alpha: 0.8);
    final total = this.total;
    final coupon = sale.open && total != null ? sale.couponFor(total) : null;
    final next = sale.open && total != null ? sale.nextFor(total) : null;
    final codes = sale.open && sale.coupons.isNotEmpty;

    Widget pair(String label, String value) => ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 34),
          child: Row(children: [
            Expanded(
                child:
                    Text(label, style: TextStyle(fontSize: 13, color: soft))),
            const SizedBox(width: 8),
            Text(value,
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: strong,
                    fontFeatures: const [FontFeature.tabularFigures()])),
          ]),
        );

    return Container(
      key: const ValueKey('ali-coupon'),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
      decoration: BoxDecoration(
        color: tone.container,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Icon(Icons.confirmation_number_outlined, size: 18, color: green),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                codes
                    ? 'Cupón'
                    : sale.open && sale.expected
                        ? 'Campaña esperada'
                        : 'Con cupón',
                style: TextStyle(
                    fontSize: 13.5, fontWeight: FontWeight.w700, color: green),
              ),
            ),
            const SizedBox(width: 8),
            Text(aliSaleDays(sale, short: short),
                style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: strong)),
          ]),
          const SizedBox(height: 4),
          if (coupon != null)
            AliCouponCode(
                coupon: coupon, ink: strong, accent: green, short: short)
          else if (total != null && !codes)
            pair(sale.open ? 'Sin cupón' : 'Hoy, sin cupón',
                'cerca de ${_money(sale.without(total))}'),
          if (sale.open && !codes)
            pair('Código', 'en la portada de AliExpress'),
          if (next != null) ...[
            if (coupon != null)
              Divider(height: 14, color: strong.withValues(alpha: 0.16)),
            pair(
                '${coupon == null ? 'El primero' : 'El que sigue'}, '
                    '−${_money(next.coupon.off)}',
                'faltan ${_money(next.missing)}'),
          ],
        ],
      ),
    );
  }
}

/// El código, cuánto baja y copiarlo: es lo que se pega al pagar.
class AliCouponCode extends StatelessWidget {
  const AliCouponCode({
    super.key,
    required this.coupon,
    required this.ink,
    required this.accent,
    this.short = false,
  });

  final AliCoupon coupon;
  final Color ink, accent;
  final bool short;

  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(
          child: Wrap(
            spacing: 11,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(coupon.code,
                  style: TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.2,
                      color: ink)),
              Text('−${jobStepMoney(coupon.off)}',
                  style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: accent,
                      fontFeatures: const [FontFeature.tabularFigures()])),
            ],
          ),
        ),
        AliCouponCopy(
          code: coupon.code,
          builder: (context, copied, copy) => TextButton.icon(
            onPressed: copy,
            icon: Icon(copied ? Icons.check : Icons.copy_outlined, size: 16),
            label: Text(copied ? 'Copiado' : 'Copiar'),
            style: TextButton.styleFrom(
              foregroundColor: ink,
              backgroundColor: ink.withValues(alpha: 0.09),
              minimumSize: Size(0, short ? 48 : 36),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              padding: const EdgeInsets.symmetric(horizontal: 13),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10)),
              textStyle: Theme.of(context)
                  .textTheme
                  .labelLarge
                  ?.copyWith(fontSize: 13.5, fontWeight: FontWeight.w700),
            ),
          ),
        ),
      ]);
}

/// Copia el código y lo dice en el mismo botón unos segundos.
class AliCouponCopy extends StatefulWidget {
  const AliCouponCopy({super.key, required this.code, required this.builder});

  final String code;
  final Widget Function(BuildContext context, bool copied, VoidCallback copy)
      builder;

  @override
  State<AliCouponCopy> createState() => _AliCouponCopyState();
}

class _AliCouponCopyState extends State<AliCouponCopy> {
  Timer? _timer;

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.code));
    if (!mounted) return;
    _timer?.cancel();
    setState(() => _timer = Timer(const Duration(seconds: 3), () {
          if (mounted) setState(() => _timer = null);
        }));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, _timer != null, () => unawaited(_copy()));
}
