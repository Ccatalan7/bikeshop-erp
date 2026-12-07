import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_line_approvals.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_line_stock.dart';

// B3.4: lo que dice el stock de cada repuesto del trabajo, sobre lo que
// devuelve mechanic_job_line_stock_v1. Es una lectura: avisa, nunca frena.

JobLineStock _stock({
  double quantity = 1,
  double onHand = 6,
  double otherJobs = 0,
  List<String> numbers = const [],
  double online = 0,
  bool? jobHolds,
}) =>
    JobLineStock.fromMap({
      'item_id': 'i1',
      'product_id': 'p1',
      'quantity': quantity,
      'on_hand': onHand,
      'other_jobs_quantity': otherJobs,
      'other_job_numbers': numbers,
      'online_reserved': online,
      'available': onHand - otherJobs - online,
      if (jobHolds != null) 'job_holds': jobHolds,
    })!;

void main() {
  test('una línea que aparta y tiene stock: queda apartada', () {
    final label = jobLineStockLabel(_stock(), held: true);
    expect(label?.label, 'Apartado · stock 6');
    expect(label?.warning, isFalse);
  });

  test('con stock y sin apartar, no dice nada', () {
    expect(jobLineStockLabel(_stock(), held: false), isNull);
  });

  test('sin stock, lo avisa siempre', () {
    final label = jobLineStockLabel(_stock(onHand: 0), held: false);
    expect(label?.label, 'Sin stock');
    expect(label?.warning, isTrue);
    expect(
        jobLineStockLabel(_stock(onHand: -4), held: true)?.label, 'Sin stock');
  });

  test('compartida con otro trabajo, dice con cuál', () {
    final label = jobLineStockLabel(
      _stock(onHand: 1, otherJobs: 1, numbers: ['PG-00744']),
      held: true,
    );
    expect(label?.label, 'Stock 1 · también en PG-00744');
    expect(label?.warning, isTrue);
  });

  test('con más de dos trabajos, dice dos y cuántos más', () {
    final label = jobLineStockLabel(
      _stock(
        onHand: 2,
        otherJobs: 3,
        numbers: ['PG-00740', 'PG-00744', 'PG-00747'],
      ),
      held: false,
    );
    expect(label?.label, 'Stock 2 · también en PG-00740, PG-00744 +1');
  });

  test('un pedido web también la pide', () {
    final label = jobLineStockLabel(_stock(onHand: 1, online: 1), held: true);
    expect(label?.label, 'Stock 1 · pedido web');
  });

  test('no alcanza para la cantidad: dice cuántas faltan', () {
    expect(
      jobLineStockLabel(_stock(quantity: 2, onHand: 1), held: true)?.label,
      'Stock 1 · falta 1',
    );
    expect(
      jobLineStockLabel(_stock(quantity: 4, onHand: 1), held: true)?.label,
      'Stock 1 · faltan 3',
    );
  });

  group('qué línea aparta su repuesto', () {
    test('la aprobada, siempre', () {
      expect(
        jobLineHoldsStock(
            _stock(jobHolds: false), JobLineApprovalStatus.approved),
        isTrue,
      );
    });

    test('una sin aprobación de por medio, si el trabajo sigue adelante', () {
      // Un servicio, o un presupuesto que ya está en el taller sin el sí.
      expect(
        jobLineHoldsStock(_stock(jobHolds: true), JobLineApprovalStatus.none),
        isTrue,
      );
      // Un presupuesto pendiente en recepción todavía no pide nada.
      expect(
        jobLineHoldsStock(_stock(jobHolds: false), JobLineApprovalStatus.none),
        isFalse,
      );
    });

    test('una por aprobar o cambiada después del sí, todavía no', () {
      for (final status in [
        JobLineApprovalStatus.pending,
        JobLineApprovalStatus.changed,
      ]) {
        expect(jobLineHoldsStock(_stock(jobHolds: true), status), isFalse,
            reason: status.name);
      }
    });

    test('sin el dato (una base vieja), no aparta por su cuenta', () {
      expect(_stock().jobHolds, isFalse);
    });
  });

  test('una fila sin línea no se lee', () {
    expect(JobLineStock.fromMap({'quantity': 1}), isNull);
    expect(JobLineStock.fromMap('no es un mapa'), isNull);
  });
}
