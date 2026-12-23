import 'dart:math' as math;

import 'package:flutter/foundation.dart';

// «Precios de servicios» (`service_prices_v1`, 20261216234000): lo que dice la
// lista, lo que de verdad se cobra, lo que cobran otros talleres y el precio
// propuesto. Nada cambia solo: lo aprueba una persona.

/// Lo que cobra otro taller por lo mismo.
@immutable
class ServiceMarketPrice {
  const ServiceMarketPrice({
    required this.id,
    required this.source,
    required this.price,
    this.place,
    this.note,
    this.url,
    this.readOn,
  });

  final String id;
  final String source;
  final String? place;
  final double price;

  /// Con qué se compara: «$8.000 los dos frenos», si cobra por el par.
  final String? note;
  final String? url;
  final DateTime? readOn;

  /// El taller y dónde queda: dos locales de la misma marca no son el mismo.
  String get shop => place == null ? source : '$source, $place';

  static ServiceMarketPrice? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = _text(raw['id']);
    final source = _text(raw['source']);
    final price = _double(raw['price']);
    if (id == null || source == null || price == null) return null;
    return ServiceMarketPrice(
      id: id,
      source: source,
      price: price,
      place: _text(raw['place']),
      note: _text(raw['note']),
      url: _text(raw['url']),
      readOn: _date(raw['read_on']),
    );
  }
}

/// Un precio propuesto, con su motivo.
@immutable
class ServicePriceProposal {
  const ServicePriceProposal({required this.price, required this.reason});

  final double price;
  final String reason;

  static ServicePriceProposal? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final price = _double(raw['price']);
    if (price == null) return null;
    return ServicePriceProposal(
      price: price,
      reason: _text(raw['reason']) ?? '',
    );
  }
}

/// De cuánto venía el precio de hoy, y desde cuándo.
@immutable
class ServicePriceChange {
  const ServicePriceChange({required this.from, required this.at});

  final double from;
  final DateTime at;

  static ServicePriceChange? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final from = _double(raw['from']);
    final at = _date(raw['at']);
    return from == null || at == null
        ? null
        : ServicePriceChange(from: from, at: at);
  }
}

@immutable
class ServicePrice {
  const ServicePrice({
    required this.id,
    required this.name,
    required this.price,
    this.onWeb = false,
    this.perMonth = 0,
    this.charged,
    this.times = 0,
    this.above = 0,
    this.below = 0,
    this.market = const [],
    this.marketPrice,
    this.proposal,
    this.changed,
  });

  final String id;
  final String name;

  /// El de la lista.
  final double price;

  /// Se ve en vinabike.cl, donde cambia junto con la lista.
  final bool onWeb;
  final double perMonth;

  /// Lo que se cobra en promedio, en los últimos seis meses.
  final double? charged;

  /// En cuántas ventas fue, y en cuántas se cobró más o menos que la lista.
  final int times;
  final int above;
  final int below;

  final List<ServiceMarketPrice> market;

  /// El del medio entre los otros talleres.
  final double? marketPrice;
  final ServicePriceProposal? proposal;
  final ServicePriceChange? changed;

  /// Se cobra más que la lista en la mayoría de las ventas.
  bool get outgrewList => times >= 3 && above * 2 > times;

  /// Cuánto más entraría al mes con [next] (menos, si baja). Cuenta contra lo
  /// que ya se cobra, igual que la base: subir la lista hasta ahí no suma.
  double gainAt(double next) {
    if (next == price) return 0;
    if (next < price) return _hundreds((next - price) * perMonth);
    final today = math.max(price, charged ?? price);
    return math.max(0, _hundreds((next - today) * perMonth));
  }

  static double _hundreds(double amount) => (amount / 100).round() * 100;

