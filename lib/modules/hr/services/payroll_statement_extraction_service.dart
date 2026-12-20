import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:printing/printing.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

import 'statement_text_layout.dart';

typedef PayrollStatementImageTextExtractor = Future<String> Function({
  required Uint8List bytes,
  required String filename,
  String? sourcePath,
});

typedef PayrollStatementDocumentTextExtractor = Future<String> Function({
  required Uint8List bytes,
  required String filename,
  String? sourcePath,
});

typedef PayrollStatementPdfPageRasterizer = Stream<Uint8List> Function({
  required Uint8List bytes,
  required List<int> pages,
});

enum PayrollStatementInputKind {
  pdf,
  image,
}

enum PayrollStatementExtractionMethod {
  embeddedPdfText,
  onDeviceImageOcr,
  veryfiCloudOcr,
  imageOcrRequired,
}

enum PayrollStatementPreparationPhase {
  validatingFile,
  readingPdfPage,
  preparingScannedPdf,
  recognizingPdfPage,
  recognizingImage,
  recognizingWithVeryfi,
  parsingMovements,
  loadingPayrollContext,
}

class PayrollStatementPreparationProgress {
  const PayrollStatementPreparationProgress({
    required this.phase,
    this.pageNumber,
    this.pageCount,
  });

  final PayrollStatementPreparationPhase phase;
  final int? pageNumber;
  final int? pageCount;

  double? get fraction {
    final current = pageNumber;
    final total = pageCount;
    if (current == null || total == null || total <= 0) return null;
    return (current / total).clamp(0, 1);
  }
}

typedef PayrollStatementPreparationProgressCallback = void Function(
  PayrollStatementPreparationProgress progress,
);

class PayrollStatementPageText {
  const PayrollStatementPageText({
    required this.pageNumber,
    required this.text,
  });

  final int pageNumber;
  final String text;
}

class PayrollStatementExtractionResult {
  const PayrollStatementExtractionResult({
    required this.fileSha256,
    required this.inputKind,
    required this.method,
    required this.pages,
    this.warnings = const <String>[],
  });

  final String fileSha256;
  final PayrollStatementInputKind inputKind;
  final PayrollStatementExtractionMethod method;
  final List<PayrollStatementPageText> pages;
  final List<String> warnings;

  bool get needsImageOcr =>
      method == PayrollStatementExtractionMethod.imageOcrRequired;

  bool get hasUsableText => pages.any((page) => page.text.trim().isNotEmpty);

  /// Keeps page boundaries explicit for parsers without logging or persisting
  /// the document's raw text.
  String get parserInput => pages
      .map(
        (page) => '[[PAYROLL_STATEMENT_PAGE:${page.pageNumber}]]\n${page.text}',
      )
      .join('\n');
}

class PayrollStatementExtractionException implements Exception {
  const PayrollStatementExtractionException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The PDF opens only with a key, and none of the ones offered was it.
class PayrollStatementKeyRequired extends PayrollStatementExtractionException {
  const PayrollStatementKeyRequired()
      : super('El PDF está protegido con una clave.');
}

/// Extracts bank-statement text in memory.
///
/// Raw statements are deliberately not uploaded, persisted, or printed here.
/// Digital PDFs are parsed locally first. Image OCR is injected so each
/// platform can use an on-device implementation without coupling this service
/// to an invoice OCR provider.
class PayrollStatementExtractionService {
  PayrollStatementExtractionService({
    PayrollStatementImageTextExtractor? imageTextExtractor,
    PayrollStatementDocumentTextExtractor? cloudDocumentTextExtractor,
    PayrollStatementPdfPageRasterizer? pdfPageRasterizer,
  })  : _imageTextExtractor = imageTextExtractor,
        _cloudDocumentTextExtractor = cloudDocumentTextExtractor,
        _pdfPageRasterizer = pdfPageRasterizer ?? _rasterizePdfPagesOnDevice;

