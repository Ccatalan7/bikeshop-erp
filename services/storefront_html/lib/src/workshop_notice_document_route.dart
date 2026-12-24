import 'dart:io';
import 'dart:typed_data';

import 'package:shelf/shelf.dart';
import 'package:vinabike_public_core/public_store/documents/delivery_warranty_pdf.dart';
import 'package:vinabike_public_core/public_store/documents/job_quote_pdf.dart';
import 'package:vinabike_public_core/public_store/documents/job_reception_pdf.dart';
import 'package:vinabike_public_core/public_store/documents/purchase_order_pdf.dart';

import 'order_summary_pdf_route.dart';
import 'public_reads.dart';

/// Where whatsapp-send asks for the PDF that travels on top of a WhatsApp
/// template the database sends by itself: the reception the customer accepts
/// (20261224020000), the quote of «Presupuesto listo» or the receipt of
/// «Trabajo entregado» (20261107130000), and the open order a supplier gets in
/// the morning (20261122030000).
const workshopNoticeDocumentPdfPath = '/cuenta/aviso.pdf';

final _noticeCode = RegExp(r'^[A-Za-z0-9_-]{43}$');

/// `POST /cuenta/aviso.pdf` with `{token}`: the notice's one-time code, left
/// by the database when the notice went out. The code travels in the body,
/// never in the address, and is only sent to Supabase
/// (`workshop_notice_document_v1`), which counts each read. The receipt is
/// the one the customer's account draws ([buildDeliveryWarrantyPdf]); the
/// quote, [buildJobQuotePdf]; the reception, [buildJobReceptionPdf], whose
/// answer also says in `x-recepcion` which version it is and whether it is
/// accepted, so the sender keeps that exact file; the supplier's order,
/// [buildPurchaseOrderPdf], the same drawing the purchasing assistant attaches.
/// The file name is the one the recipient sees in the chat.
Future<Response> workshopNoticeDocumentPdf(
  Request request, {
  required PublicReads reads,
  required OrderSummaryFonts fonts,
}) async {
  final body = await readDocumentRequest(request);
  final token = body?['token']?.toString().trim() ?? '';
  if (!_noticeCode.hasMatch(token)) {
    return documentTextResponse(400, 'Solicitud inválida.');
  }
  final Object? answer;
  try {
    answer = await reads.workshopNoticeDocument(token);
  } on Object catch (error) {
    stderr.writeln(
      'workshop notice document read failed: '
      '${error is PublicReadException ? error.message : error.runtimeType}',
    );
    return documentTextResponse(503, 'No pudimos leer el documento.');
  }
  if (answer is! Map) {
    return documentTextResponse(404, 'Documento no encontrado.');
  }
  final document = answer['document'];
  final Uint8List bytes;
  final String fileName;
  String? reception;
  try {
    switch (answer['kind']) {
      case 'reception':
        final input = JobReceptionPdfInput.fromProjection(document);
        if (input == null) {
          return documentTextResponse(404, 'Documento no encontrado.');
        }
        bytes = await buildJobReceptionPdf(
          input,
          fonts: await fonts.workshopFaces(),
          logo: await fonts.storeLogo(input.logoUrl),
          bike: await fonts.bikeImage(input.bikeImageUrl),
        );
        fileName = input.fileName;
        reception = '${input.id}${input.isAccepted ? '; aceptada' : ''}';
      case 'quote':
        final input = JobQuotePdfInput.fromProjection(document);
        if (input == null) {
          return documentTextResponse(404, 'Documento no encontrado.');
        }
        bytes = await buildJobQuotePdf(
          input,
          fonts: await fonts.workshopFaces(),
          logo: await fonts.storeLogo(input.logoUrl),
          bike: await fonts.bikeImage(input.bikeImageUrl),
        );
        fileName = input.fileName;
      case 'delivery':
        // Its QR opens the account: the notice's button «Guardar en mi cuenta»
        // is how this one reaches it.
        final input = DeliveryWarrantyPdfInput.fromProjection(document);
        if (input == null) {
          return documentTextResponse(404, 'Documento no encontrado.');
        }
        bytes = await buildDeliveryWarrantyPdf(
          input,
          fonts: await fonts.workshopFaces(),
          logo: await fonts.storeLogo(input.logoUrl),
          bike: await fonts.bikeImage(input.bikeImageUrl),
        );
        fileName =
            'Comprobante ${input.jobNumber.replaceAll(RegExp(r'[^0-9A-Za-z-]'), '_')}.pdf';
      case 'supplier_order':
        final order = PurchaseOrderDocument.fromProjection(document);
        if (order == null) {
          return documentTextResponse(404, 'Documento no encontrado.');
        }
        bytes = await buildPurchaseOrderPdf(
          order,
          regularFont: await fonts.face('Barlow-Regular'),
          boldFont: await fonts.face('Barlow-Bold'),
          logo: await fonts.storeLogo(order.logoUrl),
        );
        fileName = order.fileName;
      default:
        return documentTextResponse(404, 'Documento no encontrado.');
    }
  } on Object catch (error) {
    stderr.writeln('workshop notice document pdf failed: $error');
    return documentTextResponse(503, 'No pudimos generar el documento.');
  }
  return Response.ok(
    bytes,
    headers: {
      'content-type': 'application/pdf',
      'content-disposition': documentDisposition(fileName),
      'x-recepcion': ?reception,
      'cache-control': 'no-store',
      'x-robots-tag': 'noindex',
    },
  );
}
