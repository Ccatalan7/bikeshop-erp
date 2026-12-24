// Draws the workshop papers from the projections the database gives, with the
// same code that serves them, to look at them before they reach a customer:
//
//   dart run tool/render_workshop_papers.dart <papers.json> <folder> [bike.jpg]
//
// `papers.json` is a list of `{"file": "…", "kind": "quote" | "delivery" |
// "reception", "document": {…}}`. It has customers in it: it lives outside the
// repository.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:vinabike_public_core/public_store/documents/delivery_warranty_pdf.dart';
import 'package:vinabike_public_core/public_store/documents/job_quote_pdf.dart';
import 'package:vinabike_public_core/public_store/documents/job_reception_pdf.dart';
import 'package:vinabike_public_core/public_store/documents/workshop_paper.dart';

Future<void> main(List<String> args) async {
  final assets = '${File.fromUri(Platform.script).parent.path}/../../../assets';
  final fonts = await WorkshopPaperFonts.load(
    (face) async => ByteData.sublistView(
      await File('$assets/fonts/$face.ttf').readAsBytes(),
    ),
  );
  final logo = await File('$assets/images/vinabike_logo.webp').readAsBytes();
  final bike = args.length > 2 ? await File(args[2]).readAsBytes() : null;
  final papers = jsonDecode(await File(args[0]).readAsString()) as List;
  for (final paper in papers.cast<Map<String, Object?>>()) {
    final document = paper['document'];
    final withBike = paper['bike'] == false ? null : bike;
    final bytes = switch (paper['kind']) {
      'quote' => await buildJobQuotePdf(
        JobQuotePdfInput.fromProjection(document)!,
        fonts: fonts,
        logo: logo,
        bike: withBike,
      ),
      'delivery' => await buildDeliveryWarrantyPdf(
        DeliveryWarrantyPdfInput.fromProjection(document)!,
        fonts: fonts,
        logo: logo,
        bike: withBike,
      ),
      'reception' => await buildJobReceptionPdf(
        JobReceptionPdfInput.fromProjection(document)!,
        fonts: fonts,
        logo: logo,
        bike: withBike,
      ),
      _ => throw ArgumentError('${paper['kind']}'),
    };
    await File('${args[1]}/${paper['file']}.pdf').writeAsBytes(bytes);
    stdout.writeln('${paper['file']} ${bytes.length ~/ 1024} KB');
  }
}
