import 'package:flutter/foundation.dart';
import 'package:vinabike_erp/modules/hr/models/wages_sheet.dart';
import 'package:vinabike_erp/modules/hr/services/wages_sheet_service.dart';

/// Contesta como `wages_*_v1` (20261231126000): anota, cambia de versión y
/// deshace. Las personas y los montos son inventados.
class FakeWagesSheetService extends WagesSheetService {
  FakeWagesSheetService(this.weeks);

  /// Cada nómina por su id. Sin ella, esta base no la sabe leer.
  final Map<String, Map<String, Object?>> weeks;

  /// Los problemas de los próximos envíos, en orden. Nulo es que llegó.
  final List<WagesProblem?> failures = [];

  /// `llave · persona monto día`, uno por persona.
  final List<String> noted = [];
  final List<String> undone = [];

  /// Lo que cambia en la lista cuando se anota o se deshace.
  VoidCallback? onNoted;
  VoidCallback? onUndone;

  final Map<String, (String, Map<String, Object?>)> _before = {};

  @override
  Future<WagesSheet?> load(String voucherId) async =>
      WagesSheet.fromMap(weeks[voucherId]);

  @override
  Future<WagesReceipt> note({
    required String operationKey,
    required WagesSheet sheet,
    required Map<WagesPerson, DateTime> people,
  }) async {
    for (final MapEntry(key: person, value: day) in people.entries) {
      noted.add('$operationKey · ${person.name} ${person.toPay} '
          '${day.toIso8601String().substring(0, 10)}');
    }
    _fail();
    final week = weeks[sheet.id]!;
    _before[operationKey] = (sheet.id, week);
    final lines = {for (final person in people.keys) person.line};
    weeks[sheet.id] = {
      ...week,
      'version': sheet.version + 2,
      'people': [
        for (final person in (week['people']! as List).cast<Map>())
          {
            ...person.cast<String, Object?>(),
            if (lines.contains(person['line'])) ...{'due': 0, 'to_pay': 0},
          },
      ],
    };
    onNoted?.call();
    return WagesReceipt(
      key: operationKey,
      amount: people.keys.fold(0, (sum, person) => sum + person.toPay),
      people: people.length,
      left: WagesSheet.fromMap(weeks[sheet.id])!.toPay,
    );
  }

  @override
  Future<void> undo(String operationKey) async {
    undone.add(operationKey);
    _fail();
    final (id, week) = _before.remove(operationKey)!;
    weeks[id] = {...week, 'version': (weeks[id]!['version']! as int) + 1};
    onUndone?.call();
  }

  void _fail() {
    final problem = failures.isEmpty ? null : failures.removeAt(0);
    if (problem != null) throw WagesException(problem);
  }
}
