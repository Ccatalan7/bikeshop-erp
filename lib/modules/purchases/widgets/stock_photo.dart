import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../shared/services/aliexpress_listing.dart';

/// La foto de una cosa del carro. La de una publicación pasa por el lector de
/// la franja del navegador, sin cookies, redirecciones ni descargas sin límite;
/// la de una ficha es nuestra.
class StockPhoto extends StatefulWidget {
  const StockPhoto({
    super.key,
    required this.url,
    required this.fallback,
    this.fit = BoxFit.cover,
    this.pixels = 120,
    this.read = aliProductPhoto,
  });

  final String url;
  final Widget fallback;
  final BoxFit fit;

  /// El ancho a que se decodifica: el de una miniatura, si no se pide más.
  final int pixels;

  /// Costura de prueba.
  final Future<Uint8List?> Function(Uri url) read;

  @override
  State<StockPhoto> createState() => _StockPhotoState();
}

class _StockPhotoState extends State<StockPhoto> {
  late final Uri? _uri = Uri.tryParse(widget.url);
  late final Future<Uint8List?>? _listing =
      isAliPhoto(_uri) ? widget.read(_uri!) : null;

  @override
  Widget build(BuildContext context) {
    Widget failed(BuildContext _, Object __, StackTrace? ___) =>
        widget.fallback;
    if (_uri == null) return widget.fallback;
    final listing = _listing;
    if (listing == null) {
      return Image.network(widget.url,
          fit: widget.fit, cacheWidth: widget.pixels, errorBuilder: failed);
    }
    return FutureBuilder<Uint8List?>(
        future: listing,
        builder: (_, photo) => photo.data == null
            ? widget.fallback
            : Image.memory(photo.data!,
                cacheWidth: widget.pixels,
                fit: widget.fit,
                errorBuilder: failed));
  }
}
