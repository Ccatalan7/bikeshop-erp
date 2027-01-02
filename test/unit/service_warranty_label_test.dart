import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/models/bikeshop_models.dart';
import 'package:vinabike_erp/modules/bikeshop/models/service_warranty_label.dart';

MechanicJobServiceWarranty _warranty(
  String state, {
  int? days,
  String? expires,
  String? parts,
}) =>
    MechanicJobServiceWarranty.fromJson({
      'job_id': 'trabajo',
      'warranty_state': state,
      'warranty_days_remaining': days,
      'warranty_expires_at': expires,
      'parts_warranty_open_until': parts,
    });

void main() {
  test('sin entrega no hay nada que decir', () {
    expect(serviceWarrantyRowText(null), isNull);
    expect(serviceWarrantyRowText(_warranty('not_started')), isNull);
  });

  test('mientras corre la del trabajo, dice los días que quedan', () {
    final running =
        _warranty('active', days: 12, parts: '2027-06-10T15:00:00Z');
    expect(serviceWarrantyRowText(running), 'Garantía 12d');
    expect(serviceWarrantyRowText(_warranty('active', days: 0)),
        'Garantía vence hoy');
    expect(running.coversSomething, isTrue);
  });

  test('vencida la del trabajo, el repuesto sigue cubierto hasta su fecha', () {
    final parts = _warranty('expired',
        days: 0,
        expires: '2026-12-08T15:00:00Z',
        parts: '2027-01-24T15:00:00Z');
    expect(serviceWarrantyRowText(parts), 'Repuestos hasta 24/01');
    expect(parts.coversSomething, isTrue);
  });

  test('sin repuestos, o con ese plazo también vencido, venció', () {
    final over = _warranty('expired', days: 0, expires: '2026-12-08T15:00:00Z');
    expect(serviceWarrantyRowText(over), 'Venció 08/12');
    expect(over.coversSomething, isFalse);
  });
}
