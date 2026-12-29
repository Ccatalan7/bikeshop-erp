import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/shared/services/screen_opens.dart';

void main() {
  test('la dirección va sin números, sin nombres y sin consulta', () {
    expect(ScreenOpens.screenOf('/taller/pegas'), '/taller/pegas');
    expect(
        ScreenOpens.screenOf(
            '/taller/pegas/d8a75d16-9651-4e21-9365-88efaeda9fac/edit?q=marta'),
        '/taller/pegas/:id/edit');
    expect(ScreenOpens.screenOf('/inventory/products/AE0374'),
        '/inventory/products/:id');
    expect(ScreenOpens.screenOf('/accounting/bank-reconciliation#x'),
        '/accounting/bank-reconciliation');
    expect(ScreenOpens.screenOf('/'), isNull);
    expect(ScreenOpens.screenOf('::no es una dirección::'), isNull);
  });

  test('va junto cada cinco minutos, y si falla no se nota', () {
    fakeAsync((clock) {
      final sent = <Map<String, int>>[];
      final opens = ScreenOpens(
          counts: true,
          send: (map) async {
            sent.add(map);
            if (sent.length == 1) throw Exception('sin red');
          });
      opens
        ..route('/chat')
        ..route('/chat')
        ..panel('quickSale');
      clock.elapse(const Duration(minutes: 4));
      expect(sent, isEmpty);
      clock.elapse(const Duration(minutes: 1));
      expect(sent.single, {'/chat': 2, 'panel:quicksale': 1});
      clock.elapse(const Duration(hours: 1));
      expect(sent, hasLength(1), reason: 'sin abrir nada no se manda nada');
      opens.route('/chat');
      clock.elapse(ScreenOpens.every);
      expect(sent.last, {'/chat': 1});
    });
  });

  test('la app de prueba no cuenta', () {
    fakeAsync((clock) {
      var sent = 0;
      ScreenOpens(send: (_) async => sent++).route('/chat');
      clock.elapse(const Duration(hours: 1));
      expect(sent, 0);
    });
  });
}
