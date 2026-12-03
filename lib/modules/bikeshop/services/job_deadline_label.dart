import 'package:intl/intl.dart';

/// La entrega comprometida de un trabajo como se lee en su formulario: el
/// día, y la hora sólo cuando se acordó una («el sábado en la mañana»).
///
/// La base entrega el instante en UTC. Se muestra en la hora del equipo: sin
/// eso, una entrega acordada para las 10:00 se leía como las 13:00, y un día
/// elegido en el calendario (medianoche de aquí) habría aparecido con «03:00».
String? jobDeadlineLabel(DateTime? deadline) {
  if (deadline == null) return null;
  final local = deadline.toLocal();
  final onlyTheDay = local.hour == 0 && local.minute == 0;
  return DateFormat(onlyTheDay ? 'dd/MM/yyyy' : 'dd/MM/yyyy · HH:mm')
      .format(local);
}
