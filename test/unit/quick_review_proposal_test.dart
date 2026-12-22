import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/quick_review_sheet.dart';
import 'package:vinabike_erp/modules/bikeshop/services/quick_review_service.dart';

ReviewProposalItem _item(String key, String side,
        {String? service, String? reason, QuickReviewSheet? sheet}) =>
    ReviewProposalItem({
      'slot': '$key:$side',
      'key': key,
      'side': side,
      'service_name': service,
      'reason': reason,
    }, sheet ?? QuickReviewSheet({}));

void main() {
  test('El servicio del catálogo se dice con su lado', () {
    expect(_item('brake:brakes', 'rear', service: 'Regulación de frenos').name,
        'Regulación de freno trasero');
    expect(
        _item('wheel:truing', 'front', service: 'Centrado de rueda (c/u)').name,
        'Centrado de rueda delantera');
    expect(_item('bearing:hubs', 'rear', service: 'Mantención de maza').name,
        'Mantención de maza trasera');
    expect(_item('brake:brakes', 'front', service: 'Servicio A').name,
        'Servicio A · adelante');
    expect(
        _item('cables:shifting', 'none', service: 'Regulación de cambios').name,
        'Regulación de cambios');
  });

  test('Sin servicio elegido se nombra el trabajo, no la razón', () {
    expect(_item('chain:chain', 'none', reason: 'Muy gastada').name,
        'Cambio de cadena');
    expect(_item('brake:brakes', 'rear').name, 'Servicio de freno trasero');
    expect(_item('wheel:truing', 'front').name, 'Servicio de rueda delantera');
  });

  test('El detalle trae todo lo marcado con las palabras de la revisión', () {
    final sheet = QuickReviewSheet({})
        .toggle('brake', 'low_power', 'rear')
        .toggle('brake', 'rubbing', 'rear')
        .toggle('chain', 'm75');
    expect(
        _item('brake:brakes', 'rear', reason: 'Frena poco', sheet: sheet)
            .detail,
        'Frena poco · Roza');
    expect(
        _item('chain:chain', 'none', reason: 'Muy gastada', sheet: sheet)
            .detail,
        'Medición · 0,75');
    // Lo que sólo ofrece Diagnóstico por sistema conserva su razón.
    expect(
        _item('brake:brakes', 'front',
                reason: 'Palanca esponjosa', sheet: sheet)
            .detail,
        'Palanca esponjosa');
  });

  test('Los días van por la fecha del taller, no por horas ni por el equipo',
      () {
    final late = DateTime.parse('2026-12-20T23:30:00-03:00');
    expect(
        quickReviewDays(late, DateTime.parse('2026-12-20T23:50:00-03:00')), 0);
    expect(
        quickReviewDays(late, DateTime.parse('2026-12-21T00:10:00-03:00')), 1);
    expect(
        quickReviewDays(late, DateTime.parse('2026-12-22T09:00:00-03:00')), 2);
    // El cambio de hora de abril deja un día de 25 horas.
    expect(
        quickReviewDays(DateTime.parse('2026-04-04T12:00:00-03:00'),
            DateTime.parse('2026-04-06T08:00:00-04:00')),
        2);
  });
}
