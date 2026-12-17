import 'dart:async';

import 'package:vinabike_erp/modules/ai_assistant/models/business_cut.dart';
import 'package:vinabike_erp/modules/ai_assistant/services/business_cut_service.dart';

/// Lo que hay detrás de una barra, inventado. Anota lo que se le pidió y
/// contesta con [answer]; con [hold] espera a que la prueba lo suelte.
class FakeBusinessCutService implements BusinessCutService {
  FakeBusinessCutService(
      {BusinessCut Function(Map<String, Object?> ask)? answer})
      : answer = answer ?? sample;

  BusinessCut Function(Map<String, Object?> ask) answer;
  final List<Map<String, Object?>> asked = <Map<String, Object?>>[];

  /// Lo que falla la próxima vez, una sola vez.
  Object? failure;
  Completer<void>? hold;

  @override
  Future<BusinessCut> read(Map<String, Object?> ask) async {
    asked.add(ask);
    final failing = failure;
    failure = null;
    await hold?.future;
    if (failing != null) throw failing;
    return answer(ask);
  }

  static const List<BusinessCutChoice> tabs = <BusinessCutChoice>[
    BusinessCutChoice(key: 'category', label: 'Categorías'),
    BusinessCutChoice(key: 'day', label: 'Días'),
    BusinessCutChoice(key: 'product', label: 'Productos'),
    BusinessCutChoice(key: 'customer', label: 'Clientes'),
    BusinessCutChoice(key: 'record', label: 'Ventas'),
  ];

  /// Una respuesta con sentido para cualquier cosa que se pida: categorías, o
  /// los documentos si se mira uno por uno.
  static BusinessCut sample(Map<String, Object?> ask) {
    final into = ask['into'] as Map<String, Object?>?;
    final by = into != null ? 'category' : '${ask['by']}';
    final month = '${into?['key']}'.length == 7 ? '${into!['key']}' : null;
    final compared = ask['compare'] != 'none';
    final filters = <BusinessCutFilter>[
      for (final one in ask['filters'] as List)
        BusinessCutFilter(
          by: '${(one as Map)['by']}',
          key: '${one['key']}',
          label: '${one['key']}'.split(' / ').last,
        ),
      if (into != null && month == null)
        BusinessCutFilter(
          by: '${ask['by']}',
          key: '${into['key']}',
          label: '${into['key']}'.split(' / ').last,
        ),
    ];
    return BusinessCut(
      measure: '${ask['measure']}',
      by: by,
      start: month == null ? '${ask['start']}' : '$month-01',
      end: month == null ? '${ask['end']}' : '$month-30',
      today: '2026-10-16',
      compare: '${ask['compare']}',
      previousPeriod: compared ? 'agosto' : null,
      previousTotal: compared ? 640000 : null,
      filters: filters,
      total: 700000,
      measureLabel: ask['measure'] == 'collected' ? 'Cobrado' : 'Vendido',
      byLabel: by == 'category' ? 'por categoría' : 'por $by',
      period: month == null ? 'ago – oct' : 'septiembre',
      unit: 'clp',
      recordUnit: 'clp',
      tabs: into == null ? const <BusinessCutChoice>[] : tabs,
      measures: const <BusinessCutChoice>[
        BusinessCutChoice(key: 'sold', label: 'Vendido'),
        BusinessCutChoice(key: 'collected', label: 'Cobrado'),
      ],
      views: const <BusinessCutChoice>[
        BusinessCutChoice(key: 'month', label: 'por mes'),
        BusinessCutChoice(key: 'category', label: 'por categoría'),
      ],
      periods: const <BusinessCutPeriod>[
        BusinessCutPeriod(
            label: 'Este mes', start: '2026-10-01', end: '2026-10-16'),
        BusinessCutPeriod(
            label: 'Mes pasado', start: '2026-09-01', end: '2026-09-30'),
      ],
      restGroups: by == 'category' ? 2 : 0,
      restValue: by == 'category' ? 50000 : 0,
      rows: by == 'record'
          ? const <BusinessCutRow>[]
          : <BusinessCutRow>[
              BusinessCutRow(
                key: 'Componentes / Transmisión',
                label: 'Repuestos de transmisión',
                value: 350000,
                previous: compared ? 300000 : null,
                opens: true,
              ),
              BusinessCutRow(
                key: 'Servicio / Mantención',
                label: 'Servicios de mantención',
                value: 200000,
                previous: compared ? 240000 : null,
                opens: true,
              ),
              BusinessCutRow(
                key: 'Componentes / Ruedas',
                label: 'Repuestos de ruedas',
                value: 100000,
                previous: compared ? 100000 : null,
                opens: true,
              ),
            ],
      records: by == 'record'
          ? const <BusinessCutRecord>[
              BusinessCutRecord(
                kind: 'sales_invoice',
                id: '11111111-1111-4111-8111-111111111111',
                title: 'FV-0101',
                detail: 'Rita Prueba',
                at: '2026-09-28T17:05',
                value: 45000,
              ),
              BusinessCutRecord(
                kind: 'journal_entry',
                id: '22222222-2222-4222-8222-222222222222',
                title: 'Ajuste de mes',
                at: '2026-09-27',
                value: 12000,
              ),
            ]
          : const <BusinessCutRecord>[],
    );
  }
}
