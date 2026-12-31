import 'package:vinabike_erp/shared/models/product.dart';

// Un trabajo inventado para probar su página: la fila como la lee
// `JobGlanceGateway` y el plan como lo contesta `mechanic_job_next_steps_v1`.

final jobPageNow = DateTime.utc(2026, 12, 31, 15);

const _wheel = {
  'id': 'l-rueda',
  'job_bike_id': 'b-1',
  'item_type': 'service',
  'service_product_id': 's-1',
  'product_name': 'Enrayado + centrado',
  'quantity': 1,
  'unit_price': 22000,
  'total_price': 22000,
  'location_key': 'rear',
  'notes': 'Tamaño de rueda: 29" · ¿Retiro de óxido?: Sí · ¿Tubeless?: No',
  'service_configuration_data': {'wheel_size': '29'},
  'created_at': '2026-12-23T18:00:00Z',
};

const _pads = {
  'id': 'l-pastillas',
  'job_bike_id': 'b-1',
  'item_type': 'product',
  'product_id': 'p-1',
  'product_name': 'PASTILLAS DE DISCO RESINA',
  'quantity': 2,
  'unit_price': 8000,
  'total_price': 16000,
  'created_at': '2026-12-23T18:01:00Z',
};

const _hub = {
  'id': 'l-maza',
  'job_bike_id': 'b-1',
  'item_type': 'service',
  'service_product_id': 's-2',
  'product_name': 'Mantención de maza',
  'quantity': 1,
  'unit_price': 13000,
  'total_price': 13000,
  'created_at': '2026-12-23T18:02:00Z',
};

const jobPageBike = {
  'id': 'bici-1',
  'customer_id': 'c-1',
  'brand': 'Oxford',
  'model': 'Orion',
  'color': 'Azul',
  'wheel_size': '29',
  'bike_type': 'mountain_hardtail',
};

Map<String, Object?> jobPageRow({
  List<Map<String, Object?>> lines = const [_wheel, _pads, _hub],
  Map<String, Object?>? bike = jobPageBike,
  bool second = false,
  String? reviewedAt,
  String arrived = '2026-12-23T15:00:00Z',
  String request = 'Rueda trasera descentrada\nFrena poco',
}) =>
    {
      'id': 'j-1',
      'job_number': 'PG-00001',
      'arrival_date': arrived,
      'status_updated_at': '2026-12-30T15:17:00Z',
      'client_request': request,
      'customer': {
        'id': 'c-1',
        'name': 'Camila Prueba',
        'phone': '+56 9 1234 5678',
      },
      'bikes': [
        if (bike != null)
          {
            'id': 'b-1',
            'order_index': 0,
            'work_requested': request,
            'diagnosis_sheet_updated_at': reviewedAt,
            'bike': bike,
          },
        if (second)
          {
            'id': 'b-2',
            'order_index': 1,
            'bike': {
              ...jobPageBike,
              'id': 'bici-2',
              'brand': 'Trek',
              'model': 'Marlin 5',
            },
          },
      ],
      'items': lines,
    };

Map<String, Object?> jobPagePlan({
  String stage = 'taller',
  String? status,
  List<String> steps = const ['finish', 'missing_part', 'pause'],
  double total = 51000,
  double? paid,
  List<Map<String, Object?>> missing = const [],
  Map<String, Object?>? accepted,
  Map<String, Object?> facts = const {},
}) =>
    {
      'job_id': 'j-1',
      'status_id': 'e-1',
      'status_code': status ??
          switch (stage) {
            'para_retirar' => 'FINALIZADO',
            'con_cliente' => 'ESPERANDO_APROBACION',
            _ => 'EN_CURSO',
          },
      'stage': stage,
      'total': total,
      'balance': total - (paid ?? 0),
      'invoice_id': paid == null ? null : 'f-1',
      'can_message': true,
      'steps': [
        for (final step in steps)
          {'code': step, 'target_status_id': 'e-$step', 'target_name': step},
      ],
      'missing': missing,
      'accepted': accepted,
      'facts': {
        'workflow_kind': 'service',
        'intake_kind': 'bike',
        if (paid != null)
          'invoice': {
            'number': 'FV-00001',
            'status': paid >= total ? 'paid' : 'confirmed',
            'total': total,
            'paid': paid,
          },
        ...facts,
      },
    };

Map<String, Object?> jobPageParts(Map<String, Object?> part) => {
      'job_id': 'j-1',
      'parts': [
        {
          'id': 'r-1',
          'name': 'PASTILLAS DE DISCO RESINA',
          'short': 'pastillas',
          'since': '2026-12-28T15:00:00Z',
          'product': {'id': 'p-1'},
          ...part,
        },
      ],
    };

Product jobPageProduct(
  String id, {
  String? name,
  double price = 9000,
  int stock = 4,
  bool isService = false,
  bool isActive = true,
}) =>
    Product(
      id: id,
      name: name ?? id,
      sku: 'SKU-$id',
      price: price,
      cost: price / 2,
      stockQuantity: stock,
      category: ProductCategory.parts,
      createdAt: jobPageNow,
      updatedAt: jobPageNow,
      productType: isService ? ProductType.service : ProductType.product,
      isActive: isActive,
    );
