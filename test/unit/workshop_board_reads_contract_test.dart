import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Lo que el tablero del taller vuelve a leer cuando algo cambia
/// (2026-12-04).
///
/// Medido ese día en producción: un guardado de un trabajo eran 163 pedidos
/// en diez segundos desde el equipo que guardaba (84 de ellos la atención de
/// insumos de los 664 trabajos, pedida doce veces) y, en cada equipo que sólo
/// miraba, el mismo trabajo releído 42 veces en veinte segundos. Dos causas
/// en la app, y una prueba para cada una:
///
/// * cada aviso de la base releía el trabajo entero, sin juntarse con el que
///   ya estaba en camino;
/// * una carga de la tabla que otra más nueva ya había reemplazado seguía
///   leyendo sus acompañantes para botarlos.
void main() {
  final service = File(
    'lib/modules/bikeshop/services/bikeshop_service.dart',
  ).readAsStringSync();
  final page = File(
    'lib/modules/bikeshop/pages/pegas_table_page.dart',
  ).readAsStringSync();

  String body(String source, String from, String to) {
    final start = source.indexOf(from);
    expect(start, isNonNegative, reason: 'no se encontró «$from»');
    final end = source.indexOf(to, start + from.length);
    expect(end, isNonNegative, reason: 'no se encontró «$to» después');
    return source.substring(start, end);
  }

  test('un aviso de un trabajo pide su lectura por la fila, no una aparte', () {
    final onJob = body(
      service,
      'void _handleMechanicJobChange(',
      'Future<bool> _fetchAndUpdateJob(',
    );
    final onInvoice = body(
      service,
      'void _handleSalesInvoiceChange(',
      'bool _recordMatchesLease(',
    );

    for (final handler in [onJob, onInvoice]) {
      expect(handler, contains('_refreshJobOnNotice('));
      expect(
        handler,
        isNot(contains('_fetchAndUpdateJob(')),
        reason: 'Leer el trabajo por cada aviso son tres o cuatro pedidos '
            'por aviso: un guardado manda varios de la misma fila.',
      );
    }
    expect(
      RegExp(r'_fetchAndUpdateJob\(').allMatches(service).length,
      2,
      reason: 'La definición y la lectura por fila: nadie más la llama.',
    );
  });

  test('un aviso de una bici de un trabajo también', () {
    final onJobBike = body(
      service,
      'void _handleMechanicJobBikeChange(',
      'Future<void> _fetchAndUpdateJobBike(',
    );

    expect(onJobBike, contains('_jobBikeRefreshes.request('));
    expect(onJobBike, isNot(contains('_fetchAndUpdateJobBike(')));
  });

  test('un trabajo que ya no se puede leer sale de la lista', () {
    final read = body(
      service,
      'Future<bool> _fetchAndUpdateJob(',
      'void _surgicalUpdateJob(',
    );

    expect(
      read,
      contains('_surgicalRemoveJob(jobId);'),
      reason: 'Archivar un trabajo es un cambio de su fila: quien lo relee '
          'y no lo encuentra lo quita, en vez de dejarlo a la vista hasta '
          'la próxima carga completa.',
    );
  });

  test('una carga reemplazada no lee sus acompañantes', () {
    final load = body(
      page,
      'Future<void> _loadData({',
      'Future<Map<String, WarrantyOutcome>> _loadPendingWarrantyOutcomes()',
    );
    final shared = load.indexOf('_bikeshopService.getAllJobBikes()');
    final companions = load.indexOf('JobPartsService.shared.load()');
    expect(shared, isNonNegative);
    expect(companions, greaterThan(shared));

    expect(
      load.substring(shared, companions),
      contains('if (ticket.isSuperseded) return;'),
      reason: 'Varias cargas esperan la misma lectura de trabajos. Cuando '
          'llega, sólo la más nueva pide las líneas y los repuestos: las '
          'otras eran 7 pedidos cada una para botarlos.',
    );
  });

  test('un guardado de líneas relee lo que escribió antes de volver', () {
    final save = body(
      service,
      'Future<JobLineSaveResult> _jobLineSaveResult(',
      'Future<void> _rereadJobAfterWrite(',
    );

    expect(save, contains('await _afterJobLineWrite(run.command.jobId);'));
    final after = save.substring(
      save.indexOf('Future<void> _afterJobLineWrite(String? jobId) async {'),
    );
    expect(after, contains('_rereadJobAfterWrite(jobId, lease)'));
    expect(after, contains('_rereadJobBikesAfterWrite(jobId, lease)'));
    // Botar las tres listas queda para cuando no se sabe qué trabajo fue.
    final known = after.substring(after.indexOf('await Future.wait(['));
    expect(known, isNot(contains('invalidateJobsCache();')));
    expect(known, isNot(contains('invalidateBikesCache();')));
  });

  test('un guardado no deja publicar a una carga que venía en camino', () {
    final after = body(
      service,
      'Future<void> _afterJobLineWrite(String? jobId) async {',
      'Future<void> _rereadJobAfterWrite(',
    );
    final reread = after.indexOf('await Future.wait([');
    expect(reread, isNonNegative);
    for (final load in ['_jobsLoad', '_bikesLoad', '_jobBikesLoad']) {
      final detach = after.indexOf('$load.detach();');
      expect(detach, isNonNegative, reason: 'falta soltar $load');
      expect(
        detach,
        lessThan(reread),
        reason: 'Una carga completa pedida antes del guardado pudo leer '
            'antes de él: si publica después de la relectura, deja la fila '
            'vieja a la vista.',
      );
    }
  });

  test('lo que cambia una fila de la lista se anota para la carga en camino',
      () {
    // Cada camino que deja una fila más nueva que una carga completa en
    // camino la anota; al publicar, la carga la pide de nuevo.
    for (final (from, to, note) in [
      (
        'Future<bool> _fetchAndUpdateJob(',
        'void _surgicalUpdateJob(',
        '_jobsChangedDuringLoad.note(jobId);',
      ),
      (
        'void _surgicalUpdateJob(',
        'MechanicJob? _cachedJobById(',
        '_jobsChangedDuringLoad.note(job.id);',
      ),
      (
        'void _surgicalRemoveJob(',
        'Future<void> _setupSalesInvoicesRealtime(',
        '_jobsChangedDuringLoad.note(jobId);',
      ),
      (
        'void _upsertJobBikeInCache(',
        'void _removeJobBikeFromCache(',
        '_jobBikesChangedDuringLoad.note(jobBike.id);',
      ),
      (
        'void _removeJobBikeFromCache(',
        'int pegasCurrentPage = 0;',
        '_jobBikesChangedDuringLoad.note(jobBikeId);',
      ),
      (
        'Future<void> _fetchAndUpdateJobBike(',
        'void _handleMechanicJobChange(',
        '_jobBikesChangedDuringLoad.note(jobBikeId);',
      ),
    ]) {
      expect(body(service, from, to), contains(note), reason: from);
    }

    final jobs = body(
      service,
      'Future<List<MechanicJob>> getJobs({',
      'Future<List<MechanicJob>> _loadJobs({',
    );
    expect(jobs, contains('_jobsChangedDuringLoad.begin();'));
    expect(jobs, contains('in _jobsChangedDuringLoad.take()'));
    final jobBikes = body(
      service,
      'Future<Map<String, List<MechanicJobBike>>> getAllJobBikes({',
      'Future<MechanicJobBike> addBikeToJob(',
    );
    expect(jobBikes, contains('_jobBikesChangedDuringLoad.begin();'));
    expect(jobBikes, contains('in _jobBikesChangedDuringLoad.take()'));
  });

  test('en el taller, toda lectura ordenada dice en qué sentido', () {
    // `.order('x')` es descendente en esta librería, y se lee como lo contrario.
    final silent = <String>[
      for (final file in Directory('lib/modules/bikeshop')
          .listSync(recursive: true)
          .whereType<File>()
          .where((file) => file.path.endsWith('.dart')))
        if (RegExp(r"\.order\(\s*'[a-z_]+'\s*,?\s*\)")
            .hasMatch(file.readAsStringSync()))
          file.path,
    ];
    expect(silent, isEmpty);
  });

  test('un comando con recibo relee su trabajo, no la lista entera', () {
    // 2026-12-06: en los 26 segundos que siguieron a una alta del sábado, el
    // Mac del taller pidió unas 66 veces garantías, insumos, trabajos y
    // tiempos de los 683 trabajos, para mostrar uno nuevo.
    for (final (from, to) in [
      ('MechanicJob _createdJobOf(', '/// Crea [job] sin pasar por la bandeja'),
      (
        'Future<MechanicJob> createJob(MechanicJob job) async {',
        'Future<MechanicJob> updateJob(',
      ),
      ('Future<MechanicJob> updateJob(', '/// Applies the final job discount'),
      ('Future<MechanicJob> updateJobDiscount(', 'Future<void> deleteJob('),
      ('Future<void> deleteJob(', 'Future<void> _logBikeRegisteredEvent('),
      (
        'Future<String> createInvoiceFromJob(',
        '/// Sync a mechanic job to its linked invoice',
      ),
    ]) {
      final method = body(service, from, to);
      expect(method, contains('_rereadJobAfterCommand('), reason: from);
      expect(method, isNot(contains('invalidateJobsCache();')), reason: from);
    }

    // Sólo sin recibo se bota la lista: no se sabe si el alta se escribió.
    final create = body(
      service,
      'createJobWithLines({',
      'Future<MechanicJob?> settleJobCreation(',
    );
    expect(create, isNot(contains('finally')));
    final unknown = create.substring(create.indexOf('} catch (_) {'));
    expect(unknown, contains('invalidateJobsCache();'));
    expect(unknown, contains('rethrow;'));

    // Sin lista, una carga en camino lo pide de nuevo al publicar.
    final reread = body(
      service,
      'void _rereadJobAfterCommand(String? jobId) {',
      'Future<MechanicJob?> rereadJobAfterApproval(',
    );
    expect(reread, contains('_jobsChangedDuringLoad.note(jobId);'));
    expect(reread, contains('_refreshJobOnNotice(jobId);'));
  });

  test('registrar o deshacer un sí relee su trabajo y lo muestra al tiro', () {
    // 2026-12-12, PG-00752: tras «Aprobado · En persona» la etiqueta
    // «Presupuesto» siguió pendiente y «Facturar presupuesto» no apareció. El
    // aviso de la base llegó en los 3 s en que la tabla ignora avisos por su
    // propia operación, y la carga que siguió leyó la copia de 5 minutos.
    final form = File(
      'lib/modules/bikeshop/pages/mechanic_job_form_page.dart',
    ).readAsStringSync();

    final reread = body(
      service,
      'Future<MechanicJob?> rereadJobAfterApproval(',
      'Future<void> _rereadJobBikesAfterWrite(',
    );
    expect(reread, contains('await _jobRefreshes.request(id);'));
    expect(reread, contains('_jobsChangedDuringLoad.note(id);'));
    expect(reread, contains('return getJobById(id);'));
    expect(reread, isNot(contains('invalidateJobsCache();')));

    final register = body(
      page,
      'Future<void> _registerApproval(',
      'Future<MechanicJob?> _rereadJobAfterApproval(',
    );
    final undo = body(
      page,
      'Future<void> _undoApproval(',
      '/// «Enviar presupuesto»',
    );
    for (final method in [register, undo]) {
      expect(method, contains('await _rereadJobAfterApproval('));
      expect(method, contains('_putRereadJob(jobId, reread)'));
    }
    final put = body(
      page,
      'void _putRereadJob(String jobId, MechanicJob? reread) {',
      'Future<void> _undoApproval(',
    );
    expect(put, contains('_jobs[index] = reread;'));
    expect(put, contains('_selectedJob = reread;'));

    final formRegister = body(
      form,
      'Future<void> _registerJobApproval(',
      'Future<void> _rereadAfterJobApproval(',
    );
    final formUndo = body(
      form,
      'Future<void> _undoJobApproval(',
      'Future<void> _sendJobQuoteFromForm(',
    );
    for (final method in [formRegister, formUndo]) {
      expect(method, contains('_inlineDraftHasUnsavedChanges'));
      expect(method, contains('await _rereadAfterJobApproval('));
    }
    final formReread = body(
      form,
      'Future<void> _rereadAfterJobApproval(',
      'Future<void> _undoJobApproval(',
    );
    expect(formReread, contains('bikeshopService.rereadJobAfterApproval('));
    expect(formReread, contains('_reloadAfterChatReview()'));
  });
}
