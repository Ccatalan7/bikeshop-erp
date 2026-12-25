/// Cuándo las horas anotadas en la nómina no calzan con las marcadas.
///
/// Las horas del borrador se escriben a mano encima de las de Asistencias, y
/// una cifra cambiada de lugar se pagaba sin que nada lo dijera (2026-12-25:
/// 7 anotadas y 8,27 marcadas; 32,9 y 32,1). El taller redondea a la media
/// hora: de 18 semanas pagadas desde agosto, nadie se apartó más que eso, así
/// que hasta ahí no se avisa. Avisa y no detiene nada.
bool payrollHoursDiffer(double written, double? marked) =>
    marked != null && (marked - written).abs() > 0.505;

/// `8,27`, `32,1`, `7`: sin ceros de más y con coma.
String payrollHoursFigure(double hours) => hours
    .toStringAsFixed(2)
    .replaceFirst(RegExp(r'\.?0+$'), '')
    .replaceAll('.', ',');
