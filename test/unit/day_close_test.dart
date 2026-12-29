import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_erp/modules/accounting/models/day_close.dart';
import 'package:vinabike_erp/modules/accounting/services/day_close_service.dart';
import 'package:vinabike_erp/shared/services/erp_notification_gate.dart';
import 'package:vinabike_erp/shared/services/network/request_safety.dart';
import 'package:vinabike_erp/shared/utils/notification_deep_link.dart';

import '../support/day_close_fixture.dart';

void main() {
  test('el día del aviso y la fecha del chat son los del taller', () {
    final close = DayClose.fromMap(closeFixture());
    expect(close.title, 'Cierre del sábado 19');
    expect(close.paymentLabel, r'6 pagos · un sábado normal, $85.000');
    expect(close.nextLabel, 'El lunes');
    expect(close.nextTime, '10:30');
    expect(close.waitingLabel, '4 clientes sin respuesta');
    expect(close.when(close.waiting.first.since!), 'el martes');
    final anotherZone = CloseItem.fromMap({
      'key': 'chat_reply:1',
      'kind': 'chat_reply',
      'since': '2026-12-16T01:20:00Z',
      'since_day': '2026-12-16',
    });
    expect(close.when(anotherZone.since!), 'el miércoles');
    expect(close.when(close.other.first.since!), 'ayer');
    expect(close.other.last.isVisit, isTrue);
    expect(close.cashLabel, 'Caja sin contar');
    expect(close.lastCountLabel, 'Desde el 7 de diciembre');
  });

  test('singular, aplazado, cero cobros y sin historia no inventan cifras', () {
    final one = DayClose.fromMap(closeFixture(waiting: 1, later: 1)
      ..addAll({'payments': 1, 'normal': null}));
    expect(one.waitingLabel, '1 cliente sin respuesta');
    expect(one.laterLabel, '1 quedó para el lunes');
    expect(one.paymentLabel, '1 pago');
    final empty = DayClose.fromMap(closeFixture(waiting: 0, later: 3)
      ..addAll({
        'collected': 0,
        'payments': 0,
        'normal': null,
        'cash': {'used': false}
      }));
    expect(empty.paymentLabel, 'Sin cobros');
    expect(empty.cashPending, isFalse);
    expect(empty.laterLabel, '3 quedaron para el lunes');
    expect(empty.waiting, isEmpty);
  });

  test('la diferencia de caja usa el mismo umbral que el aviso', () {
    DayClose counted(int amount) => DayClose.fromMap(closeFixture()
      ..['cash'] = {'used': true, 'counted': true, 'difference': amount});
    expect(counted(-99).cashLabel, 'La caja calza');
    expect(counted(99).cashPending, isFalse);
    expect(counted(100).cashLabel, r'Caja · sobraron $100');
    expect(counted(-2000).cashLabel, r'Caja · faltaron $2.000');
    expect(counted(-2000).cashPending, isTrue);
  });

  test('la caja se pide una vez por semana', () {
    DayClose uncounted(bool? due, String last) =>
        DayClose.fromMap(closeFixture()
          ..['cash'] = {
            'used': true,
            'counted': false,
            if (due != null) 'due': due,
            'last_day': last,
          });
    final recent = uncounted(false, '2026-12-16');
    expect(recent.cashPending, isFalse);
    expect(recent.cashLabel, 'Caja contada el miércoles');
    final due = uncounted(true, '2026-12-07');
    expect(due.cashPending, isTrue);
    expect(due.cashLabel, 'Caja sin contar');
    // Un cierre guardado antes de esta regla no trae el dato.
    expect(uncounted(null, '2026-12-16').cashPending, isTrue);
  });

  test('el aviso conserva el día de cierre aunque se abra más tarde', () {
    const route = '/accounting/cash/day-close?day=2026-12-19';
    expect(
        resolveErpNotificationRoute({
          'type': 'day_closed',
          'data': {'day': '2026-12-19'}
        }),
        route);
    expect(resolveErpNotificationRoute({'type': 'day_closed', 'route': route}),
        route);
    expect(isDayCloseRoute(route), isTrue);
    expect(isDayCloseRoute('/accounting/cash'), isFalse);
    expect(isDayCloseRoute('/accounting/cash/day-close-else'), isFalse);
  });

  test('push y campana comparten una sola presentación en la sesión correcta',
      () {
    const push = {
      'kind': 'day_closed',
      'scope': 'usuario:taller',
      'notice_id': 'aviso',
      'route': '/accounting/cash/day-close?day=2026-12-19',
      'title': 'Cerró el sábado · sin cobros',
      'body': 'Todo contestado.',
      'day': '2026-12-19'
    };
    final gate = ErpNotificationGate();
    expect(gate.claimDayClosePush(push), isNull);
    gate.activateScope(userId: 'usuario', tenantId: 'otro');
    expect(gate.claimDayClosePush(push), isNull);
    gate.activateScope(userId: 'usuario', tenantId: 'taller');
    expect(gate.claimDayClosePush({...push, 'scope': 'otro:taller'}), isNull);
    expect(
        gate.claimDayClosePush({...push, 'route': '/accounting/cash'}), isNull);
    final alert = gate.claimDayClosePush(push)!;
    expect(resolveErpNotificationRoute(alert), push['route']);
    expect(alert['title'], push['title']);
    expect(alert['body'], push['body']);
    expect(gate.claimPresentation('erp:aviso'), isFalse);
    expect(gate.claimDayClosePush(push), isNull);
    expect(gate.claimPresentation('erp:antes'), isTrue);
    expect(gate.claimDayClosePush({...push, 'notice_id': 'antes'}), isNull);
  });

  test(
      'una lectura por apertura, sin enviar taller ni reusar la cifra del aviso',
      () async {
    final url = Uri.parse('https://example.invalid/rest/v1/rpc/day_close_v1');
    expect(classifyRequest('POST', url).effect, RequestEffect.read);
    final calls = <Map>[];
    final client = SupabaseClient('https://example.invalid', 'test',
        httpClient: MockClient((request) async {
      expect(request.url, url);
      calls.add(jsonDecode(request.body) as Map);
      return http.Response(
          jsonEncode(closeFixture()..['payments'] = calls.length), 200,
          request: request,
          headers: {'content-type': 'application/json; charset=utf-8'});
    }));
    addTearDown(client.dispose);
    final service = DayCloseService(client: client);
    expect((await service.load(null))?.payments, 1);
    expect((await service.load('2026-12-19'))?.payments, 2);
    expect(calls, [
      {},
      {'p_day': '2026-12-19'}
    ]);
    await expectLater(service.load('2026-02-31'), throwsFormatException);
    expect(calls, hasLength(2));
    await expectLater(service.load('2026-12-18'), throwsFormatException);
  });
}