  static const int maxFileBytes = 12 * 1024 * 1024;
  static const int maxPdfPages = 40;
  static const int _minimumUsefulCharacters = 50;
  static const int _minimumUsefulCharactersPerPage = 20;

  final PayrollStatementImageTextExtractor? _imageTextExtractor;
  final PayrollStatementDocumentTextExtractor? _cloudDocumentTextExtractor;
  final PayrollStatementPdfPageRasterizer _pdfPageRasterizer;

  Future<PayrollStatementExtractionResult> extract({
    required Uint8List bytes,
    required String filename,
    String? sourcePath,
    bool forceImageOcrForPdf = false,
    List<String> keys = const <String>[],
    PayrollStatementPreparationProgressCallback? onProgress,
  }) async {
    onProgress?.call(
      const PayrollStatementPreparationProgress(
        phase: PayrollStatementPreparationPhase.validatingFile,
      ),
    );
    _validateSize(bytes);

    if (_looksLikePdf(bytes)) {
      return _extractPdf(
        bytes,
        filename: filename,
        forceImageOcr: forceImageOcrForPdf,
        keys: keys,
        onProgress: onProgress,
      );
    }
    if (_looksLikeSupportedImage(bytes)) {
      return _extractImage(
        bytes: bytes,
        filename: filename,
        sourcePath: sourcePath,
        onProgress: onProgress,
      );
    }

    throw const PayrollStatementExtractionException(
      'El archivo no es un PDF, JPG, PNG o WebP válido.',
    );
  }

  Future<PayrollStatementExtractionResult> _extractPdf(
    Uint8List bytes, {
    required String filename,
    required bool forceImageOcr,
    required List<String> keys,
    PayrollStatementPreparationProgressCallback? onProgress,
  }) async {
    PdfDocument? document;
    try {
      document = _openPdf(bytes, keys);
      final pageCount = document.pages.count;
      if (pageCount < 1) {
        throw const PayrollStatementExtractionException(
          'El PDF no contiene páginas.',
        );
      }
      if (pageCount > maxPdfPages) {
        throw const PayrollStatementExtractionException(
          'La cartola supera el máximo de 40 páginas.',
        );
      }

      final extractor = PdfTextExtractor(document);
      final pages = <PayrollStatementPageText>[];
      final pageBands = <List<StatementTextBand>>[];
      for (var pageIndex = 0; pageIndex < pageCount; pageIndex++) {
        onProgress?.call(
          PayrollStatementPreparationProgress(
            phase: PayrollStatementPreparationPhase.readingPdfPage,
            pageNumber: pageIndex + 1,
            pageCount: pageCount,
          ),
        );
        // Give the mounted workflow a frame between pages without changing
        // extraction ownership or persisting any source content.
        await Future<void>.delayed(Duration.zero);
        pageBands.add(_extractPositionedPageBands(extractor, pageIndex));
      }
      final repairedPageBreakRows = repairStatementRows(pageBands);
      var usefulCharacters = 0;
      final usefulCharactersByPage = <int>[];

      for (var pageIndex = 0; pageIndex < pageCount; pageIndex++) {
        final text = renderStatementPage(pageBands[pageIndex]);
        final pageUsefulCharacters = text.replaceAll(RegExp(r'\s'), '').length;
        usefulCharacters += pageUsefulCharacters;
        usefulCharactersByPage.add(pageUsefulCharacters);
        pages.add(
          PayrollStatementPageText(
            pageNumber: pageIndex + 1,
            text: text,
          ),
        );
      }

      final hasUnreadableEmbeddedPage = pageCount > 1 &&
          usefulCharactersByPage.any(
            (count) => count < _minimumUsefulCharactersPerPage,
          );
      if (forceImageOcr ||
          usefulCharacters < _minimumUsefulCharacters ||
          hasUnreadableEmbeddedPage) {
        return _extractScannedPdf(
          bytes: bytes,
          filename: filename,
          pageCount: pageCount,
          embeddedPages: pages,
          onProgress: onProgress,
        );
      }

      return PayrollStatementExtractionResult(
        fileSha256: sha256.convert(bytes).toString(),
        inputKind: PayrollStatementInputKind.pdf,
        method: PayrollStatementExtractionMethod.embeddedPdfText,
        pages: pages,
        warnings: <String>[
          if (repairedPageBreakRows > 0)
            'Se recompusieron $repairedPageBreakRows movimientos divididos '
                'por un salto de página.',
        ],
      );
    } on PayrollStatementExtractionException {
      rethrow;
    } catch (_) {
      throw const PayrollStatementExtractionException(
        'No se pudo leer el PDF. Puede estar dañado o protegido.',
      );
    } finally {
      document?.dispose();
    }
  }

