import 'package:flutter/foundation.dart';

import '../../../shared/services/list_pager.dart';
import '../../../shared/utils/row_search.dart';
import '../../../shared/utils/shop_time.dart';
import '../../purchases/models/stock_need_copy.dart' show stockProductName;

/// Lo que se le pide a `expenses_page_v1`.
@immutable
class ExpensePageQuery {
  const ExpensePageQuery({
    this.search = '',
    this.kind,
    this.from,
    this.to,
    this.owed = false,
  });

  static const size = 60;

  final String search;

  /// El código de una cuenta, [ExpenseKind.salaries] o [ExpenseKind.none].
  final String? kind;
  final DateTime? from;
  final DateTime? to;

  /// Sólo lo que falta pagar.
  final bool owed;

  bool get isFiltered =>
      search.trim().isNotEmpty ||
      kind != null ||
      from != null ||
      to != null ||
      owed;

  static String _day(DateTime day) => day.toIso8601String().substring(0, 10);

  Map<String, dynamic> toJson(int page, {int pageSize = size}) => {
        'page': page,
        'page_size': pageSize,
        'patterns': RowSearch(search).patterns,
        if (kind != null) 'kind': kind,
        if (from != null) 'from': _day(from!),
        if (to != null) 'to': _day(to!),
        if (owed) 'owed': true,
      };
}

/// Un gasto, como sale en la lista.
@immutable
class ExpenseItem {
  const ExpenseItem({
    required this.id,
    required this.number,
    required this.total,
    this.notes,
    this.reference,
    this.detail,
    this.document,
    this.supplier,
    this.kind,
    this.method,
    this.owes = 0,
    this.isVoid = false,
    this.isDraft = false,
  });

  factory ExpenseItem.fromJson(Map<String, dynamic> json) => ExpenseItem(
        id: json['id'] as String,
        number: json['number'] as String? ?? '',
        total: (json['total'] as num? ?? 0).toDouble(),
        notes: json['notes'] as String?,
        reference: json['reference'] as String?,
        detail: json['detail'] as String?,
        document: json['document'] as String?,
        supplier: json['supplier'] as String?,
        kind: json['kind'] as String?,
        method: json['method'] as String?,
        owes: (json['owes'] as num? ?? 0).toDouble(),
        isVoid: json['state'] == 'void',
        isDraft: json['state'] == 'draft',
      );

  final String id;
  final String number;
  final double total;
  final String? notes;
  final String? reference;
  final String? detail;
  final String? document;
  final String? supplier;

  /// En qué se fue: su cuenta, con el nombre que tiene hoy.
  final String? kind;
  final String? method;

  /// Lo que falta pagar.
  final double owes;
  final bool isVoid;
  final bool isDraft;

  // La nómina escribe «Pago de salario: Ana Soto» y a Ana en el proveedor.
  bool get _isSalary =>
      supplier != null && (notes?.startsWith('Pago de salario') ?? false);

  /// Qué fue: lo que alguien escribió y, si no escribió nada, a quién.
  String get what {
    if (_isSalary) return expenseSaid(supplier!);
    for (final said in [notes, reference, detail]) {
      if (said != null) return expenseSaid(said);
    }
    if (supplier != null) return expenseSaid(supplier!);
    return kind ?? number;
  }

  /// A quién se le pagó, si [what] no lo dice ya.
  String? get who {
    if (_isSalary || supplier == null) return null;
    final name = expenseSaid(supplier!);
    return foldSearchText(what).contains(foldSearchText(name)) ? null : name;
  }
}

/// El día de un gasto, como lo cuentan la lista y el libro
/// (`accounting_day_internal`): la medianoche UTC es un día escrito a secas, y
/// cualquier otra hora se mira en el reloj del taller.
DateTime expenseDayOf(DateTime issued) {
  final utc = issued.toUtc();
  final isPlainDay = utc == DateTime.utc(utc.year, utc.month, utc.day);
  final day = isPlainDay ? utc : shopTime(issued);
  return DateTime(day.year, day.month, day.day);
}

