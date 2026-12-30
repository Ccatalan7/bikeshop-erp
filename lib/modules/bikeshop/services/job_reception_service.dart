import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vinabike_public_core/public_store/documents/job_reception_pdf.dart';

import '../../../shared/services/tenant_service.dart';
import '../../../shared/services/tenant_table_changes.dart';
import '../../../shared/utils/store_document_logo.dart';

/// El mensaje con que la recepción le llega al cliente, o su copia firmada
/// (`workshop_customer_notices`).
@immutable
class ReceptionMessage {
  const ReceptionMessage({required this.state, this.reason, this.sentAt});

  static ReceptionMessage? read(Object? raw) {
    if (raw is! Map || raw['state'] == null) return null;
    return ReceptionMessage(
      state: raw['state'].toString(),
      reason: raw['reason']?.toString(),
      sentAt: DateTime.tryParse('${raw['sent_at'] ?? ''}'),
    );
  }

  /// `pending`, `sending`, `sent`, `failed` o `skipped`.
  final String state;
  final String? reason;
  final DateTime? sentAt;

  bool get isSent => state == 'sent';
  bool get isWaiting => state == 'pending' || state == 'sending';
}

/// La recepción de un trabajo: qué dice su documento, si el cliente lo aceptó y
/// en qué va su mensaje (`job_reception_v1`, 20261224020000).
@immutable
class JobReception {
  const JobReception({
    required this.jobId,
    required this.applies,
    this.accepted = false,
    this.paper,
    this.contentHash,
    this.terms,
    this.message,
    this.sent,
    this.sendReason,
  });

  factory JobReception.fromMap(String jobId, Map data) {
    final document = data['document'];
    return JobReception(
      jobId: jobId,
      applies: data['applies'] == true,
      accepted: data['accepted'] == true,
      paper: JobReceptionPdfInput.fromProjection(document),
      contentHash: document is Map ? document['content_hash'] as String? : null,
      terms: ReceptionTerms.read(data['terms']),
      message: ReceptionMessage.read(data['notice']),
      sent: data['sent'] as bool?,
      sendReason: data['reason'] as String?,
    );
  }

  final String jobId;

  /// Falso en lo que entró antes de encenderla.
  final bool applies;
  final bool accepted;

  /// La versión que vale. Nula si el trabajo no lleva documento.
  final JobReceptionPdfInput? paper;

  /// La huella de esa versión: se firma lo que se mostró.
  final String? contentHash;
  final ReceptionTerms? terms;
  final ReceptionMessage? message;

  /// Al pedir el envío: si salió, y si no, por qué.
  final bool? sent;
  final String? sendReason;
}

/// Cómo llegó una bici del trabajo y qué queda con ella.
@immutable
class BikeArrival {
  const BikeArrival({
    this.bikeId,
    this.name,
    this.marks = const [],
    this.stays = const [],
  });

  /// Nulo cuando se dejó un componente.
  final String? bikeId;
  final String? name;

  /// «Rayones», «Golpes».
  final List<String> marks;

  /// «Luces», «Caramayola».
  final List<String> stays;

  BikeArrival copyWith({List<String>? marks, List<String>? stays}) =>
      BikeArrival(
        bikeId: bikeId,
        name: name,
        marks: marks ?? this.marks,
        stays: stays ?? this.stays,
      );
}

/// Lo que la pantalla de «Condiciones y firma» le pide al servidor.
abstract class JobReceptionStore {
  /// Deja lista la versión que se va a mostrar.
  Future<JobReception> open(String jobId);
  Future<JobReception> read(String jobId);

  /// Las bicis del trabajo con lo anotado, o una sola entrada si dejó un
  /// componente.
  Future<List<BikeArrival>> arrivals(String jobId);
  Future<JobReception> note(String jobId, BikeArrival arrival);
  Future<JobReception> sign(JobReception reception, HandSignature signature);
  Future<JobReception> send(String jobId);
  Future<Uint8List> draw(JobReceptionPdfInput paper);

  /// Avisa cuando se acepta por otro lado: el botón del mensaje o el celular.
  /// Devuelve cómo dejar de escuchar.
  Future<Future<void> Function()> listen(String jobId, VoidCallback changed);
}

/// Lo que se dice cuando algo de la recepción no resulta.
String receptionProblem(Object error) {
  if (error is PostgrestException) {
    switch (error.message) {
      case 'job_reception_signature_invalid':
        return 'Firma muy corta';
      case 'job_reception_changed':
        return 'El documento cambió. Revisar y firmar de nuevo';
      case 'job_reception_already_accepted':
        return 'Ya estaba aceptada';
      case 'job_reception_not_found':
        return 'Trabajo no disponible';
    }
  }
  return 'No se pudo guardar. Revisa la conexión';
}

