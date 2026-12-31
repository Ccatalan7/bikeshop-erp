import 'dart:async';

import 'package:flutter/material.dart';

import '../services/bike_pending_work.dart';

/// Lee con qué se resuelve algo que pide el diagnóstico y nadie puso. Cómo se ve
/// lo decide quien lo abre: el formulario en sus columnas, la página del trabajo
/// en sus filas.
class JobGapOptions extends StatefulWidget {
  const JobGapOptions({super.key, required this.load, required this.builder});

  final Future<List<JobDiagnosisOption>> Function() load;

  /// `options` es nulo mientras no llega. Con `retry`, no se pudo leer.
  final Widget Function(
    BuildContext context,
    List<JobDiagnosisOption>? options,
    VoidCallback? retry,
  ) builder;

  @override
  State<JobGapOptions> createState() => _JobGapOptionsState();
}

class _JobGapOptionsState extends State<JobGapOptions> {
  List<JobDiagnosisOption>? _options;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    List<JobDiagnosisOption>? options;
    try {
      options = await widget.load();
    } catch (error) {
      debugPrint('Could not read the options of a diagnosis gap: $error');
    }
    if (!mounted) return;
    setState(() {
      _options = options;
      _failed = options == null;
    });
  }

  void _retry() {
    setState(() => _failed = false);
    unawaited(_load());
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, _options, _failed ? _retry : null);
}
