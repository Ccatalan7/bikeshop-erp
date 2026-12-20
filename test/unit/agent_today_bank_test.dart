import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/agent_today.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/agent_today_copy.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/agent_today_controller.dart';

import '../support/fake_agent_today_service.dart';
import '../support/fake_shop_manual_service.dart';

const _question = <String, Object?>{
  'key': 'bank_question:row:v1',
  'version': 'v1',
  'row_id': 'row',
  'kind': 'bank_question',
  'group': 'calm',
  'audience': 'owner',
  'title': 'TALLER MECÁNICO CENTR',
  'detail': 'Dos ventas',
  'import_id': 'statement',
  'amount': 68000,
  'direction': 'credit',
  'options': [
    {'label': 'FV-101 · Cliente · 12/12', 'option': 0}
  ],
};
const _statement = <String, Object?>{
  'key': 'bank_closed:statement',
  'kind': 'bank_closed',
  'group': 'calm',
  'audience': 'owner',
  'from': '2026-12-15',
  'to': '2026-12-16',
  'import_id': 'statement',
  'pending': 1,
  'movements': 3,
  'closed': {'cardDeposit': 2, 'person': 0},
};

void main() {
  test('Banco se separa de Con calma, fuera del progreso y de las urgencias',
      () {
    final service = FakeAgentTodayService(items: [
      _statement,
      _question,
      {..._question, 'kind': 'bank_unread', 'key': 'bank_unread:job'},
      {..._question, 'kind': 'bank_commission', 'key': 'bank_commission:month'},
      {..._question, 'kind': 'bank_future', 'key': 'bank_future:future'},
    ]);
    final day = AgentToday.fromMap(service.json)!;
    expect(day.of(AgentTodayGroup.bank).map((row) => row.kind), [
      AgentTodayKind.bankClosed,
      AgentTodayKind.bankQuestion,
      AgentTodayKind.bankUnread,
      AgentTodayKind.bankCommission,
    ]);
    expect(day.items, hasLength(4));
    expect(day.of(AgentTodayGroup.calm), isEmpty);
    expect(day.remaining, 0);
    expect(day.urgent, 0);
    final question = day.items[1];
    expect(question.bank['title'], 'TALLER MECÁNICO CENTR');
    expect(question.bank['options'], _question['options']);
    expect(agentTodayLine(question, now: day.readAt).title,
        'Taller Mecánico Centr');
    expect(agentTodayLine(day.items.first, now: day.readAt).title,
        'Banco · 15 al 16 dic');
    expect(AgentTodayGroup.bank.index, AgentTodayGroup.first.index + 1);
  });

  for (final waiting in [false, true]) {
    test('La respuesta confirmada actualiza sólo su cartola, espera $waiting',
        () async {
      final service = FakeAgentTodayService(items: [
        _statement,
        {..._statement, 'key': 'bank_closed:other', 'import_id': 'other'},
        _question,
      ]);
      final controller = AgentTodayController(
          service: service, manual: FakeShopManualService());
      addTearDown(controller.dispose);
      await controller.refresh();
      final item = controller.today!.items.last;
      await controller.bankAnswered(item, {if (waiting) 'until': '2026-12-23'});
      final left = controller.today!.items;
      expect(left, hasLength(2));
      expect(left.first.bank['pending'], waiting ? 1 : 0);
      expect(left.first.bank['closed']['person'], waiting ? 0 : 1);
      expect(left.last.bank['pending'], 1);
      expect(service.marks, isEmpty);
      expect(controller.reads, 1);
      await controller.bankUndone();
      expect(controller.reads, 2);
      expect(controller.today!.items, hasLength(3));
    });
  }

  test('Una lectura en curso no resucita una pregunta respondida', () async {
    final service = FakeAgentTodayService(items: [_question]);
    final controller =
        AgentTodayController(service: service, manual: FakeShopManualService());
    addTearDown(controller.dispose);
    await controller.refresh();
    final row = controller.today!.items.single;
    service.holdLoad = Completer<void>();
    final stale = controller.refresh();
    await controller.bankAnswered(row, {});
    service.items = [];
    service.holdLoad!.complete();
    await stale;
    expect(controller.today!.items, isEmpty);
    expect(service.loads, 3);
  });
}
