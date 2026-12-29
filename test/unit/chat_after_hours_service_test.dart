import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/services/chat_after_hours_service.dart';

import '../support/fake_chat_after_hours_service.dart';

/// Lo que llega de `chat_after_hours_overview_v1` (20261211234457), dicho
/// como lo muestra «Claude en los chats › Respuestas».
void main() {
  ChatAfterHoursReply reply(Map<String, dynamic> raw) =>
      ChatAfterHoursReply.fromMap(raw)!;

  test('lo que habría respondido en sombra se lee como respuesta', () {
    final item = reply(FakeChatAfterHoursService.item(
      'a',
      'drafted',
      kind: 'horario',
      reply: 'Hola, mañana abrimos a las 10:30.',
    ));
    expect(item.answered, isTrue);
    expect(item.proposed, isTrue);
    expect(item.sent, isFalse, reason: 'no le llegó a nadie');
    expect(item.stateLabel, 'Habría respondido');
    expect(item.replyCaption, 'Claude · habría respondido');
    expect(item.kindLabel, 'Horario');
    expect(item.shownReply, 'Hola, mañana abrimos a las 10:30.');
  });

  test('lo que salió dice que respondió', () {
    final item = reply(FakeChatAfterHoursService.item(
      'a',
      'sent',
      kind: 'saludo',
      reply: 'Hola, buenas noches.',
    ));
    expect(item.sent, isTrue);
    expect(item.proposed, isFalse);
    expect(item.stateLabel, 'Respondió');
    expect(item.replyCaption, 'Claude · respondió');
  });

  test('sin respuesta dice por qué, sin mostrar texto', () {
    final item = reply(FakeChatAfterHoursService.item(
      'a',
      'skipped',
      skipReason: 'respondio_una_persona',
    ));
    expect(item.sent || item.proposed, isFalse);
    expect(item.blocked, isFalse);
    expect(item.stateLabel, 'Respondió el equipo');
    expect(item.shownReply, isNull);
    expect(item.kindLabel, isNull);
  });

  test('una respuesta detenida por un control muestra lo que no salió', () {
    final item = reply(FakeChatAfterHoursService.item(
      'a',
      'skipped',
      kind: 'producto',
      skipReason: 'precio_no_verificado',
      reply: r'Sale $9.990.',
    ));
    expect(item.blocked, isTrue);
    expect(item.stateLabel, 'Detenida · Precio fuera del ERP');
    expect(item.replyCaption, 'Claude · no salió');
    expect(item.shownReply, r'Sale $9.990.');
  });

  test('una falla nombra la causa de Claude', () {
    final item = reply(FakeChatAfterHoursService.item(
      'a',
      'failed',
      errorCode: 'sin_saldo',
    ));
    expect(item.stateLabel, 'No respondió · Crédito de Claude agotado');
    expect(item.sent || item.proposed, isFalse);
  });

  test('los productos llegan con precio y stock, o sólo con su nombre', () {
    final item = reply(FakeChatAfterHoursService.item(
      'a',
      'drafted',
      products: [
        {'nombre': 'Pedal plataforma', 'precio': 12000, 'hay_stock': true},
        'Pedal de resina',
      ],
    ));
    expect(item.products, hasLength(2));
    expect(item.products.first.name, 'Pedal plataforma');
    expect(item.products.first.price, 12000);
    expect(item.products.first.inStock, isTrue);
    expect(item.products.last.name, 'Pedal de resina');
    expect(item.products.last.price, isNull);
  });

  test('un mensaje sin texto dice qué mandó el cliente', () {
    final item = reply(FakeChatAfterHoursService.item(
      'a',
      'skipped',
      messages: [
        {'kind': 'foto', 'at': '2026-12-11T23:06:00Z'},
        {'kind': 'texto', 'text': '  '},
      ],
    ));
    expect(item.customerMessages, hasLength(1),
        reason: 'un texto vacío no se muestra');
    expect(item.customerMessages.single.display, 'Foto');
    expect(item.customerMessages.single.isMedia, isTrue);
  });

  test('cuándo abre se dice como en la lista', () {
    final now = DateTime(2026, 12, 11, 20, 8);
    expect(
      chatAfterHoursOpening(DateTime(2026, 12, 11, 15, 0), now: now),
      'hoy 15:00',
    );
    expect(
      chatAfterHoursOpening(DateTime(2026, 12, 12, 10, 30), now: now),
      'mañana sábado 10:30',
    );
    expect(
      chatAfterHoursOpening(DateTime(2026, 12, 14, 10, 30), now: now),
      'lunes 14 10:30',
    );
  });

  test('el resumen trae el modo, si abre y lo del mes', () async {
    final overview = await FakeChatAfterHoursService().load();
    expect(overview.mode, ChatAfterHoursMode.shadow);
    expect(overview.hasHours, isTrue);
    expect(overview.openNow, isFalse);
    expect(overview.opensAt, DateTime.parse('2026-12-12T13:30:00Z').toLocal());
    expect(overview.monthCostUsd, 1.36);
    expect(overview.items, hasLength(4));
    expect(ChatAfterHoursMode.fromCode('raro'), ChatAfterHoursMode.off);
    // Una base anterior no trae el modo de día: queda apagado.
    expect(ChatAfterHoursOverview.fromMap(const {}).coverMode,
        ChatAfterHoursMode.off);
  });

  test('de día dice cuánto esperó y qué quedó para el equipo', () {
    final reply =
        ChatAfterHoursReply.fromMap(FakeChatAfterHoursService.daytime())!;
    expect(reply.whileOpen, isTrue);
    expect(reply.waitedLabel, 'Esperó 47 min');
    expect(reply.owes, isTrue);
    expect(reply.kindLabel, 'Su bicicleta');
    ChatAfterHoursReply waited(String at) => ChatAfterHoursReply.fromMap({
          ...FakeChatAfterHoursService.daytime(),
          'finished_at': at,
        })!;
    expect(waited('2026-12-11T16:00:00Z').waitedLabel, 'Esperó 1 h');
    expect(waited('2026-12-11T17:05:00Z').waitedLabel, 'Esperó 2 h 5 min');
    // De noche no esperó a nadie.
    final night = FakeChatAfterHoursService.defaultItems().first;
    expect(ChatAfterHoursReply.fromMap(night)!.waitedLabel, isNull);
  });

  test('lo que necesita una persona y lo que no calza dicen por qué', () {
    String label(String skip, {String? text}) => ChatAfterHoursReply.fromMap(
            FakeChatAfterHoursService.item('x', 'skipped',
                skipReason: skip, reply: text))!
        .stateLabel;
    expect(label('para_el_equipo'), 'Para el equipo');
    expect(label('cerro'), 'Ya había cerrado');
    expect(label('estado_no_verificado', text: 'Está lista.'),
        'Detenida · Estado fuera del ERP');
  });
}