  /// A statement the bank mails comes with a key; the one its own site
  /// downloads does not. Each key is tried on this device and the file is
  /// opened with the first that works.
  static PdfDocument _openPdf(Uint8List bytes, List<String> keys) {
    try {
      return PdfDocument(inputBytes: bytes);
    } on ArgumentError catch (error) {
      if (error.name != 'password') rethrow;
    }
    for (final key in keys) {
      if (key.isEmpty) continue;
      try {
        return PdfDocument(inputBytes: bytes, password: key);
      } on ArgumentError catch (error) {
        if (error.name != 'password') rethrow;
      }
    }
    throw const PayrollStatementKeyRequired();
  }

  Future<PayrollStatementExtractionResult> _extractScannedPdf({
    required Uint8List bytes,
    required String filename,
    required int pageCount,
    required List<PayrollStatementPageText> embeddedPages,
    PayrollStatementPreparationProgressCallback? onProgress,
  }) async {
    final cloudExtractor = _cloudDocumentTextExtractor;
    if (cloudExtractor != null) {
      onProgress?.call(
        PayrollStatementPreparationProgress(
          phase: PayrollStatementPreparationPhase.recognizingWithVeryfi,
          pageCount: pageCount,
        ),
      );
      await Future<void>.delayed(Duration.zero);
      try {
        final text = await cloudExtractor(
          bytes: bytes,
          filename: filename,
        );
        if (text.replaceAll(RegExp(r'\s'), '').length <
            _minimumUsefulCharacters) {
          throw const PayrollStatementExtractionException(
            'Veryfi no reconoció suficiente texto en el PDF escaneado.',
          );
        }
        return PayrollStatementExtractionResult(
          fileSha256: sha256.convert(bytes).toString(),
          inputKind: PayrollStatementInputKind.pdf,
          method: PayrollStatementExtractionMethod.veryfiCloudOcr,
          pages: <PayrollStatementPageText>[
            PayrollStatementPageText(pageNumber: 1, text: text),
          ],
          warnings: const <String>[
            'El PDF escaneado se procesó mediante el proxy autenticado de '
                'Veryfi. La ERP no conserva el archivo ni el texto completo.',
          ],
        );
      } on PayrollStatementExtractionException {
        rethrow;
      } catch (_) {
        throw const PayrollStatementExtractionException(
          'No se pudo reconocer el PDF escaneado con Veryfi. Reintenta o usa '
          'un PDF con texto seleccionable.',
        );
      }
    }

    final imageExtractor = _imageTextExtractor;
    if (imageExtractor == null) {
      return _imageOcrRequiredPdfResult(
        bytes: bytes,
        pages: embeddedPages,
        warning:
            'El PDF parece escaneado y necesita reconocimiento local de imagen, '
            'disponible en Android o iPhone.',
      );
    }

    final pageIndexes = List<int>.generate(pageCount, (index) => index);
    final ocrPages = <PayrollStatementPageText>[];
    var usefulCharacters = 0;

    try {
      var pageIndex = 0;
      onProgress?.call(
        PayrollStatementPreparationProgress(
          phase: PayrollStatementPreparationPhase.preparingScannedPdf,
          pageCount: pageCount,
        ),
      );
      await for (final rasterBytes in _pdfPageRasterizer(
        bytes: bytes,
        pages: pageIndexes,
      )) {
        if (pageIndex >= pageCount) {
          throw const PayrollStatementExtractionException(
            'No se pudo convertir el PDF escaneado de forma segura.',
          );
        }
        onProgress?.call(
          PayrollStatementPreparationProgress(
            phase: PayrollStatementPreparationPhase.recognizingPdfPage,
            pageNumber: pageIndex + 1,
            pageCount: pageCount,
          ),
        );
        final text = await imageExtractor(
          bytes: rasterBytes,
          filename: _rasterPageFilename(filename, pageIndex + 1),
        );
        usefulCharacters += text.replaceAll(RegExp(r'\s'), '').length;
        ocrPages.add(
          PayrollStatementPageText(
            pageNumber: pageIndex + 1,
            text: text,
          ),
        );
        pageIndex += 1;
      }

      if (ocrPages.length != pageCount) {
        throw const PayrollStatementExtractionException(
          'No se pudieron convertir todas las páginas del PDF escaneado.',
        );
      }
    } on UnsupportedError {
      return _imageOcrRequiredPdfResult(
        bytes: bytes,
        pages: embeddedPages,
        warning:
            'Este dispositivo no puede convertir el PDF escaneado para OCR '
            'local. Usa Android o iPhone, o una cartola con texto seleccionable.',
      );
    } on PayrollStatementExtractionException {
      rethrow;
    } catch (_) {
      throw const PayrollStatementExtractionException(
        'No se pudo reconocer el PDF escaneado localmente.',
      );
    }

    if (usefulCharacters < _minimumUsefulCharacters) {
      throw const PayrollStatementExtractionException(
        'No se pudo reconocer suficiente texto en el PDF escaneado.',
      );
    }

    return PayrollStatementExtractionResult(
      fileSha256: sha256.convert(bytes).toString(),
      inputKind: PayrollStatementInputKind.pdf,
      method: PayrollStatementExtractionMethod.onDeviceImageOcr,
      pages: ocrPages,
      warnings: const <String>[
        'El PDF escaneado se reconoció localmente en el dispositivo. '
            'Sus imágenes temporales no se enviaron ni se conservaron.',
      ],
    );
  }

