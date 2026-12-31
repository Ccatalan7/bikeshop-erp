import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  late String table;
  late String form;
  late String logbook;
  late String visitCard;
  late String visits;
  late String operationalBadge;
  late String visibilityPolicy;
  // El menú de estado de la tabla vive en su propio archivo desde B2.2.
  late String statusMenu;

  setUpAll(() {
    table = File(
      'lib/modules/bikeshop/pages/pegas_table_page.dart',
    ).readAsStringSync();
    statusMenu = File(
      'lib/modules/bikeshop/widgets/job_status_manager.dart',
    ).readAsStringSync();
    form = File(
      'lib/modules/bikeshop/pages/mechanic_job_form_page.dart',
    ).readAsStringSync();
    logbook = File(
      'lib/modules/bikeshop/pages/client_logbook_page.dart',
    ).readAsStringSync();
    visitCard = File(
      'lib/modules/bikeshop/widgets/job_visit_card.dart',
    ).readAsStringSync();
    visits = File(
      'lib/modules/bikeshop/services/bike_visit_history.dart',
    ).readAsStringSync();
    operationalBadge = File(
      'lib/shared/widgets/operational_status_badge.dart',
    ).readAsStringSync();
    visibilityPolicy = File(
      'lib/modules/bikeshop/services/mechanic_job_visibility_policy.dart',
    ).readAsStringSync();
  });

  test('service budgets retain operational state and commercial sublabel', () {
    expect(table, contains('job.proposalStatusDisplayName'));
    expect(table, contains('_operationalStatusColor(job)'));
    expect(statusMenu,
        contains('plan?.offerOnly ?? widget.job.isStandaloneQuotation'));
    expect(statusMenu, contains('if (offerMenu) ..._offerEntries('));
    expect(statusMenu, contains('if (!offer && !sale)'));
    expect(statusMenu, contains('..._pendingEntries(plan'));
    expect(statusMenu, contains('offer || !JobNextStepService.shared.enabled'));
    expect(
      form,
      contains('JobPhaseCell('),
      reason:
          'El formulario usa las mismas fases y el mismo menú de la tabla, no otro editor de estado.',
    );
    expect(form, contains('JobStatusManager('));
    expect(table, contains('OperationalStatusBadge('));
    expect(
      operationalBadge,
      contains("tooltip ?? 'Cambiar estado y ver acciones'"),
    );
    expect(operationalBadge, contains('Icons.keyboard_arrow_down_rounded'));
    expect(visitCard, contains('if (job.isServiceBudget)'));
    expect(visitCard, contains('job.proposalStatusDisplayName'));
  });

  test('commercial-only rows cannot enter the operational lifecycle', () {
    expect(
      table,
      contains(
        'bool _usesOperationalLifecycle(MechanicJob job) =>\n      !job.isSaleWorkflow && !job.isStandaloneQuotation;',
      ),
    );
    expect(
      table,
      contains('requestedJobs.where(_usesOperationalLifecycle).toList()'),
      reason:
          'Bulk status changes must skip both standalone quotations and sales.',
    );
    expect(
      table,
      contains('_filteredJobs.where(_usesOperationalLifecycle).toList()'),
      reason:
          'The operational board must not create fake lanes for commercial-only rows.',
    );
    expect(form, isNot(contains('DropdownButtonFormField<JobStatus>')));
    expect(form, isNot(contains('DropdownButtonFormField<JobStatusCustom>')));
    final control = _section(
      table,
      start: 'Widget _buildJobStatusControl(',
      end: 'Widget _buildMobileFinancialSummary({',
    );
    final saleBranch = _section(
      control,
      start: 'if (job.isSaleWorkflow) {',
      end: 'final plan = jobBike == null',
    );
    expect(saleBranch, isNot(contains('_showStatusMenu')));
    expect(saleBranch, contains('sale?.optionFor(JobStepCode.collect)'));
    expect(saleBranch, contains('onNext: collect == null'));
    expect(saleBranch, contains('JobPhaseAction(collect)'));
    expect(saleBranch, isNot(contains('JobStepCode.deliver')));
    expect(saleBranch, contains('_MobileWorkshopSurface.invoice'));
    expect(control, contains('job.isStandaloneQuotation'));
    expect(control, contains('_proposalStatusColor(job)'));
    expect(control, contains('_showBikeStatusMenu(job, jobBike, anchor)'));
    expect(_occurrences(control, '_showStatusMenu(job,'), 1,
        reason: 'La tarjeta y la fila comparten el menú de estado.');
    expect(control, contains('JobTableNext.fromPlan(plan)'));
    expect(control, contains('fromTableNext: true'));
    expect(table, contains('jobSteps: withSteps'));
    expect(table, contains('JobPhasePanel('));
    expect(table, contains('tramo: job.tramo'));
    expect(table, contains('_buildJobStatusControl(job, jobBike: jobBike)'));
  });

  test('job form keeps intake content and removes duplicate controls', () {
    for (final duplicateLabel in const [
      'Duración estimada (horas)',
      'Trabajos a realizar',
      'Notas del técnico',
      'Requiere aprobación del cliente',
      'Trabajo de garantía',
      'Propuesta técnica',
      'Notas internas del técnico',
    ]) {
      expect(form, isNot(contains(duplicateLabel)));
    }
    expect(form, contains("labelText: 'Solicitud del cliente'"));
    expect(form, contains("'Recepción y compromiso'"));
    expect(form, contains("'Vigente hasta \${DateFormat('dd/MM/yyyy')"));
    expect(
      form,
      contains("'Se cambia desde Estado en la tabla'"),
    );
  });

  test('derived proposal expiry is not offered as a fake pending transition',
      () {
    // Since B1.4 the status menu shows the approval block. «Reabrir» is
    // offered only for a STORED rejected or expired proposal; registering the
    // yes of a date-derived expiry approves it as a late, reasoned approval in
    // the database (20261207100000). It never records pending->pending.
    //
    // Since 2026-12-31 a date-derived expiry also says «Presupuesto vencido»
    // and hides «Enviar»: the database refuses that send (quote_expired).
    final block = File(
      'lib/modules/bikeshop/widgets/job_approval_block.dart',
    ).readAsStringSync();
    expect(
      block,
      contains(
          'final closedAsExpired = job.quotationStatus == QuotationStatus.expired;'),
    );
    expect(
      block,
      contains('if ((rejected || closedAsExpired) && onReopen != null)'),
    );
    expect(statusMenu, contains('JobApprovalBlock('));
  });

  test('counts and object labels reflect physical intake truth', () {
    final breakdownStart = table.indexOf(
      'List<_BicycleStatusBreakdownEntry> _buildBicycleStatusBreakdown()',
    );
    final breakdownEnd = table.indexOf(
      'Widget _buildDataTable()',
      breakdownStart,
    );
    expect(breakdownStart, greaterThanOrEqualTo(0));
    expect(breakdownEnd, greaterThan(breakdownStart));
    final breakdown = table.substring(breakdownStart, breakdownEnd);
    expect(breakdown, contains("_jobBikesMap[job.id ?? ''] ?? const []"));
    expect(
      breakdown,
      isNot(contains('job.bikeId')),
      reason:
          'Only canonical mechanic_job_bikes rows may increase the bicycle counter.',
    );

    expect(table, contains("'Ventas / cobros', sales"));
    expect(table, contains("'quotations_closed'"));
    expect(table, contains("return 'Cotizaciones cerradas';"));
    expect(
      visibilityPolicy,
      contains(
        'job.isStandaloneQuotation &&\n      (job.effectiveQuotationStatus == QuotationStatus.rejected',
      ),
      reason:
          'The canonical active-job policy excludes rejected or expired standalone quotations.',
    );
    expect(table, contains('isMechanicJobOperationallyActive('));
    expect(table, contains("return 'Componente recibido';"));
    expect(table, contains('_componentObjectLabel(job)'));
    expect(logbook, contains('job.isComponentIntake'));
    expect(logbook, contains("'Componente recibido'"));
  });

  test('deshacer el cambio de una bici de varias vuelve a leer su fila', () {
    final undo = _section(
      table,
      start: 'Future<void> _undoJobStatusChange(JobStatusChange change) async',
      end: 'on MechanicJobStatusTransitionPending',
    );
    expect(undo, contains('(_jobBikesMap[jobId]?.length ?? 0) > 1'));
    expect(
      undo,
      contains('unawaited(_loadData(surfaceErrors: false));'),
      reason:
          'La respuesta trae el trabajo y no sus bicis: la fila de la que volvió se quedaba en el estado deshecho.',
    );
  });

  test('standalone quotation history uses its requested description', () {
    expect(
      visits,
      contains(
        'final requestSummary =\n        job.isStandaloneQuotation ? job.subjectNotes?.trim() : null;',
      ),
    );
  });
}

String _section(
  String source, {
  required String start,
  required String end,
}) {
  final startIndex = source.indexOf(start);
  final endIndex = source.indexOf(end, startIndex + start.length);
  expect(startIndex, greaterThanOrEqualTo(0), reason: 'Missing $start');
  expect(endIndex, greaterThan(startIndex), reason: 'Missing $end');
  return source.substring(startIndex, endIndex);
}

int _occurrences(String source, String needle) =>
    RegExp(RegExp.escape(needle)).allMatches(source).length;