/// Por qué no salió el mensaje.
String receptionSendProblem(String? reason) => switch (reason) {
      'no_mobile' => 'Sin celular',
      'waiting_template' => 'Sale en unos minutos',
      'customer_opted_out' => 'El cliente no recibe avisos',
      'no_channel' || 'channel_off' => 'WhatsApp apagado',
      'template_not_approved' => 'Falta la plantilla de Meta',
      'job_moved_on' => 'El trabajo ya se cerró',
      _ => 'No se pudo enviar',
    };

class SupabaseJobReceptionStore implements JobReceptionStore {
  const SupabaseJobReceptionStore();

  SupabaseClient get _client => Supabase.instance.client;

  Future<JobReception> _call(
      String jobId, String name, Map<String, dynamic> params) async {
    final answer =
        await _client.rpc<Map<String, dynamic>>(name, params: params);
    return JobReception.fromMap(jobId, answer);
  }

  @override
  Future<JobReception> open(String jobId) =>
      _call(jobId, 'open_job_reception_v1', {'p_job_id': jobId});

  @override
  Future<JobReception> read(String jobId) =>
      _call(jobId, 'job_reception_v1', {'p_job_id': jobId});

  @override
  Future<List<BikeArrival>> arrivals(String jobId) async {
    final tenantId = await _tenant();
    final (bikes, noted) = await (
      _client
          .from('mechanic_job_bikes')
          .select('bike_id, bikes(brand, model)')
          .eq('tenant_id', tenantId)
          .eq('job_id', jobId)
          .order('order_index', ascending: true)
          .order('created_at', ascending: true),
      _client
          .from('mechanic_job_arrivals')
          .select('bike_id, marks, stays')
          .eq('tenant_id', tenantId)
          .eq('job_id', jobId),
    ).wait;
    final said = {for (final row in noted) row['bike_id'] as String?: row};
    BikeArrival arrival(String? bikeId, String? name) => BikeArrival(
          bikeId: bikeId,
          name: name,
          marks: List<String>.from(said[bikeId]?['marks'] as List? ?? const []),
          stays: List<String>.from(said[bikeId]?['stays'] as List? ?? const []),
        );
    if (bikes.isEmpty) return [arrival(null, null)];
    return [
      for (final row in bikes)
        arrival(
          row['bike_id'] as String?,
          [
            for (final part in ['brand', 'model'])
              if ('${(row['bikes'] as Map?)?[part] ?? ''}'.trim()
                  case final text when text.isNotEmpty)
                text,
          ].join(' '),
        ),
    ];
  }

  @override
  Future<JobReception> note(String jobId, BikeArrival arrival) =>
      _call(jobId, 'note_job_arrival_v1', {
        'p_job_id': jobId,
        'p_bike_id': arrival.bikeId,
        'p_marks': arrival.marks,
        'p_stays': arrival.stays,
      });

  @override
  Future<JobReception> sign(JobReception reception, HandSignature signature) =>
      _call(reception.jobId, 'sign_job_reception_v1', {
        'p_document_id': reception.paper?.id,
        'p_content_hash': reception.contentHash,
        'p_signature': signature.toJson(),
      });

  @override
  Future<JobReception> send(String jobId) =>
      _call(jobId, 'send_job_reception_v1', {'p_job_id': jobId});

  @override
  Future<Uint8List> draw(JobReceptionPdfInput paper) async {
    final tenantId = await _tenant();
    final (fonts, logo, bike) = await (
      loadWorkshopPaperFonts(),
      loadStoreDocumentLogo(identityLogoUrl: paper.logoUrl, tenantId: tenantId),
      loadBikeImageForPaper(paper.bikeImageUrl),
    ).wait;
    return buildJobReceptionPdf(paper, fonts: fonts, logo: logo, bike: bike);
  }

  @override
  Future<Future<void> Function()> listen(
      String jobId, VoidCallback changed) async {
    final subscription = await TenantTableChanges.instance.listen(
      client: _client,
      tenantId: await _tenant(),
      table: 'mechanic_job_reception_acceptances',
      readRows: false,
      where: {'job_id': jobId},
      onChange: (_) => changed(),
      onReload: changed,
    );
    return subscription.unsubscribe;
  }

  Future<String> _tenant() async {
    final tenantId = await TenantService().getTenantId();
    if (tenantId == null) throw StateError('Sin taller');
    return tenantId;
  }
}
