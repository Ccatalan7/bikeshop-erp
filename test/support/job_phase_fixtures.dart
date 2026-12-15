import 'package:vinabike_erp/modules/bikeshop/models/job_next_step.dart';

/// Lecturas de `mechanic_job_next_steps_v1` con la forma de la base
/// (20261215100000). Los montos y las fechas son inventados.
const jobPhaseTargets = {
  'diagnose': {'status_id': 's-diag', 'code': 'DIAGNOSTICO', 'name': 'Diag'},
  'to_workshop': {'status_id': 's-com', 'code': 'COMENZAR', 'name': 'COMENZAR'},
  'start': {'status_id': 's-cur', 'code': 'EN_CURSO', 'name': 'En Curso'},
  'missing_part': {
    'status_id': 's-rep',
    'code': 'ESPERANDO_REPUESTOS',
    'name': 'REPUESTOS',
  },
  'pause': {'status_id': 's-pau', 'code': 'EN_PAUSA', 'name': 'En Pausa'},
  'finish': {'status_id': 's-ter', 'code': 'FINALIZADO', 'name': 'Terminado'},
  'back_to_workshop': {
    'status_id': 's-cur',
    'code': 'EN_CURSO',
    'name': 'En Curso',
  },
  'deliver': {'status_id': 's-ent', 'code': 'ENTREGADO', 'name': 'Entregado'},
  'decline': {
    'status_id': 's-ret',
    'code': 'RETIRO_SIN_SERVICIO',
    'name': 'Retiro sin servicio',
  },
  'release': {
    'status_id': 's-ret',
    'code': 'RETIRO_SIN_SERVICIO',
    'name': 'Retiro sin servicio',
  },
  'picked_up': {'status_id': 's-can', 'code': 'CANCELADO', 'name': 'Cancelado'},
};

Map<String, dynamic> jobPhasePlanJson({
  String jobId = 'job-1',
  required String code,
  required String stage,
  List<String> steps = const [],
  bool needsApproval = false,
  double total = 0,
  double? approvedTotal,
  double? balance,
  bool canMessage = true,
  String? quoteSentAt,
  double? quoteTotal,
  Map<String, dynamic>? wait,
  Map<String, dynamic> facts = const {},
}) =>
    {
      'job_id': jobId,
      'status_id': 'status-$code',
      'status_code': code,
      'stage': stage,
      'steps': [
        for (final step in steps)
          {
            'code': step,
            if (jobPhaseTargets[step]
                case final Map<String, String> target) ...{
              'target_status_id': target['status_id'],
              'target_code': target['code'],
              'target_name': target['name'],
            },
          },
      ],
      'needs_approval': needsApproval,
      'total': total,
      if (approvedTotal != null) 'approved_total': approvedTotal,
      'balance': balance ?? total,
      'can_message': canMessage,
      if (quoteSentAt != null) 'quote_sent_at': quoteSentAt,
      if (quoteTotal != null) 'quote_total': quoteTotal,
      if (wait != null) 'wait': wait,
      'facts': {
        'workflow_kind': 'quotation',
        'intake_kind': 'bike',
        'quotation_status': 'pending',
        'received_at': '2026-12-09T15:00:00Z',
        ...facts,
      },
    };

JobNextStepsRead jobPhaseRead(List<Map<String, dynamic>> jobs) =>
    JobNextStepsRead.fromMap({
      'mode': 'on',
      'targets': jobPhaseTargets,
      'jobs': jobs,
    })!;

/// Recién diagnosticada, sin presupuesto.
Map<String, dynamic> diagnosedJson() => jobPhasePlanJson(
      code: 'DIAGNOSTICO',
      stage: 'recepcion',
      steps: ['prepare_quote', 'start'],
      facts: {'diagnosed_at': '2026-12-14T18:00:00Z'},
    );

/// Con el presupuesto enviado y el cliente por contestar.
Map<String, dynamic> waitingJson() => jobPhasePlanJson(
      code: 'DIAGNOSTICO',
      stage: 'recepcion',
      steps: ['approve', 'resend_quote', 'decline'],
      needsApproval: true,
      total: 110000,
      quoteSentAt: '2026-12-12T18:00:00Z',
      quoteTotal: 110000,
      facts: {'diagnosed_at': '2026-12-09T18:00:00Z', 'quote_version': 2},
    );

/// En la cola del taller sin la aprobación anotada.
Map<String, dynamic> queuedWithoutApprovalJson() => jobPhasePlanJson(
      code: 'COMENZAR',
      stage: 'taller',
      steps: ['approve', 'start', 'finish'],
      needsApproval: true,
      total: 47000,
      facts: {'queued_at': '2026-12-14T18:00:00Z'},
    );

Map<String, dynamic> _approval({String channel = 'whatsapp_text'}) => {
      'id': 'ap-1',
      'channel': channel,
      'at': '2026-12-09T18:00:00Z',
    };

/// En curso, aprobada y con su factura confirmada.
Map<String, dynamic> inProgressJson() => jobPhasePlanJson(
      code: 'EN_CURSO',
      stage: 'taller',
      steps: ['finish', 'missing_part', 'pause'],
      total: 149000,
      facts: {
        'workflow_kind': 'service',
        'quotation_status': null,
        'approval': _approval(),
        'queued_at': '2026-12-11T18:00:00Z',
        'started_at': '2026-12-12T18:00:00Z',
        'invoice': {
          'number': 'FV-00001',
          'status': 'confirmed',
          'total': 149000,
          'paid': 0,
        },
      },
    );

/// Terminada y por cobrar.
Map<String, dynamic> readyJson({double paid = 0}) => jobPhasePlanJson(
      code: 'FINALIZADO',
      stage: 'para_retirar',
      steps: paid >= 73000
          ? ['deliver', 'back_to_workshop']
          : ['collect', 'deliver', 'back_to_workshop'],
      total: 73000,
      balance: 73000 - paid,
      facts: {
        'workflow_kind': 'service',
        'quotation_status': null,
        'approval': _approval(channel: 'workshop'),
        'finished_at': '2026-12-12T18:00:00Z',
        'invoice': {
          'number': 'FV-00002',
          'status': paid >= 73000 ? 'paid' : 'confirmed',
          'total': 73000,
          'paid': paid,
          if (paid > 0) 'paid_at': '2026-12-13T18:00:00Z',
        },
      },
    );

/// Terminada sin la aprobación anotada y, por eso, sin factura.
Map<String, dynamic> finishedWithoutApprovalJson() => jobPhasePlanJson(
      code: 'FINALIZADO',
      stage: 'para_retirar',
      steps: ['approve', 'collect', 'deliver', 'back_to_workshop'],
      needsApproval: true,
      total: 14000,
      facts: {'finished_at': '2026-12-12T18:00:00Z'},
    );
