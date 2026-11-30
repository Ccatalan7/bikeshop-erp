import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vinabike_erp/modules/bikeshop/config/workshop_compatibility.dart';
import 'package:vinabike_erp/modules/bikeshop/services/part_bike_fact_change.dart';

/// La compatibilidad del taller está apagada (dueño, 2026-11-30: «no más
/// chequeo de compatibilidad por ahora»). El buscador de un trabajo escondía
/// repuestos que el motor juzgaba incompatibles y la línea decía si la pieza
/// calzaba; el servidor apaga lo suyo con
/// `workshop_compatibility_checks_enabled()`.
void main() {
  test('el interruptor del taller está apagado', () {
    expect(kWorkshopCompatibilityChecks, isFalse);
  });

  test('sólo los juicios de compatibilidad se apagan, no la ficha', () {
    const verdicts = {
      PartBikeFactChangeStatus.fits,
      PartBikeFactChangeStatus.pending,
      PartBikeFactChangeStatus.incompatible,
      PartBikeFactChangeStatus.caution,
    };
    for (final status in PartBikeFactChangeStatus.values) {
      expect(
        status.isCompatibilityVerdict,
        verdicts.contains(status),
        reason: status.name,
      );
    }
  });

  test('el buscador del trabajo no recibe el motor', () {
    final form = File('lib/modules/bikeshop/pages/mechanic_job_form_page.dart')
        .readAsStringSync();
    final key = form.substring(
      form.indexOf('Object? get _partCompatibilityContextKey {'),
      form.indexOf('final currentTab = _currentBikeTab;',
          form.indexOf('Object? get _partCompatibilityContextKey {')),
    );
    expect(key, contains('if (!kWorkshopCompatibilityChecks) return null;'));

    final tasks = File('lib/modules/bikeshop/widgets/tasks_tab_view.dart')
        .readAsStringSync();
    final tasksKey = tasks.substring(
      tasks.indexOf('Object? get _compatibilityContextKey {'),
      tasks.indexOf('final bike = _compatibilityBike;',
          tasks.indexOf('Object? get _compatibilityContextKey {')),
    );
    expect(
        tasksKey, contains('if (!kWorkshopCompatibilityChecks) return null;'));
  });

  test('la línea no dice si la pieza calza', () {
    final form = File('lib/modules/bikeshop/pages/mechanic_job_form_page.dart')
        .readAsStringSync();
    final loop = form.indexOf(
        'for (final (changeIndex, partChange) in partChanges.indexed)');
    expect(loop, isNonNegative);
    final guard = form.substring(loop, form.indexOf('touchable(', loop));
    expect(guard, contains('kWorkshopCompatibilityChecks ||'));
    expect(guard, contains('!partChange.status.isCompatibilityVerdict'));
    // El filtro va antes de anotar la etiqueta: un juicio escondido no tapa
    // un cambio con la misma etiqueta.
    expect(
      guard.indexOf('isCompatibilityVerdict'),
      lessThan(guard.indexOf('shownLabels.add(partChange.label)')),
    );
  });
}
