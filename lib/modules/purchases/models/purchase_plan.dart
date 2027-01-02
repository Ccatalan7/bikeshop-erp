import 'package:flutter/foundation.dart';

/// Una marca que el taller no vende y que también calza: cuánto bajaría el carro
/// completo si se acepta.
typedef PurchaseNewBrand = ({
  String needKey,
  String? brand,
  double saves,
  String? why,
});

/// Lo que conviene no traer ahora, y por qué.
typedef PurchaseLeft = ({String needKey, String kind, String? why});

/// Cómo se decidió la compra de AliExpress entera (`stock_needs_v1.plan`,
/// 20270102120000). Cada cosa ya trae su publicación en `buy.ali`: aquí va lo que
/// es de todo el carro.
@immutable
class PurchasePlan {
  const PurchasePlan({
    this.says,
    this.saves,
    this.waitUntil,
    this.waitSaves = 0,
    this.brands = const [],
    this.left = const [],
  });

  final String? says;

  /// Lo que se paga de menos que comprando la de siempre en cada cosa.
  final double? saves;

  /// Si conviene esperar una campaña, hasta cuándo y cuánto menos se paga.
  final DateTime? waitUntil;
  final double waitSaves;
  final List<PurchaseNewBrand> brands;
  final List<PurchaseLeft> left;

  PurchaseNewBrand? brandFor(String? needKey) =>
      brands.where((entry) => entry.needKey == needKey).firstOrNull;
  PurchaseLeft? leftFor(String? needKey) =>
      left.where((entry) => entry.needKey == needKey).firstOrNull;

  static PurchasePlan? fromMap(Object? raw) {
    if (raw is! Map) return null;
    double? number(Object? value) => (value as num?)?.toDouble();
    String? text(Object? value) => switch (value?.toString().trim()) {
          null || '' => null,
          final said => said,
        };
    final wait = raw['wait'];
    return PurchasePlan(
      says: text(raw['says']),
      saves: number(raw['saves']),
      waitUntil: wait is Map
          ? DateTime.tryParse(wait['until']?.toString() ?? '')
          : null,
      waitSaves: wait is Map ? number(wait['saves']) ?? 0 : 0,
      brands: [
        if (raw['offers'] case final List list)
          for (final entry in list)
            if (entry is Map && entry['need'] != null)
              (
                needKey: '${entry['need']}',
                brand: text(entry['brand']),
                saves: number(entry['saves']) ?? 0,
                why: text(entry['why'])
              ),
      ],
      left: [
        if (raw['left'] case final List list)
          for (final entry in list)
            if (entry is Map && entry['need'] != null)
              (
                needKey: '${entry['need']}',
                kind: '${entry['kind']}',
                why: text(entry['why'])
              ),
      ],
    );
  }
}