  PayrollStatementExtractionResult _imageOcrRequiredPdfResult({
    required Uint8List bytes,
    required List<PayrollStatementPageText> pages,
    required String warning,
  }) {
    return PayrollStatementExtractionResult(
      fileSha256: sha256.convert(bytes).toString(),
      inputKind: PayrollStatementInputKind.pdf,
      method: PayrollStatementExtractionMethod.imageOcrRequired,
      pages: pages,
      warnings: <String>[warning],
    );
  }

  static Stream<Uint8List> _rasterizePdfPagesOnDevice({
    required Uint8List bytes,
    required List<int> pages,
  }) async* {
    final printingInfo = await Printing.info();
    if (!printingInfo.canRaster) {
      throw UnsupportedError(
        'La conversión local de PDF a imagen no está disponible.',
      );
    }

    await for (final page in Printing.raster(
      bytes,
      pages: pages,
      dpi: 200,
    )) {
      yield await page.toPng();
    }
  }

  String _rasterPageFilename(String filename, int pageNumber) {
    final baseName = filename
        .replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '_')
        .replaceAll(RegExp(r'_+'), '_');
    return '${baseName.isEmpty ? 'cartola' : baseName}'
        '_pagina_$pageNumber.png';
  }

  Future<PayrollStatementExtractionResult> _extractImage({
    required Uint8List bytes,
    required String filename,
    String? sourcePath,
    PayrollStatementPreparationProgressCallback? onProgress,
  }) async {
    final cloudExtractor = _cloudDocumentTextExtractor;
    final extractor = cloudExtractor ?? _imageTextExtractor;
    if (extractor == null) {
      return PayrollStatementExtractionResult(
        fileSha256: sha256.convert(bytes).toString(),
        inputKind: PayrollStatementInputKind.image,
        method: PayrollStatementExtractionMethod.imageOcrRequired,
        pages: const <PayrollStatementPageText>[],
        warnings: const <String>[
          'El reconocimiento local de imágenes no está disponible en este dispositivo.',
        ],
      );
    }

    onProgress?.call(
      PayrollStatementPreparationProgress(
        phase: cloudExtractor == null
            ? PayrollStatementPreparationPhase.recognizingImage
            : PayrollStatementPreparationPhase.recognizingWithVeryfi,
        pageNumber: 1,
        pageCount: 1,
      ),
    );
    await Future<void>.delayed(Duration.zero);
    late final String text;
    try {
      text = await extractor(
        bytes: bytes,
        filename: filename,
        sourcePath: sourcePath,
      );
    } catch (_) {
      throw PayrollStatementExtractionException(
        cloudExtractor == null
            ? 'No se pudo reconocer la imagen localmente.'
            : 'No se pudo reconocer la imagen con Veryfi. Reintenta o usa '
                'un PDF con texto seleccionable.',
      );
    }
    if (text.replaceAll(RegExp(r'\s'), '').length < _minimumUsefulCharacters) {
      throw const PayrollStatementExtractionException(
        'No se pudo reconocer suficiente texto en la imagen.',
      );
    }

    return PayrollStatementExtractionResult(
      fileSha256: sha256.convert(bytes).toString(),
      inputKind: PayrollStatementInputKind.image,
      method: cloudExtractor == null
          ? PayrollStatementExtractionMethod.onDeviceImageOcr
          : PayrollStatementExtractionMethod.veryfiCloudOcr,
      pages: <PayrollStatementPageText>[
        PayrollStatementPageText(pageNumber: 1, text: text),
      ],
      warnings: cloudExtractor == null
          ? const <String>[]
          : const <String>[
              'La imagen se procesó mediante el proxy autenticado de Veryfi. '
                  'La ERP no conserva el archivo ni el texto completo.',
            ],
    );
  }

