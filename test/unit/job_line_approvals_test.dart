import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/services/job_line_approvals.dart';

void main() {
  // Lo que devuelve mechanic_job_line_approvals_v1 para un trabajo aprobado
  // en el mesón con cadena y pastillas, al que después se le agregó el eje,
  // se le subió la cantidad de pastillas y se le quitó un cable; el cliente
  // no aceptó la cámara.
  final rows = <Map<String, dynamic>>[
    {
      'item_id': 'cadena',
      'state': 'approved',
      'product_name': 'Cadena KMC 8v',
      'quantity': 1,
      'unit_price': 16000,
      'total_price': 16000,
      'approved_quantity': 1,
      'approved_unit_price': 16000,
      'approved_total_price': 16000,
      'approved_product_id': 'p-cadena',
      'approval_id': 'a1',
      'basis': 'snapshot',
    },
    {
      'item_id': 'pastillas',
      'state': 'changed',
      'product_name': 'Pastillas freno disco',
      'quantity': '2',
      'unit_price': '12000',
      'total_price': '24000',
      'approved_quantity': '1',
      'approved_unit_price': '12000',
      'approved_total_price': '12000',
      'approved_product_id': 'p-pastillas',
      'approval_id': 'a1',
      'basis': 'snapshot',
    },
    {
      'item_id': 'eje',
      'state': 'pending',
      'product_name': 'Eje trasero',
      'quantity': 1,
      'unit_price': 12000,
      'total_price': 12000,
      'approval_id': 'a1',
      'basis': 'snapshot',
    },
    {
      'item_id': 'cable',
      'state': 'removed',
      'product_name': 'Cable de cambio',
      'approved_quantity': 1,
      'approved_unit_price': 3000,
      'approved_total_price': 3000,
      'approval_id': 'a1',
      'basis': 'snapshot',
    },
    {
      'item_id': 'camara',
      'state': 'declined',
      'product_name': 'Cámara 29',
      'quantity': 1,
      'unit_price': 7000,
      'total_price': 7000,
      'approval_id': 'a1',
      'declined_id': 'd1',
      // Lunes 07-12 a las 10:32 en el taller (13:32 UTC).
      'declined_at': '2026-12-07T13:32:00Z',
      'note': 'La cambia después',
    },
  ];

  group('JobLineApprovals', () {
    final approvals = JobLineApprovals.fromRows(rows);

    test('separa las líneas, lo quitado y lo que no aceptó', () {
      expect(approvals.lines.keys, ['cadena', 'pastillas', 'eje']);
      expect(approvals.removed.single.productName, 'Cable de cambio');
      expect(approvals.declined.single.declinedId, 'd1');
      expect(approvals.declined.single.note, 'La cambia después');
    });

    test('una línea en la foto se compara con lo que está escrito', () {
      // La cadena tal como se aprobó.
      expect(
        approvals.statusOf(
          itemId: 'cadena',
          quantity: 1,
          unitPrice: 16000,
          productId: 'p-cadena',
          hasApproval: true,
        ),
        JobLineApprovalStatus.approved,
      );
      // Al escribir 2, queda por aprobar antes de guardar.
      expect(
        approvals.statusOf(
          itemId: 'cadena',
          quantity: 2,
          unitPrice: 16000,
          productId: 'p-cadena',
          hasApproval: true,
        ),
        JobLineApprovalStatus.changed,
      );
      // Otro artículo con el mismo precio también cambió.
      expect(
        approvals.statusOf(
          itemId: 'cadena',
          quantity: 1,
          unitPrice: 16000,
          productId: 'p-otra-cadena',
          hasApproval: true,
        ),
        JobLineApprovalStatus.changed,
      );
      // Las pastillas vuelven a lo aprobado y dejan de esperar el sí.
      expect(
        approvals.statusOf(
          itemId: 'pastillas',
          quantity: 1,
          unitPrice: 12000,
          productId: 'p-pastillas',
          hasApproval: true,
        ),
        JobLineApprovalStatus.approved,
      );
    });

    test('lo que entró después del sí, y lo recién agregado, esperan el sí',
        () {
      expect(
        approvals.statusOf(
          itemId: 'eje',
          quantity: 1,
          unitPrice: 12000,
          productId: null,
          hasApproval: true,
        ),
        JobLineApprovalStatus.pending,
      );
      expect(
        approvals.statusOf(
          itemId: 'sin-guardar',
          quantity: 1,
          unitPrice: 5000,
          productId: null,
          hasApproval: true,
        ),
        JobLineApprovalStatus.pending,
      );
    });

    test('sin aprobación vigente, ninguna línea dice nada', () {
      expect(
        approvals.statusOf(
          itemId: 'eje',
          quantity: 1,
          unitPrice: 12000,
          productId: null,
          hasApproval: false,
        ),
        JobLineApprovalStatus.none,
      );
    });

    test('sin foto (un relleno), manda lo que dijo la base', () {
      final byTime = JobLineApprovals.fromRows([
        {
          'item_id': 'purga',
          'state': 'approved',
          'product_name': 'Purga de frenos',
          'quantity': 1,
          'unit_price': 15000,
          'total_price': 15000,
          'approval_id': 'a2',
          'basis': 'time',
        },
      ]);
      expect(
        byTime.statusOf(
          itemId: 'purga',
          quantity: 3,
          unitPrice: 15000,
          productId: null,
          hasApproval: true,
        ),
        JobLineApprovalStatus.approved,
      );
    });

    test('una fila sin línea no se lee', () {
      final empty = JobLineApprovals.fromRows([
        {'state': 'pending'},
        'no es un mapa',
      ]);
      expect(empty.lines, isEmpty);
      expect(empty.declined, isEmpty);
    });
  });

  group('lo que se dice', () {
    final approvals = JobLineApprovals.fromRows(rows);

    test('la ficha: por aprobar, y lo aprobado si cambió', () {
      expect(
        jobLineApprovalChipLabel(JobLineApprovalStatus.pending),
        'Por aprobar',
      );
      expect(
        jobLineApprovalChipLabel(
          JobLineApprovalStatus.changed,
          line: approvals.lines['pastillas'],
        ),
        'Por aprobar · aprobado \$12.000',
      );
      expect(
        jobLineApprovalChipLabel(
          JobLineApprovalStatus.changed,
          line: approvals.lines['pastillas'],
          settled: true,
        ),
        'Sin aprobar · aprobado \$12.000',
      );
      expect(jobLineApprovalChipLabel(JobLineApprovalStatus.approved), isNull);
      expect(jobLineApprovalChipLabel(JobLineApprovalStatus.none), isNull);
    });

    test(
        'lo que no aceptó dice cantidad, precio y cuándo, en la hora del taller',
        () {
      expect(
        jobDeclinedLineDetail(approvals.declined.single),
        '1 × \$7.000 · lun 07-12, 10:32',
      );
    });

    test('sólo lo por aprobar espera el sí', () {
      expect(JobLineApprovalStatus.pending.awaitsApproval, isTrue);
      expect(JobLineApprovalStatus.changed.awaitsApproval, isTrue);
      expect(JobLineApprovalStatus.approved.awaitsApproval, isFalse);
      expect(JobLineApprovalStatus.declined.awaitsApproval, isFalse);
    });
  });
}
