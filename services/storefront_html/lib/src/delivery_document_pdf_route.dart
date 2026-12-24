import 'dart:io';
import 'dart:typed_data';

import 'package:shelf/shelf.dart';
import 'package:vinabike_public_core/public_store/documents/delivery_warranty_pdf.dart';
import 'package:vinabike_public_core/public_store/documents/job_reception_pdf.dart';

import 'order_summary_pdf_route.dart';
import 'portal_page_route.dart';
import 'public_reads.dart';

/// Where the portal asks for a job's delivery and warranty document.
const deliveryDocumentPdfPath = '/cuenta/comprobante.pdf';

/// Where the portal asks for a job's reception document.
const receptionDocumentPdfPath = '/cuenta/recepcion.pdf';

/// `POST /cuenta/comprobante.pdf` with the customer's session and
/// `{job_id}`: the job's delivery and warranty document as the ERP draws it
/// ([buildDeliveryWarrantyPdf], shared), read as the customer
/// (`list_my_job_delivery_documents_v1`): only one of their own jobs.
Future<Response> deliveryDocumentPdf(
  Request request, {
  required PublicReads reads,
  required OrderSummaryFonts fonts,
}) => _jobDocumentPdf(
  request,
  what: 'delivery document',
  read: reads.customerDeliveryDocuments,
  unread: 'No pudimos leer el comprobante.',
  missing: 'Comprobante no encontrado.',
  undrawn: 'No pudimos generar el comprobante.',
  draw: (row) {
    final input = DeliveryWarrantyPdfInput.fromProjection(row);
    if (input == null) return null;
    return (
      fileName: input.fileName,
      bytes: () async => buildDeliveryWarrantyPdf(
        input,
        fonts: await fonts.workshopFaces(),
        logo: await fonts.storeLogo(input.logoUrl),
        bike: await fonts.bikeImage(input.bikeImageUrl),
      ),
    );
  },
);

/// `POST /cuenta/recepcion.pdf`, the same way: what the customer accepted when
/// the bike was left, with the acceptance on it ([buildJobReceptionPdf],
/// `list_my_job_reception_documents_v1`).
Future<Response> receptionDocumentPdf(
  Request request, {
  required PublicReads reads,
  required OrderSummaryFonts fonts,
}) => _jobDocumentPdf(
  request,
  what: 'reception document',
  read: reads.customerReceptionDocuments,
  unread: 'No pudimos leer la recepción.',
  missing: 'Recepción no encontrada.',
  undrawn: 'No pudimos generar la recepción.',
  draw: (row) {
    final input = JobReceptionPdfInput.fromProjection(row);
    if (input == null) return null;
    return (
      fileName: input.fileName,
      bytes: () async => buildJobReceptionPdf(
        input,
        fonts: await fonts.workshopFaces(),
        logo: await fonts.storeLogo(input.logoUrl),
        bike: await fonts.bikeImage(input.bikeImageUrl),
      ),
    );
  },
);

/// One of the account's own job documents, found by its job.
Future<Response> _jobDocumentPdf(
  Request request, {
  required String what,
  required Future<List<Map<String, dynamic>>> Function(String token) read,
  required String unread,
  required String missing,
  required String undrawn,
  required ({String fileName, Future<Uint8List> Function() bytes})? Function(
    Map<String, dynamic>? row,
  )
  draw,
}) async {
  final token = requestBearer(request);
  final body = await readDocumentRequest(request);
  final jobId = body?['job_id']?.toString().trim() ?? '';
  if (token == null ||
      !RegExp(
        r'^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$',
      ).hasMatch(jobId)) {
    return documentTextResponse(400, 'Solicitud inválida.');
  }
  final List<Map<String, dynamic>> documents;
  try {
    documents = await read(token);
  } on CustomerSessionRefused {
    return documentTextResponse(401, 'Tu sesión venció. Vuelve a entrar.');
  } on Object catch (error) {
    stderr.writeln(
      '$what read failed: '
      '${error is PublicReadException ? error.message : error.runtimeType}',
    );
    return documentTextResponse(503, unread);
  }
  Map<String, dynamic>? document;
  for (final row in documents) {
    if (row['job_id']?.toString() == jobId) document = row;
  }
  final drawing = draw(document);
  if (drawing == null) return documentTextResponse(404, missing);
  final Uint8List bytes;
  try {
    bytes = await drawing.bytes();
  } on Object catch (error) {
    stderr.writeln('$what pdf failed: $error');
    return documentTextResponse(503, undrawn);
  }
  return Response.ok(
    bytes,
    headers: {
      'content-type': 'application/pdf',
      'content-disposition': documentDisposition(drawing.fileName),
      'cache-control': 'no-store',
      'x-robots-tag': 'noindex',
    },
  );
}
