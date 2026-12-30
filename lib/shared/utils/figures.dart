import 'package:intl/intl.dart';

/// Una cifra como se escribe en Chile: «34», «2,5», «1.250,75».
///
/// Con coma, con punto en los miles y sin ceros de más. Cada pantalla armaba la
/// suya y salían «34.0 horas», «1.0 x $5.000» y «Margen 32.5%». Los montos en
/// pesos son de `ChileanUtils.formatCurrency` y `VbMoneyText`; las medidas de
/// una pieza (27.2 mm, 31.8 mm) se escriben con punto, como en el catálogo.
String figure(num value, {int decimals = 1}) {
  final written = _writers[decimals]!.format(value);
  return written == '-0' ? '0' : written;
}

/// Un monto en otra moneda, siempre con sus centavos: «12,50», «1.250,00».
String withCents(num value) => _cents.format(value);

final _cents = NumberFormat('#,##0.00', 'es_CL');

final Map<int, NumberFormat> _writers = {
  for (final (decimals, pattern) in const [
    (0, '#,##0'),
    (1, '#,##0.#'),
    (2, '#,##0.##'),
  ])
    decimals: NumberFormat(pattern, 'es_CL'),
};

/// Lo que pesa un archivo: «640 B», «820 KB», «3,4 MB», «1,2 GB».
String fileSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  final kb = bytes / 1024;
  if (kb < 1024) return '${figure(kb, decimals: 0)} KB';
  final mb = kb / 1024;
  if (mb < 1024) return '${figure(mb)} MB';
  return '${figure(mb / 1024)} GB';
}
