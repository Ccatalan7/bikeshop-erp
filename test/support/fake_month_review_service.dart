import 'dart:async';

import 'package:vinabike_erp/modules/accounting/models/month_review.dart';
import 'package:vinabike_erp/modules/accounting/services/month_review_service.dart';

/// Los meses de una prueba: lo que devuelve la base, y lo que se le mandó.
class FakeMonthReviewService extends MonthReviewService {
  FakeMonthReviewService();

  /// Los meses abiertos, por su código.
  final Map<String, Map<String, Object?>> details = monthDetailsRaw();

  List<Object?> months = monthMarksRaw();

  /// Los errores de las próximas lecturas y envíos, en orden. Nulo es que llegó.
  final List<Object?> loadFailures = [];
  final List<Object?> acceptFailures = [];
  final List<String?> asked = [];
  final List<String> accepted = [];

  /// Para mirar la página mientras un mes viene en camino.
  Completer<void>? gate;

  @override
  Future<MonthReview> load({DateTime? month}) async {
    final code = month == null ? null : monthCode(month);
    asked.add(code);
    final failure = loadFailures.isEmpty ? null : loadFailures.removeAt(0);
    await gate?.future;
    if (failure != null) throw failure;
    return MonthReview.fromMap({
      'today': '2026-12-17',
      'months': months,
      if (months.isNotEmpty) 'month': details[code ?? '2026-11'],
    })!;
  }

  @override
  Future<void> accept(DateTime month) async {
    accepted.add(monthCode(month));
    final failure = acceptFailures.isEmpty ? null : acceptFailures.removeAt(0);
    if (failure != null) throw failure;
    details[monthCode(month)]!
      ..['changes'] = <Object?>[]
      ..['later'] = <Object?>[];
  }
}

/// Un taller inventado, el jueves 17 de diciembre de 2026.
List<Object?> monthMarksRaw() => [
      {'month': '2026-08', 'result': -245000},
      {'month': '2026-09', 'result': -45000},
      {'month': '2026-10', 'result': 236000, 'estimated': true},
      {'month': '2026-11', 'result': 170000},
      {'month': '2026-12', 'result': -20000, 'partial': true},
    ];

Map<String, Map<String, Object?>> monthDetailsRaw() => {
      '2026-09': {
        'month': '2026-09',
        'through': '2026-09-30',
        'result': -45000,
        'before': -245000,
        'previous': '2026-08',
        'parts': [
          {'key': 'sales', 'value': 500000, 'before': 400000},
          {'key': 'goods', 'value': 145000, 'before': 245000},
          {'key': 'wages', 'value': 300000, 'before': 300000},
          {'key': 'rent', 'value': 100000, 'before': 100000},
          {'key': 'other', 'value': 0, 'before': 0},
        ],
        'checks': <Object?>[],
        'closed_at': '2026-10-05T10:09:00Z',
        'changes': <Object?>[],
        'later': <Object?>[],
      },
      '2026-11': {
        'month': '2026-11',
        'through': '2026-11-30',
        'result': 170000,
        'before': 236000,
        'previous': '2026-10',
        'parts': [
          {
            'key': 'sales',
            'value': 800000,
            'before': 881000,
            'rows': [
              {
                'key': 'Componentes',
                'label': 'Repuestos',
                'value': 500000,
                'before': 600000,
              },
              {
                'key': 'Servicio',
                'label': 'Servicios',
                'value': 300000,
                'before': 300000,
              },
              {
                'key': 'card_vat',
                'label': 'IVA de ventas con tarjeta',
                'value': 0,
                'before': -19000,
              },
            ],
          },
          {
            'key': 'goods',
            'value': 250000,
            'before': 252000,
            'rows': [
              {
                'key': 'Componentes',
                'label': 'Repuestos',
                'value': 250000,
                'before': 252000,
              },
            ],
          },
          {
            'key': 'wages',
            'value': 250000,
            'before': 200000,
            'rows': [
              {
                'key': 'p1',
                'label': 'Mecánica Prueba',
                'value': 150000,
                'before': 200000,
              },
              {
                'key': 'p2',
                'label': 'Mesón Prueba',
                'value': 100000,
                'before': 0,
              },
            ],
          },
          {'key': 'rent', 'value': 110000, 'before': 110000},
          {
            'key': 'other',
            'value': 20000,
            'before': 83000,
            'rows': [
              {
                'key': 'a1',
                'label': 'Internet',
                'value': 20000,
                'before': 20000,
              },
              {
                'key': 'a2',
                'label': 'Honorarios',
                'value': 0,
                'before': 63000,
              },
            ],
          },
        ],
        'warehouse': -34000,
        'warehouse_rows': [
          {'key': 'short', 'label': 'Faltó al contar', 'value': -36000},
          {'key': 'over', 'label': 'Sobró al contar', 'value': 2000},
        ],
        'checks': [
          {
            'key': 'bank',
            'state': 'look',
            'count': 2,
            'amount': 65000,
            'on': '2026-11-10',
            'rows': [
              {
                'title': 'TRASPASO A: Prueba',
                'on': '2026-11-10',
                'amount': -59000,
              },
              {'title': 'ABONO', 'on': '2026-11-20', 'amount': 6000},
            ],
          },
          {'key': 'cash', 'state': 'look', 'amount': 15000},
          {
            'key': 'bill',
            'state': 'wait',
            'bill': 'vat:2026-11',
            'title': 'IVA de noviembre',
            'amount': 100000,
            'on': '2026-12-20',
          },
          {
            'key': 'owed',
            'state': 'look',
            'count': 1,
            'amount': 44000,
            'rows': [
              {
                'id': 'f1',
                'title': 'Cliente Prueba',
                'number': 'FV-1',
                'on': '2026-11-15',
                'amount': 44000,
              },
            ],
          },
          {'key': 'algo_nuevo', 'state': 'look'},
        ],
        'closed_at': '2026-12-04T10:09:00Z',
        'changes': [
          {'key': 'other', 'was': 8000, 'now': 20000},
          {'key': 'sales', 'was': 795000, 'now': 800000},
        ],
        'later': [
          {
            'kind': 'expense',
            'id': 'g1',
            'title': 'Ferretería Prueba',
            'on': '2026-11-05',
            'amount': -12000,
          },
          {
            'kind': 'journal_entry',
            'id': 'j1',
            'title': 'Venta que faltaba',
            'on': '2026-11-25',
            'amount': 5000,
          },
        ],
      },
      '2026-12': {
        'month': '2026-12',
        'through': '2026-12-17',
        'partial': true,
        'result': -20000,
        'parts': [
          {'key': 'sales', 'value': 300000},
          {'key': 'goods', 'value': 100000},
          {'key': 'wages', 'value': 160000, 'estimated': true},
          {'key': 'rent', 'value': 60000},
          {'key': 'other', 'value': 0},
        ],
        'checks': [
          {'key': 'statement', 'state': 'wait', 'on': '2026-12-10'},
        ],
        'changes': <Object?>[],
        'later': <Object?>[],
      },
    };
