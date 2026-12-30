/// La etiqueta de un producto, dibujada: su PDF y los puntos que se le mandan a
/// la impresora.
///
/// Va aparte del servicio de la impresora, que existe desde el arranque para
/// recordar a cuál está conectado: dibujar un PDF trae su propio programa, y en
/// la web se baja al imprimir la primera etiqueta.
library;

import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../modules/inventory/models/inventory_models.dart';

/// La etiqueta de [product].
Future<Uint8List> productLabelPdf(
  Product product, {
  required double wMm,
  required double hMm,
}) {
  final fmt = PdfPageFormat(
    wMm * PdfPageFormat.mm,
    hMm * PdfPageFormat.mm,
    marginAll: 1.5 * PdfPageFormat.mm,
  );

  // Barcode value: GTIN > barcode > SKU
  final bv = (product.gtin != null && product.gtin!.isNotEmpty
          ? product.gtin!
          : null) ??
      (product.barcode != null && product.barcode!.isNotEmpty
          ? product.barcode!
          : null) ??
      product.sku;
  final isE13 = bv.length == 13 && RegExp(r'^\d+$').hasMatch(bv);
  final isE12 = bv.length == 12 && RegExp(r'^\d+$').hasMatch(bv);
  final isE8 = bv.length == 8 && RegExp(r'^\d+$').hasMatch(bv);

  final doc = pw.Document();
  doc.addPage(pw.Page(
    pageFormat: fmt,
    build: (pw.Context ctx) => pw.Container(
      width: double.infinity,
      height: double.infinity,
      color: PdfColors.white,
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.center,
        mainAxisSize: pw.MainAxisSize.min,
        children: [
          pw.Text(
            _trunc(product.name, 50),
            textAlign: pw.TextAlign.center,
            style: pw.TextStyle(
              fontSize: wMm > 45 ? 9.0 : 7.5,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
          pw.SizedBox(height: 1.5 * PdfPageFormat.mm),
          pw.Divider(thickness: 0.4),
          pw.SizedBox(height: 1.5 * PdfPageFormat.mm),
          if (bv.isNotEmpty) ...[
            pw.BarcodeWidget(
              barcode: (isE13 || isE12)
                  ? pw.Barcode.ean13()
                  : isE8
                      ? pw.Barcode.ean8()
                      : pw.Barcode.code128(),
              data: (isE13 || isE12) ? bv.padLeft(13, '0') : bv,
              width: (wMm - 6) * PdfPageFormat.mm,
              height: (hMm * 0.38) * PdfPageFormat.mm,
              drawText: true,
              textStyle: const pw.TextStyle(fontSize: 5.5),
            ),
            pw.SizedBox(height: 2 * PdfPageFormat.mm),
          ],
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                _price(product.price),
                style: pw.TextStyle(
                  fontSize: wMm > 45 ? 10.0 : 8.5,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.Text(
                'SKU: ${product.sku}',
                style: const pw.TextStyle(fontSize: 5.5),
              ),
            ],
          ),
        ],
      ),
    ),
  ));
  return doc.save();
}

/// La etiqueta de prueba.
Future<Uint8List> testLabelPdf({required double wMm, required double hMm}) {
  final fmt = PdfPageFormat(
    wMm * PdfPageFormat.mm,
    hMm * PdfPageFormat.mm,
    marginAll: 1.5 * PdfPageFormat.mm,
  );
  final doc = pw.Document();
  doc.addPage(pw.Page(
    pageFormat: fmt,
    build: (pw.Context ctx) => pw.Container(
      width: double.infinity,
      height: double.infinity,
      color: PdfColors.white,
      child: pw.Center(
        child: pw.Column(
          mainAxisSize: pw.MainAxisSize.min,
          crossAxisAlignment: pw.CrossAxisAlignment.center,
          children: [
            pw.Text(
              'PRUEBA DE IMPRESIÓN',
              style: pw.TextStyle(
                fontSize: wMm > 45 ? 10.0 : 8.0,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
            pw.SizedBox(height: 2 * PdfPageFormat.mm),
            pw.Divider(),
            pw.SizedBox(height: 2 * PdfPageFormat.mm),
            pw.Text('Viñabike ERP', style: const pw.TextStyle(fontSize: 7)),
            pw.Text('Impresora NIIMBOT',
                style: const pw.TextStyle(fontSize: 6)),
          ],
        ),
      ),
    ),
  ));
  return doc.save();
}

Future<PdfRaster> _raster(Uint8List pdf) =>
    Printing.raster(pdf, pages: const [0], dpi: 203.0).first;

/// Los puntos de la etiqueta, cuatro bytes cada uno (RGBA).
Future<({int width, int height, Uint8List pixels})> labelDots(
  Uint8List pdf,
) async {
  final raster = await _raster(pdf);
  return (width: raster.width, height: raster.height, pixels: raster.pixels);
}

Future<Uint8List> labelPng(Uint8List pdf) async => (await _raster(pdf)).toPng();

String _trunc(String s, int n) =>
    s.length <= n ? s : '${s.substring(0, n - 1)}…';

String _price(double p) {
  if (p == 0) return 'Sin precio';
  final s = p.toStringAsFixed(0);
  final buf = StringBuffer('\$');
  final start = s.length % 3;
  if (start > 0) buf.write(s.substring(0, start));
  for (int i = start; i < s.length; i += 3) {
    if (i > 0) buf.write('.');
    buf.write(s.substring(i, i + 3));
  }
  return buf.toString();
}