  void _validateSize(Uint8List bytes) {
    if (bytes.isEmpty) {
      throw const PayrollStatementExtractionException(
        'El archivo está vacío.',
      );
    }
    if (bytes.length > maxFileBytes) {
      throw const PayrollStatementExtractionException(
        'El archivo supera el máximo de 12 MB.',
      );
    }
  }

  bool _looksLikePdf(Uint8List bytes) {
    return bytes.length >= 5 &&
        bytes[0] == 0x25 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x44 &&
        bytes[3] == 0x46 &&
        bytes[4] == 0x2D;
  }

  bool _looksLikeSupportedImage(Uint8List bytes) {
    final isJpeg = bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF;
    final isPng = bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47 &&
        bytes[4] == 0x0D &&
        bytes[5] == 0x0A &&
        bytes[6] == 0x1A &&
        bytes[7] == 0x0A;
    final isWebp = bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50;
    return isJpeg || isPng || isWebp;
  }

  List<StatementTextBand> _extractPositionedPageBands(
    PdfTextExtractor extractor,
    int pageIndex,
  ) {
    final bands = <StatementTextBand>[];
    for (final line in extractor.extractTextLines(
        startPageIndex: pageIndex, endPageIndex: pageIndex)) {
      if (line.text.trim().isEmpty) continue;
      final tokens = line.wordCollection
          .where((word) => word.text.trim().isNotEmpty)
          .map(
            (word) => StatementTextToken(
              text: word.text.trim(),
              left: word.bounds.left,
            ),
          )
          .toList(growable: false);
      if (tokens.isEmpty) continue;
      bands.add(StatementTextBand(
          top: line.bounds.top, bottom: line.bounds.bottom, tokens: tokens));
    }
    return statementTextBands(bands);
  }
}