  static ServicePrice? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final id = _text(raw['product_id']);
    final name = _text(raw['name']);
    final price = _double(raw['price']);
    if (id == null || name == null || price == null) return null;
    return ServicePrice(
      id: id,
      name: name,
      price: price,
      onWeb: raw['on_web'] == true,
      perMonth: _double(raw['per_month']) ?? 0,
      charged: _double(raw['charged']),
      times: _double(raw['times'])?.toInt() ?? 0,
      above: _double(raw['above'])?.toInt() ?? 0,
      below: _double(raw['below'])?.toInt() ?? 0,
      market: [
        if (raw['market'] case final List list)
          for (final entry in list)
            if (ServiceMarketPrice.fromMap(entry) case final other?) other,
      ],
      marketPrice: _double(raw['market_price']),
      proposal: ServicePriceProposal.fromMap(raw['proposal']),
      changed: ServicePriceChange.fromMap(raw['changed']),
    );
  }
}

/// Lo que se suma al precio de un repuesto por ponerlo (`install_prices_v1`,
/// 20261223160000). El catálogo sigue diciendo lo que vale suelto.
@immutable
class InstallPrice {
  const InstallPrice({
    required this.key,
    required this.part,
    this.amount = 0,
    this.usual,
    this.usualTimes = 0,
    this.times = 0,
    this.unlessServiced = false,
  });

  final String key;
  final String part;

  /// Cero si no se suma nada.
  final double amount;

  /// Cuánto se ha cobrado sobre el catálogo, y en cuántas de las veces que se
  /// puso, en seis meses.
  final double? usual;
  final int usualTimes;
  final int times;

  /// No se suma si en el mismo trabajo se regula ese freno.
  final bool unlessServiced;

  static InstallPrice? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final key = _text(raw['key']);
    final part = _text(raw['part']);
    if (key == null || part == null) return null;
    return InstallPrice(
      key: key,
      part: part,
      amount: _double(raw['amount']) ?? 0,
      // «$2.005» es una cuenta, no un precio.
      usual: switch (_double(raw['usual'])) {
        final usual? => ServicePrice._hundreds(usual),
        null => null,
      },
      usualTimes: _double(raw['usual_times'])?.toInt() ?? 0,
      times: _double(raw['times'])?.toInt() ?? 0,
      unlessServiced: raw['unless_serviced'] == true,
    );
  }
}

@immutable
class ServicePrices {
  const ServicePrices({
    required this.services,
    this.installs = const [],
    this.canDecide = false,
  });

  /// Primero lo que está por aprobar y, entre eso, lo que más suma.
  final List<ServicePrice> services;

  final List<InstallPrice> installs;

  /// Si quien mira aprueba los precios. A los demás la base no les manda lo
  /// propuesto: nadie lo cobra antes de tiempo.
  final bool canDecide;

  static ServicePrices? fromMap(Object? raw, [Object? installs]) {
    if (raw is! Map || raw['services'] is! List) return null;
    return ServicePrices(
      canDecide: raw['can_decide'] == true,
      installs: [
        if (installs is List)
          for (final entry in installs)
            if (InstallPrice.fromMap(entry) case final install?) install,
      ],
      services: [
        for (final entry in raw['services'] as List)
          if (ServicePrice.fromMap(entry) case final service?) service,
      ],
    );
  }
}

/// Un cambio de la lista: a cuánto, y cuánto decía cuando se miró.
@immutable
class ServicePriceEdit {
  const ServicePriceEdit({
    required this.id,
    required this.price,
    required this.seen,
    this.isInstall = false,
  });

  /// El servicio, o la pregunta del repuesto si [isInstall].
  final String id;
  final double price;
  final double seen;
  final bool isInstall;

  /// El que lo deshace.
  ServicePriceEdit get reversed =>
      ServicePriceEdit(id: id, price: seen, seen: price, isInstall: isInstall);
}

String? _text(Object? raw) {
  final text = raw?.toString().replaceAll(RegExp(r'\s+'), ' ').trim() ?? '';
  return text.isEmpty ? null : text;
}

double? _double(Object? raw) => switch (raw) {
      num() => raw.toDouble(),
      String() => double.tryParse(raw),
      _ => null,
    };

DateTime? _date(Object? raw) =>
    raw == null ? null : DateTime.tryParse(raw.toString());
