import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Copia el código y lo dice en el mismo botón unos segundos.
class AliCouponCopy extends StatefulWidget {
  const AliCouponCopy({super.key, required this.code, required this.builder});

  final String code;
  final Widget Function(BuildContext context, bool copied, VoidCallback copy)
      builder;

  @override
  State<AliCouponCopy> createState() => _AliCouponCopyState();
}

class _AliCouponCopyState extends State<AliCouponCopy> {
  Timer? _timer;

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.code));
    if (!mounted) return;
    _timer?.cancel();
    setState(() => _timer = Timer(const Duration(seconds: 3), () {
          if (mounted) setState(() => _timer = null);
        }));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, _timer != null, () => unawaited(_copy()));
}
