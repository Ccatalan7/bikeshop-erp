import 'package:flutter/material.dart';

import '../services/new_screens.dart';
import 'branded_loading.dart';
import 'main_layout.dart';

/// La pantalla rehecha si el taller ya la usa y, si no, la de siempre
/// ([NewScreens]). Elige antes de dibujar: ninguna de las dos alcanza a leer sus
/// datos para que después salga la otra.
class NewScreenGate extends StatefulWidget {
  const NewScreenGate(
    this.name, {
    super.key,
    required this.title,
    required this.fresh,
    required this.usual,
  });

  /// Su nombre en `company_settings.new_screens`.
  final String name;
  final String title;
  final WidgetBuilder fresh;
  final WidgetBuilder usual;

  @override
  State<NewScreenGate> createState() => _NewScreenGateState();
}

class _NewScreenGateState extends State<NewScreenGate> {
  late bool? _isNew = NewScreens.shared.known(widget.name);

  @override
  void initState() {
    super.initState();
    // Si ya se sabía, esto lo deja al día para la próxima vez.
    final read = NewScreens.shared.isOn(widget.name);
    if (_isNew != null) return;
    read.then((isOn) {
      if (mounted) setState(() => _isNew = isOn);
    });
  }

  @override
  Widget build(BuildContext context) => switch (_isNew) {
        true => widget.fresh(context),
        false => widget.usual(context),
        null => MainLayout(
            title: widget.title, body: const Center(child: BrandedLoading())),
      };
}
