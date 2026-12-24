import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:jaspr/server.dart';
import 'package:vinabike_public_core/public_store/documents/job_reception_pdf.dart';

import 'order_summary_pdf_route.dart';
import 'portal_page_route.dart';
import 'public_reads.dart';
import 'reception_sign_view.dart';

final _signCode = RegExp(r'^[A-Za-z0-9_-]{43}$');

/// `POST /cuenta/firmar` with `{token}`: the reception of that link, drawn; and
/// with `{token, hash, signature}`, signed first (`sign_job_reception_by_link_v1`,
/// 20261224080000). Answers `{state, number, html}`: `open`, `signed` or
/// `closed`; `gone` when the code opens nothing and `unavailable` when it could
/// not be asked. The code travels in the body, never in the address or a log.
Future<Response> receptionSignAnswer(
  Request request, {
  required PublicReads reads,
}) async {
  // A signature is at most 60 KB (`hand_signature_internal`).
  final body = await requestJsonBody(request, limit: 64 * 1024);
  final token = body?['token']?.toString() ?? '';
  if (!_signCode.hasMatch(token)) return _answer({'state': 'gone'});
  final signature = body?['signature'];
  final Object? read;
  try {
    read = signature is Map
        ? await reads.signReceptionByLink(
            token,
            contentHash: body?['hash']?.toString() ?? '',
            signature: Map<String, Object?>.from(signature),
          )
        : await reads.receptionByLink(token);
  } on Object catch (error) {
    // The function and its status: a refused signature read like a busy base.
    stderr.writeln(
      'reception by link ${signature is Map ? 'signature' : 'read'} failed: '
      '${error is PublicReadException ? error.message : error.runtimeType}',
    );
    return _answer({'state': 'unavailable'}, status: 503);
  }
  final link = ReceptionByLink.read(read);
  if (link == null) return _answer({'state': 'gone'});
  final drawn = await renderComponent(
    receptionSignView(link),
    request: request,
    standalone: true,
  );
  return _answer({
    'state': link.state,
    'problem': ?link.problem,
    'number': link.paper.jobNumber,
    'html': utf8.decode(drawn.body),
  });
}

/// `POST /cuenta/firmar.pdf` with `{token}`: the same version as the paper that
/// went out, with the signature once it has it.
Future<Response> receptionSignPdf(
  Request request, {
  required PublicReads reads,
  required OrderSummaryFonts fonts,
}) async {
  final body = await readDocumentRequest(request);
  final token = body?['token']?.toString() ?? '';
  if (!_signCode.hasMatch(token)) {
    return documentTextResponse(400, 'Solicitud inválida.');
  }
  final ReceptionByLink? link;
  try {
    link = ReceptionByLink.read(await reads.receptionByLink(token));
  } on Object catch (error) {
    stderr.writeln('reception by link failed: ${error.runtimeType}');
    return documentTextResponse(503, 'No pudimos leer la recepción.');
  }
  if (link == null) {
    return documentTextResponse(404, 'Recepción no encontrada.');
  }
  final paper = link.paper;
  final Uint8List bytes;
  try {
    bytes = await buildJobReceptionPdf(
      paper,
      fonts: await fonts.workshopFaces(),
      logo: await fonts.storeLogo(paper.logoUrl),
      bike: await fonts.bikeImage(paper.bikeImageUrl),
    );
  } on Object catch (error) {
    stderr.writeln('reception by link pdf failed: $error');
    return documentTextResponse(503, 'No pudimos generar la recepción.');
  }
  return Response.ok(
    bytes,
    headers: {
      'content-type': 'application/pdf',
      'content-disposition': documentDisposition(paper.fileName),
      'cache-control': 'no-store',
      'x-robots-tag': 'noindex',
    },
  );
}

Response _answer(Map<String, Object?> value, {int status = 200}) => Response(
  status,
  body: jsonEncode(value),
  headers: {
    'content-type': 'application/json; charset=utf-8',
    'cache-control': 'no-store',
    'x-robots-tag': 'noindex',
  },
);