/// Lo que alguien escribió, en una línea y sin gritar: «+DESOXIDANTE+CEPILLO»
/// es «Desoxidante + Cepillo».
String expenseSaid(String text) {
  final lines = [
    for (final line in text.split('\n'))
      line
          .replaceAll('+', ' + ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .replaceFirst(RegExp(r'^[\s+]+'), '')
          .trim(),
  ].where((line) => line.isNotEmpty);
  return stockProductName(lines.join(' · '))
      // El nombre que «Gastos Rápidos» le ponía al flete de una compra.
      .replaceFirst(RegExp(r'^Entrega / transporte\b'), 'Flete');
}

/// Una línea de la lista: un gasto, o los sueldos que se pagaron el mismo día.
@immutable
class ExpenseRow {
  const ExpenseRow({
    required this.key,
    required this.day,
    required this.total,
    required this.items,
    this.opensMonth = false,
    this.closesMonth = false,
  });

  factory ExpenseRow.fromJson(Map<String, dynamic> json) => ExpenseRow(
        key: json['key'] as String,
        day: DateTime.parse(json['day'] as String),
        total: (json['total'] as num).toDouble(),
        opensMonth: json['opens'] == true,
        closesMonth: json['closes'] == true,
        items: [
          for (final item in json['items'] as List)
            ExpenseItem.fromJson(Map<String, dynamic>.from(item as Map)),
        ],
      );

  final String key;
  final DateTime day;
  final double total;
  final List<ExpenseItem> items;

  /// La primera y la última de su mes.
  final bool opensMonth;
  final bool closesMonth;

  bool get isGroup => items.length > 1;

  DateTime get month => DateTime(day.year, day.month);

  /// «Ana, Beto y Carla», por su nombre de pila; `null` si no dice de quién.
  String? get names {
    final people = {
      for (final item in items)
        if (item.supplier case final name?) expenseSaid(name).split(' ').first,
    }.toList();
    return switch (people.length) {
      0 => null,
      1 => people.single,
      _ => '${people.take(people.length - 1).join(', ')} y ${people.last}',
    };
  }

  /// Con qué se pagó; `null` si fue de más de una manera.
  String? get method {
    final methods = {for (final item in items) item.method};
    return methods.length == 1 ? methods.single : null;
  }
}

@immutable
class ExpenseMonth {
  const ExpenseMonth({
    required this.month,
    required this.count,
    this.total,
    this.byNow,
  });

  factory ExpenseMonth.fromJson(Map<String, dynamic> json) => ExpenseMonth(
        month: DateTime.parse(json['month'] as String),
        count: json['count'] as int,
        total: (json['total'] as num?)?.toDouble(),
        byNow: (json['by_now'] as num?)?.toDouble(),
      );

  final DateTime month;
  final int count;

  /// Sólo para quien lleva la contabilidad.
  final double? total;

  /// Del mes anterior: cuánto iba a esta altura.
  final double? byNow;
}

/// En qué se fue la plata: una cuenta, o todos los sueldos juntos.
@immutable
class ExpenseKind {
  const ExpenseKind({
    required this.id,
    required this.name,
    required this.count,
    this.total,
  });

  static const salaries = 'sueldos';
  static const none = 'none';

  factory ExpenseKind.fromJson(Map<String, dynamic> json) => ExpenseKind(
        id: json['id'] as String,
        name: json['name'] as String? ?? 'Sin categoría',
        count: json['count'] as int,
        total: (json['total'] as num?)?.toDouble(),
      );

  /// El código de la cuenta, [salaries] o [none].
  final String id;
  final String name;
  final int count;
  final double? total;
}

/// Una página de Gastos con sus cifras (`expenses_page_v1`).
class ExpensePage implements ListBlock<ExpenseRow> {
  const ExpensePage({
    required this.page,
    required this.total,
    required this.rows,
    required this.today,
    required this.keepsTheBooks,
    required this.all,
    required this.count,
    this.sum,
    this.owedCount = 0,
    this.owedTotal = 0,
    this.months = const [],
    this.kinds = const [],
  });

  factory ExpensePage.fromJson(Map<String, dynamic> json) {
    List<T> read<T>(String key, T Function(Map<String, dynamic>) one) => [
          for (final value in json[key] as List)
            one(Map<String, dynamic>.from(value as Map)),
        ];
    final owed = json['owed'] as Map?;
    return ExpensePage(
      page: json['page'] as int,
      total: json['total'] as int,
      rows: read('rows', ExpenseRow.fromJson),
      today: DateTime.parse(json['today'] as String),
      keepsTheBooks: json['books'] == true,
      all: json['all'] as int,
      count: json['count'] as int,
      sum: (json['sum'] as num?)?.toDouble(),
      owedCount: owed?['count'] as int? ?? 0,
      owedTotal: (owed?['total'] as num? ?? 0).toDouble(),
      months: read('months', ExpenseMonth.fromJson),
      kinds: read('kinds', ExpenseKind.fromJson),
    );
  }

  @override
  final int page;

  /// Las líneas que calzan: los sueldos de un día son una.
  @override
  final int total;
  @override
  final List<ExpenseRow> rows;

  /// El día del taller.
  final DateTime today;

  /// Quien no lleva la contabilidad ve sus gastos sin totales: sumarlos diría
  /// otra cosa.
  final bool keepsTheBooks;

  /// Todos los gastos, y los que calzan con lo que se pidió.
  final int all;
  final int count;
  final double? sum;
  final int owedCount;
  final double owedTotal;
  final List<ExpenseMonth> months;
  final List<ExpenseKind> kinds;

  ExpenseMonth? monthOf(DateTime day) => months
      .where((m) => m.month.year == day.year && m.month.month == day.month)
      .firstOrNull;
}
