import '../../../shared/widgets/vb_money_text.dart';

/// El mensaje con que el taller le cobra a un cliente por su chat: cuánto falta,
/// de qué, y cómo pagarlo. La persona lo ve escrito en la caja antes de mandarlo.
///
/// [about] dice de qué es: «tu Oxford Jade (PG-00123)» o «tu compra del 3 de
/// diciembre». [account] son los datos para transferir, uno por línea; sin ellos
/// el mensaje sólo ofrece pagar en el taller.
String paymentRequestText({
  required double owed,
  String greeting = '',
  String about = '',
  List<String> account = const [],
}) {
  final name = greeting.trim();
  final money = VbMoneyText.formatClp(owed);
  return [
    '${name.isEmpty ? 'Hola' : 'Hola $name'}, quedan $money por pagar'
        '${about.trim().isEmpty ? '' : ' de ${about.trim()}'}.',
    '',
    if (account.isEmpty)
      'Puedes pagarlos en el taller, con efectivo o tarjeta.'
    else ...[
      'Puedes pagarlos en el taller o transferir a:',
      '',
      ...account,
      '',
      'Si transfieres, mándanos el comprobante por aquí.',
    ],
  ].join('\n');
}
