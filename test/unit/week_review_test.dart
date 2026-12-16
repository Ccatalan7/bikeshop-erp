import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/agent_today.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/agent_today_copy.dart';
import 'package:vinabike_erp/modules/ai_assistant/models/week_review.dart';

/// La semana que terminó, en «Hoy» (20261217010000). Cifras inventadas.
void main() {
  WeekReviewLine line(String key, num now, {num? usual, num? change}) =>
      WeekReviewLine.fromMap(
          {'key': key, 'now': now, 'usual': usual, 'change': change})!;

  test('cada cifra como se escribe acá', () {
    expect(line('collected', 1250000).figure, '\$1.250.000');
    expect(line('web_visits', 1208).figure, '1.208');
    expect(line('arrived', 9, usual: 13).usualFigure, '13');
    expect(line('instagram_followers', 1208, change: 4).changeFigure, '+4');
    expect(line('instagram_followers', 1208, change: -3).changeFigure, '−3');
    expect(line('instagram_followers', 1208, change: 0).changeFigure, 'igual');
  });

  test('lejos de lo normal se dice; cerca, no', () {
    expect(weekGap(line('collected', 300000, usual: 400000)),
        '25 % bajo lo normal');
    expect(weekGap(line('collected', 500000, usual: 400000)),
        '25 % sobre lo normal');
    expect(weekGap(line('collected', 380000, usual: 400000)), isNull);
    expect(weekGap(line('collected', 380000)), isNull,
        reason: 'sin cuatro semanas no hay un normal');
    expect(weekGap(line('web_contacts', 6, usual: 0)), isNull);
  });

  test('con cifras chicas, una o dos de menos no es una baja', () {
    expect(line('arrived', 9, usual: 13).isLow, isTrue);
    expect(line('web_contacts', 6, usual: 8).isLow, isFalse);
    expect(line('arrived', 12, usual: 13).isLow, isFalse);
    expect(line('collected', 300000, usual: 400000).isLow, isTrue);
    expect(line('collected', 300000).isLow, isFalse);
  });

  test('los días, con su feriado y el cambio de mes', () {
    WeekReview week(String from, String to, int holidays) =>
        WeekReview.fromMap({
          'from': from,
          'to': to,
          'holidays': holidays,
          'lines': [
            {'key': 'collected', 'now': 1}
          ],
        })!;
    expect(week('2026-12-07', '2026-12-13', 1).span,
        '7 al 13 de diciembre · un feriado');
    expect(week('2026-11-30', '2026-12-06', 0).span,
        '30 de noviembre al 6 de diciembre');
    expect(week('2026-09-14', '2026-09-20', 2).span,
        '14 al 20 de septiembre · 2 feriados');
  });

  test('la fila de «Hoy» dice lo cobrado y cuánto se aleja', () {
    AgentTodayItem item(Object? week) => AgentTodayItem.fromMap({
          'key': 'week:2026-12-07',
          'kind': 'week_review',
          'group': 'calm',
          'audience': 'owner',
          'week': week,
        })!;
    final row = item({
      'from': '2026-12-07',
      'to': '2026-12-13',
      'lines': [
        {
          'key': 'collected',
          'now': 300000,
          'usual': 400000,
          'weeks': [null, 400000, 300000]
        },
        // Una base más nueva puede traer una cifra que esta versión no conoce.
        {'key': 'algo_nuevo', 'now': 3},
        {'key': 'arrived', 'now': null},
      ],
    });
    expect(row.week!.lines.single.weeks, [null, 400000, 300000]);
    final copy = agentTodayLine(row, now: DateTime.utc(2026, 12, 16, 13));
    expect(copy.title, 'La semana pasada');
    expect([for (final fact in copy.facts) fact.text],
        ['\$300.000 cobrado', '25 % bajo lo normal']);
    expect(copy.primary!.action, AgentTodayAction.openHere);
    // Sin cifras no se cae: queda el título.
    expect(agentTodayLine(item(null), now: DateTime.utc(2026, 12, 16)).facts,
        isEmpty);
  });
}
