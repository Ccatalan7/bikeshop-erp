/// Cómo se escribe una cifra en un dibujo del asistente.
library;

import 'business_cut.dart';

/// «$1.201.700», «12,5 %», «1.240», «7,5 h», «3 días».
String cutAmount(double value, String unit) {
  final size = value.abs();
  final whole = unit == 'clp' || size == size.roundToDouble() || size >= 1000;
  final fixed = size.toStringAsFixed(whole ? 0 : 1).split('.');
  final digits = fixed.first.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => '.',
  );
  final rounded =
      fixed.length > 1 && fixed.last != '0' ? '$digits,${fixed.last}' : digits;
  final sign = value < 0 && rounded != '0' ? '−' : '';
  return switch (unit) {
    'clp' => '$sign\$$rounded',
    'percent' => '$sign$rounded %',
    'hours' => '$sign$rounded h',
    'count' || 'units' || '' => '$sign$rounded',
    _ => '$sign$rounded $unit',
  };
}

/// La cifra corta del eje: «$250 mil», «−$1,5 M».
String cutTick(double value, String unit) {
  final size = value.abs();
  if (unit != 'clp' || size < 1000) return cutAmount(value, unit);
  String short(double amount) => amount == amount.roundToDouble()
      ? amount.toStringAsFixed(0)
      : amount.toStringAsFixed(1).replaceAll('.', ',');
  final sign = value < 0 ? '−' : '';
  return size >= 1000000
      ? '$sign\$${short(size / 1000000)} M'
      : '$sign\$${short(size / 1000)} mil';
}

/// Un total con lo que cuenta: «16 trabajos», «3 ventas», «$247.000».
String cutTotal(double value,
    {required String? measure, required String unit}) {
  final amount = cutAmount(value, unit);
  final one = value.abs() == 1;
  return switch (measure) {
    'jobs' || 'delivered' => '$amount ${one ? 'trabajo' : 'trabajos'}',
    'tickets' => '$amount ${one ? 'venta' : 'ventas'}',
    'units' => '$amount ${one ? 'unidad' : 'unidades'}',
    _ => amount,
  };
}

extension BusinessCutFigures on BusinessCut {
  String amount(double value) => cutAmount(value, unit);
  String counted(double value) => cutTotal(value, measure: measure, unit: unit);
}

String capitalized(String text) =>
    text.isEmpty ? text : '${text[0].toUpperCase()}${text.substring(1)}';

/// Qué parte del total es, de 0 a 1. Lo que es algo no dice «0 %».
String cutShare(double share) => share > 0 && share < 0.005
    ? '<1 %'
    : cutAmount((share * 100).roundToDouble(), 'percent');
